class_name FxPool
extends Node

## Bounded FX pools: match particle bursts, floating labels and score blips.
## Everything is pre-allocated in _ready and reused through ring buffers, so
## spawning never allocates nodes at runtime (perf goal: no per-frame/GC
## churn in the score path). Particle budgets are explicit constants.

const ScoreSound = preload("res://assets/audio/score.mp3")
const LabelPrefab = preload("res://scenes/floating_score_label.tscn")
const GlowFx = preload("res://fx/glow_fx.gd")

## Particle budget constants.
const MAX_BURSTS := 10
const MAX_LABELS := 6
const MAX_AUDIO := 3
const MAX_HALOS := 12
const BURST_PARTICLE_AMOUNT := 8
const BURST_LIFETIME := 0.4

var _bursts: Array = []
var _labels: Array = []
var _audios: Array = []
var _halos: Array = []
var _burst_idx := 0
var _label_idx := 0
var _audio_idx := 0
var _halo_idx := 0
var _burst_tex: Texture2D = null
var _add_mat: CanvasItemMaterial = null

func _ready() -> void:
	add_to_group("fx_pool")
	# VFX pass: bursts render as soft additive glow sprites (shared kit
	# texture + one shared ADD material) instead of hard procedural dots.
	_burst_tex = GlowFx.glow_texture()
	if _burst_tex == null:
		_burst_tex = _make_dot_texture(8)
	_add_mat = CanvasItemMaterial.new()
	_add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	for i in range(MAX_BURSTS):
		_bursts.append(_make_burst())
	for i in range(MAX_LABELS):
		var l = LabelPrefab.instantiate()
		l.visible = false
		add_child(l)
		_labels.append(l)
	for i in range(MAX_AUDIO):
		var p := AudioStreamPlayer.new()
		p.stream = ScoreSound
		p.volume_db = -7.0
		add_child(p)
		_audios.append(p)
	# Pooled additive halos for matched pieces (ring buffer, pre-allocated:
	# spawning never adds nodes; each halo hides itself when its tween ends).
	for i in range(MAX_HALOS):
		var h := GlowFx.halo2d(Color.WHITE, 40.0)
		h.visible = false
		h.set_meta("base_scale", h.scale)
		add_child(h)
		_halos.append(h)

func _make_burst() -> GPUParticles2D:
	var b := GPUParticles2D.new()
	b.one_shot = true
	b.emitting = false
	b.amount = BURST_PARTICLE_AMOUNT
	b.lifetime = BURST_LIFETIME
	b.explosiveness = 1.0
	b.local_coords = false
	b.texture = _burst_tex
	b.material = _add_mat
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 30.0
	pm.initial_velocity_max = 70.0
	pm.gravity = Vector3(0, 140.0, 0)
	# glow.png is 128px: keep particles ~8-28px on a 216x384 viewport.
	pm.scale_min = 0.06
	pm.scale_max = 0.22
	b.process_material = pm
	add_child(b)
	return b

## Shared procedural soft-dot particle texture (no binary asset needed).
func _make_dot_texture(size_px: int) -> Texture2D:
	var img := Image.create(size_px, size_px, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := float(size_px - 1) / 2.0
	var r := float(size_px) / 2.0
	for y in size_px:
		for x in size_px:
			var d := Vector2(float(x) - c, float(y) - c).length()
			if d <= r:
				img.set_pixel(x, y, Color(1, 1, 1, clampf(1.0 - d / r, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)

func spawn_burst(pos: Vector2, color: Color, strength: float = 1.0) -> void:
	if _bursts.is_empty():
		return
	var b: GPUParticles2D = _pick_idle_burst()
	b.position = pos
	var pm := b.process_material as ParticleProcessMaterial
	if pm != null:
		pm.color = color
		pm.initial_velocity_max = 70.0 * strength
	b.restart()

## Soft additive halo pop at `pos` (matched-piece glow). Ring-buffer slot,
## pre-allocated: no node churn. The halo expands slightly and fades out,
## then hides itself (nothing left behind after the tween).
func spawn_halos(pos: Vector2, color: Color, strength: float = 1.0) -> void:
	if _halos.is_empty():
		return
	var h: Sprite2D = _halos[_halo_idx]
	_halo_idx = (_halo_idx + 1) % _halos.size()
	var tw: Tween = h.get_meta("tween") if h.has_meta("tween") else null
	if tw != null and tw.is_valid():
		tw.kill()
	var base: Vector2 = h.get_meta("base_scale")
	var s := clampf(strength, 0.5, 2.0)
	h.position = pos
	h.modulate = Color(color.r, color.g, color.b, 0.85)
	h.scale = base * (0.55 + 0.15 * s)
	h.visible = true
	tw = h.create_tween().set_parallel(true)
	tw.tween_property(h, "scale", base * (1.05 + 0.25 * s), 0.32)
	tw.tween_property(h, "modulate:a", 0.0, 0.32)
	tw.finished.connect(_on_halo_finished.bind(h))
	h.set_meta("tween", tw)

func _on_halo_finished(h: Sprite2D) -> void:
	h.visible = false

## Prefer a burst that is not currently emitting; fall back to the ring
## slot (restart) when all are busy.
func _pick_idle_burst() -> GPUParticles2D:
	for i in range(_bursts.size()):
		var cand: GPUParticles2D = _bursts[(_burst_idx + i) % _bursts.size()]
		if not cand.emitting:
			_burst_idx = (_bursts.find(cand) + 1) % _bursts.size()
			return cand
	var b: GPUParticles2D = _bursts[_burst_idx]
	_burst_idx = (_burst_idx + 1) % _bursts.size()
	return b

func spawn_label(text: String, at: Vector2, combo: int = 0) -> void:
	if _labels.is_empty():
		return
	var l = _pick_label_slot()
	l.show_text(text, at, combo)

## Prefer an idle label; when all are busy, replace the one closest to
## finishing (explicit policy — a score popup is never silently dropped).
func _pick_label_slot():
	for i in range(_labels.size()):
		var cand = _labels[(_label_idx + i) % _labels.size()]
		if not cand.is_busy():
			_label_idx = (_labels.find(cand) + 1) % _labels.size()
			return cand
	var oldest = _labels[0]
	var best := INF
	for l in _labels:
		var rem: int = l.remaining_ms()
		if rem < best:
			best = rem
			oldest = l
	_label_idx = (_labels.find(oldest) + 1) % _labels.size()
	return oldest

func play_score_blip(combo: int) -> void:
	if AudioServer.get_driver_name() == "Dummy":
		return
	if _audios.is_empty():
		return
	var p: AudioStreamPlayer = _pick_idle_audio()
	p.pitch_scale = 1.0 + mini(combo, 5) * 0.1
	p.play()

## Prefer a player that is not currently playing (no truncation of a
## running blip); fall back to the ring slot when all are busy.
func _pick_idle_audio() -> AudioStreamPlayer:
	for i in range(_audios.size()):
		var cand: AudioStreamPlayer = _audios[(_audio_idx + i) % _audios.size()]
		if not cand.playing:
			_audio_idx = (_audios.find(cand) + 1) % _audios.size()
			return cand
	var p: AudioStreamPlayer = _audios[_audio_idx]
	_audio_idx = (_audio_idx + 1) % _audios.size()
	return p

## Full pool reset: stop audio, hide labels, stop bursts. Called on game
## teardown/restart so no FX state leaks between games.
func reset() -> void:
	for p in _audios:
		if p.playing:
			p.stop()
	for l in _labels:
		l.reset()
	for b in _bursts:
		if b.emitting:
			b.emitting = false
	for h in _halos:
		var tw: Tween = h.get_meta("tween") if h.has_meta("tween") else null
		if tw != null and tw.is_valid():
			tw.kill()
		h.visible = false
	_burst_idx = 0
	_label_idx = 0
	_audio_idx = 0
	_halo_idx = 0
