class_name FxPool
extends Node

## Bounded FX pools: match particle bursts, floating labels and score blips.
## Everything is pre-allocated in _ready and reused through ring buffers, so
## spawning never allocates nodes at runtime (perf goal: no per-frame/GC
## churn in the score path). Particle budgets are explicit constants.

const ScoreSound = preload("res://assets/audio/score.mp3")
const LabelPrefab = preload("res://scenes/floating_score_label.tscn")

## Particle budget constants.
const MAX_BURSTS := 10
const MAX_LABELS := 6
const MAX_AUDIO := 3
const BURST_PARTICLE_AMOUNT := 8
const BURST_LIFETIME := 0.4

var _bursts: Array = []
var _labels: Array = []
var _audios: Array = []
var _burst_idx := 0
var _label_idx := 0
var _audio_idx := 0
var _burst_tex: Texture2D = null

func _ready() -> void:
	add_to_group("fx_pool")
	# 2D particles render via `texture`; a shared procedural soft dot makes
	# bursts (and the ambient emitter) actually visible (critique 2 HIGH).
	_burst_tex = _make_dot_texture(8)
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

func _make_burst() -> GPUParticles2D:
	var b := GPUParticles2D.new()
	b.one_shot = true
	b.emitting = false
	b.amount = BURST_PARTICLE_AMOUNT
	b.lifetime = BURST_LIFETIME
	b.explosiveness = 1.0
	b.local_coords = false
	b.texture = _burst_tex
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 30.0
	pm.initial_velocity_max = 70.0
	pm.gravity = Vector3(0, 140.0, 0)
	pm.scale_min = 1.0
	pm.scale_max = 2.5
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
	_burst_idx = 0
	_label_idx = 0
	_audio_idx = 0
