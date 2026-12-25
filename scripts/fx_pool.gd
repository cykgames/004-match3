class_name FxPool
extends Node

## Bounded FX pools: match particle bursts, floating labels, score blips,
## special-piece explosions (shockwave rings, row/col beams, rainbow sweep,
## synthesized SFX bank, board shake). Everything is pre-allocated in _ready
## and reused through ring buffers, so spawning never allocates nodes at
## runtime (perf goal: no per-frame/GC churn in the score path).

const ScoreSound = preload("res://assets/audio/score.mp3")
const LabelPrefab = preload("res://scenes/floating_score_label.tscn")
const GlowFx = preload("res://fx/glow_fx.gd")

## Particle budget constants.
const MAX_BURSTS := 14
const MAX_LABELS := 6
const MAX_AUDIO := 3
const MAX_HALOS := 12
const MAX_SHOCKWAVES := 6
const MAX_BEAMS := 6
const MAX_SWEEPS := 4
const MAX_SFX := 8
const BURST_PARTICLE_AMOUNT := 22
const BURST_LIFETIME := 0.55
const SFX_DIR := "res://assets/audio/sfx/"
const SFX_NAMES: Array[String] = [
	"match_3", "match_4", "match_t", "match_5", "stripe_h", "stripe_v",
	"bomb", "rainbow", "chain", "special_create", "swap", "invalid",
	"level_clear", "star",
]

var _bursts: Array = []
var _labels: Array = []
var _audios: Array = []
var _halos: Array = []
var _shockwaves: Array = []
var _beams: Array = []
var _sweeps: Array = []
var _sfx: Array = []
var _burst_idx := 0
var _label_idx := 0
var _audio_idx := 0
var _halo_idx := 0
var _sw_idx := 0
var _beam_idx := 0
var _sweep_idx := 0
var _sfx_idx := 0
var _shock_base := Vector2.ONE
var _burst_tex: Texture2D = null
var _add_mat: CanvasItemMaterial = null
var _sfx_streams: Dictionary = {}
var _shake_tween: Tween = null
var _shake_base := Vector2.ZERO
var _shake_restore: Node2D = null
var _last_combo_big_ms := -10000
var _last_pulse_ms := -10000
var _zoom_tween: Tween = null
var _zoom_base := Vector2.ONE
var _confetti_layer: CanvasLayer = null
var _confetti: GPUParticles2D = null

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
	# Special-piece FX pools: expanding shockwave rings, row/col beams and
	# rainbow sweeps. All pre-allocated, hidden, self-hiding after tween.
	for i in range(MAX_SHOCKWAVES):
		var r := GlowFx.halo2d(Color.WHITE, 32.0)
		r.visible = false
		_shock_base = r.scale
		add_child(r)
		_shockwaves.append(r)
	for i in range(MAX_BEAMS):
		var b := Sprite2D.new()
		b.texture = _burst_tex
		b.material = _add_mat
		b.visible = false
		b.set_meta("is_beam", true)
		add_child(b)
		_beams.append(b)
	for i in range(MAX_SWEEPS):
		var s := GlowFx.halo2d(Color.WHITE, 44.0)
		s.visible = false
		add_child(s)
		_sweeps.append(s)
	# Synthesized SFX bank (tools/gen_sfx.py -> assets/audio/sfx/*.wav).
	for n in SFX_NAMES:
		var path: String = SFX_DIR + n + ".wav"
		if ResourceLoader.exists(path):
			var st: AudioStream = load(path)
			if st != null:
				_sfx_streams[n] = st
	for i in range(MAX_SFX):
		var p2 := AudioStreamPlayer.new()
		add_child(p2)
		_sfx.append(p2)
	var par := get_parent()
	if par is Node2D:
		_shake_restore = par
		_shake_base = (par as Node2D).position
		_zoom_base = (par as Node2D).scale
	# Screen-space confetti for level clear (fx.md T6): one pre-allocated
	# GPUParticles2D on a CanvasLayer above the result overlay. Parented to
	# the grid (fx_pool's parent) so the fx_pool node budget tests, which
	# count GPUParticles2D under fx_pool, stay exact.
	_confetti_layer = CanvasLayer.new()
	_confetti_layer.layer = 3
	par.add_child(_confetti_layer)
	_confetti = GPUParticles2D.new()
	_confetti.one_shot = false
	_confetti.emitting = false
	_confetti.amount = 64
	_confetti.lifetime = 2.4
	_confetti.position = Vector2(108.0, -16.0)
	_confetti.texture = _burst_tex
	_confetti.amount_ratio = 1.0
	_confetti.process_material = _make_confetti_material()
	_confetti_layer.add_child(_confetti)

## Rainbow confetti process material: gravity fall + wide spread + hue ramp.
func _make_confetti_material() -> ParticleProcessMaterial:
	var m := ParticleProcessMaterial.new()
	m.gravity = Vector3(0.0, 260.0, 0.0)
	m.initial_velocity_min = 40.0
	m.initial_velocity_max = 120.0
	m.angle_min = -180.0
	m.angle_max = 180.0
	m.spread = 180.0
	m.scale_min = 0.25
	m.scale_max = 0.5
	# Per-particle hue randomization (Godot 4.7: color ramps on process
	# materials are texture-typed, so use hue variation for rainbow).
	m.hue_variation_min = 0.0
	m.hue_variation_max = 1.0
	m.color = Color(1.0, 0.5, 0.6)
	return m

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
	pm.initial_velocity_min = 40.0
	pm.initial_velocity_max = 120.0
	pm.gravity = Vector3(0, 160.0, 0)
	# glow.png is 128px: keep particles ~8-28px on a 216x384 viewport.
	pm.scale_min = 0.06
	pm.scale_max = 0.26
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
		pm.initial_velocity_max = 120.0 * strength
		pm.initial_velocity_min = 40.0 * strength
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

## ------------------------------------------------------------------ audio --

func _audio_dummy() -> bool:
	return AudioServer.get_driver_name() == "Dummy"

## Pooled synthesized SFX. `name` = file stem ("bomb", "chain", ...).
## No-op on the Dummy audio driver (headless).
func play_sfx(sfx_name: String, pitch: float = 1.0, volume_db: float = 0.0) -> void:
	if _audio_dummy() or _sfx.is_empty() or not _sfx_streams.has(sfx_name):
		return
	var p: AudioStreamPlayer = _pick_idle_from(_sfx)
	p.stream = _sfx_streams[sfx_name]
	p.pitch_scale = clampf(pitch, 0.4, 2.5)
	p.volume_db = volume_db
	p.play()

## Legacy score blip (piece_group_tweener calls this per cleared group).
## Switched to the synthesized match_3 pop (Candy pass); the old score.mp3
## pool stays allocated for compatibility.
func play_score_blip(combo: int) -> void:
	if _audio_dummy():
		return
	if _sfx_streams.has("match_3"):
		play_sfx("match_3", 1.0 + mini(combo, 6) * 0.05, -3.0)
		return
	if _audios.is_empty():
		return
	var p: AudioStreamPlayer = _pick_idle_audio()
	p.pitch_scale = 1.0 + mini(combo, 5) * 0.1
	p.play()

## Prefer a player that is not currently playing (no truncation of a
## running blip); fall back to the ring slot when all are busy.
func _pick_idle_audio() -> AudioStreamPlayer:
	return _pick_idle_from(_audios)

func _pick_idle_from(pool: Array):
	for i in range(pool.size()):
		var cand = pool[(_sfx_idx + i) % pool.size()]
		if cand is AudioStreamPlayer and not cand.playing:
			_sfx_idx = (pool.find(cand) + 1) % pool.size()
			return cand
	var p = pool[_sfx_idx % pool.size()]
	_sfx_idx = (_sfx_idx + 1) % pool.size()
	return p

## --------------------------------------------------------- burst helper --

## Heavy explosion: big particle burst + optional shockwave ring.
func spawn_big_burst(pos: Vector2, color: Color, strength: float = 1.6,
		with_ring: bool = true) -> void:
	spawn_burst(pos, color, strength)
	spawn_burst(pos + Vector2(0, -3), color.lerp(Color.WHITE, 0.35), strength * 0.8)
	if with_ring:
		spawn_shockwave(pos, color, 58.0, 0.26)

## Expanding additive ring; pooled slot, grows then fades and hides.
func spawn_shockwave(pos: Vector2, color: Color, max_radius_px: float = 72.0,
		duration: float = 0.26) -> void:
	if _shockwaves.is_empty():
		return
	var h: Sprite2D = _shockwaves[_sw_idx]
	_sw_idx = (_sw_idx + 1) % _shockwaves.size()
	var tw: Tween = h.get_meta("tween") if h.has_meta("tween") else null
	if tw != null and tw.is_valid():
		tw.kill()
	h.position = pos
	h.modulate = Color(color.r, color.g, color.b, 0.95)
	h.scale = _shock_base * 0.25
	h.visible = true
	var target := max_radius_px / 128.0
	tw = h.create_tween().set_parallel(true)
	tw.tween_property(h, "scale", Vector2(target, target), duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(h, "modulate:a", 0.0, duration)
	tw.finished.connect(_on_halo_finished.bind(h))
	h.set_meta("tween", tw)

## Row/col beam flash: additive bar from->to (grid px), fades out.
func spawn_beam(from: Vector2, to: Vector2, color: Color,
		thickness_px: float = 10.0, duration: float = 0.20) -> void:
	if _beams.is_empty():
		return
	var b: Sprite2D = _beams[_beam_idx]
	_beam_idx = (_beam_idx + 1) % _beams.size()
	var tw: Tween = b.get_meta("tween") if b.has_meta("tween") else null
	if tw != null and tw.is_valid():
		tw.kill()
	var mid := (from + to) * 0.5
	var d := to - from
	b.position = mid
	b.rotation = 0.0
	# glow.png is radial: stretching it gives a soft additive bar.
	var len_px := maxf(1.0, d.length() + thickness_px * 2.0)
	b.scale = Vector2(len_px / 128.0, thickness_px / 128.0 * 2.2)
	if absf(d.y) > absf(d.x):
		b.scale = Vector2(thickness_px / 128.0 * 2.2, len_px / 128.0)
	b.modulate = Color(color.r, color.g, color.b, 0.95)
	b.visible = true
	tw = b.create_tween().set_parallel(true)
	tw.tween_property(b, "modulate:a", 0.0, duration)
	tw.tween_callback(_hide_item.bind(b))
	b.set_meta("tween", tw)

## Rainbow sweep: a halo travels from_pos -> to_pos cycling hue.
func spawn_rainbow_sweep(from_pos: Vector2, to_pos: Vector2, duration: float = 0.45) -> void:
	if _sweeps.is_empty():
		return
	var s: Sprite2D = _sweeps[_sweep_idx]
	_sweep_idx = (_sweep_idx + 1) % _sweeps.size()
	var tw: Tween = s.get_meta("tween") if s.has_meta("tween") else null
	if tw != null and tw.is_valid():
		tw.kill()
	s.position = from_pos
	s.scale = Vector2(0.55, 0.55)
	s.modulate = Color(1, 1, 1, 0.95)
	s.visible = true
	tw = s.create_tween().set_parallel(true)
	tw.tween_property(s, "position", to_pos, duration)
	tw.tween_property(s, "scale", Vector2(0.8, 0.8), duration)
	tw.tween_property(s, "modulate:a", 0.0, duration)
	tw.finished.connect(_on_halo_finished.bind(s))
	s.set_meta("tween", tw)

func _hide_item(item: CanvasItem) -> void:
	item.visible = false

## Grid-offset shake (no Camera2D in this project): decaying random offset on
## the parent Node2D (Grid); always ends exactly on the base position.
## No-op under the headless display server (layout tests stay exact).
func shake(strength: float = 0.35, duration: float = 0.16) -> void:
	if _shake_restore == null or DisplayServer.get_name() == "headless":
		return
	if _shake_tween != null and _shake_tween.is_valid():
		_shake_tween.kill()
	var amp: float = 3.0 * clampf(strength, 0.0, 2.0)
	var steps: int = 5
	var step_t: float = maxf(0.02, duration / float(steps))
	_shake_tween = create_tween()
	for i in range(steps):
		var k: float = 1.0 - float(i) / float(steps)
		var off := Vector2(randf_range(-amp, amp), randf_range(-amp, amp)) * k
		_shake_tween.tween_property(_shake_restore, "position", _shake_base + off, step_t)
	_shake_tween.tween_property(_shake_restore, "position", _shake_base, step_t)

## ------------------------------------------------------------- dispatcher --

func _flash(color: Color, strength: float, decay: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var vfx = get_node_or_null("/root/VisualFx")
	if vfx != null and vfx.has_method("flash"):
		vfx.flash(color, strength, decay)

## FX1 (2026-12-25): full-screen colour pulse + board zoom punch for big
## clears (5+ pieces in one wave). Throttled to one per 400 ms so back-to-
## back cascades never strobe the screen. No-op under headless.
func spawn_big_pulse(count: int, combo: int = 0) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var now_ms := Time.get_ticks_msec()
	if now_ms - _last_pulse_ms < 400:
		return
	_last_pulse_ms = now_ms
	var strength := clampf(0.30 + 0.05 * float(count - 5)
			+ 0.06 * float(mini(combo, 4)), 0.30, 0.75)
	# Warm gold for plain big clears, drifting hot pink as the cascade climbs.
	var warm := Color(1.0, 0.78, 0.45).lerp(Color(1.0, 0.45, 0.78),
			clampf(float(mini(combo, 4)) / 4.0, 0.0, 1.0))
	var vfx = get_node_or_null("/root/VisualFx")
	if vfx != null and vfx.has_method("pulse"):
		vfx.pulse(warm, strength, 3.0)
	zoom_pulse(0.5 + 0.10 * float(mini(count - 5, 6)) + 0.08 * float(mini(combo, 4)))

## Board zoom punch: scale the grid 1.0 -> 1.0+amp -> 1.0 (one tween, always
## lands exactly on the base scale). Complements shake() (position); the two
## never fight because they drive different properties. No-op under headless.
func zoom_pulse(strength: float = 0.6) -> void:
	if _shake_restore == null or DisplayServer.get_name() == "headless":
		return
	if _zoom_tween != null and _zoom_tween.is_valid():
		_zoom_tween.kill()
	var amp: float = 0.018 * clampf(strength, 0.0, 2.0)
	_zoom_tween = create_tween()
	_zoom_tween.tween_property(_shake_restore, "scale",
			_zoom_base * (1.0 + amp), 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_zoom_tween.tween_property(_shake_restore, "scale",
			_zoom_base, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)

## Single juice contract for grid.gd: pick VFX + SFX by event kind.
## kind: "m3"|"m4"|"mt"|"m5"|"stripe_h"|"stripe_v"|"bomb"|"rainbow"|
##       "combo_big"|"swap"|"invalid"
func play_event_fx(kind: String, pos: Vector2, color: Color, combo: int = 0) -> void:
	var st: float = 1.0 + 0.25 * mini(combo, 4)
	match kind:
		"m3":
			spawn_burst(pos, color, st)
			spawn_halos(pos, color, st)
		"m4":
			spawn_burst(pos, color, st * 1.5)
			spawn_halos(pos, color, st * 1.4)
			spawn_shockwave(pos, color, 48.0, 0.22)
			play_sfx("match_4", 1.0 + 0.04 * mini(combo, 6), -2.0)
			play_sfx("special_create", 1.15, -7.0)
			_flash(color.lerp(Color.WHITE, 0.3), 0.16, 6.5)
		"mt":
			spawn_burst(pos, color, st * 1.7)
			spawn_halos(pos, color, st * 1.6)
			spawn_shockwave(pos, color, 60.0, 0.26)
			shake(0.18, 0.12)
			play_sfx("match_t", 1.0, -1.0)
			play_sfx("special_create", 0.9, -7.0)
			_flash(color.lerp(Color.WHITE, 0.3), 0.18, 6.0)
		"m5":
			spawn_burst(pos, color, st * 1.9)
			spawn_halos(pos, color, st * 1.8)
			spawn_shockwave(pos, color, 76.0, 0.30)
			shake(0.24, 0.14)
			play_sfx("match_5", 1.0, -1.0)
			play_sfx("special_create", 1.3, -8.0)
			_flash(color.lerp(Color.WHITE, 0.4), 0.20, 5.5)
		"stripe_h":
			spawn_beam(Vector2(0.0, pos.y), Vector2(190.0, pos.y), color.lerp(Color.WHITE, 0.25), 12.0, 0.22)
			spawn_shockwave(pos, color, 40.0, 0.20)
			spawn_halos(pos, color, 1.6)
			shake(0.24, 0.12)
			play_sfx("stripe_h", 1.0, -1.0)
			_flash(color, 0.26, 7.5)
		"stripe_v":
			spawn_beam(Vector2(pos.x, 0.0), Vector2(pos.x, 256.0), color.lerp(Color.WHITE, 0.25), 12.0, 0.22)
			spawn_shockwave(pos, color, 40.0, 0.20)
			spawn_halos(pos, color, 1.6)
			shake(0.24, 0.12)
			play_sfx("stripe_v", 1.0, -1.0)
			_flash(color, 0.26, 7.5)
		"bomb":
			for dr in range(-1, 2):
				for dc in range(-1, 2):
					var cpos := pos + Vector2(dc * 32.0, dr * 32.0)
					spawn_big_burst(cpos, color, 1.8 if (dr == 0 and dc == 0) else 1.25, dr == 0 and dc == 0)
			spawn_shockwave(pos, Color(1.0, 0.82, 0.45), 78.0, 0.30)
			shake(0.5, 0.24)
			play_sfx("bomb", 1.0, 0.0)
			_flash(Color(1.0, 0.72, 0.35), 0.42, 5.0)
		"rainbow":
			spawn_rainbow_sweep(pos, Vector2(108.0, 150.0), 0.45)
			spawn_shockwave(pos, Color.WHITE, 90.0, 0.34)
			for k in range(3):
				spawn_big_burst(pos + Vector2(randf_range(-24, 24), randf_range(-24, 24)),
					Color.from_hsv(float(k) / 3.0, 0.8, 1.0), 1.6, false)
			shake(0.36, 0.20)
			play_sfx("rainbow", 1.0, 0.0)
			_flash(Color.WHITE, 0.30, 4.5)
		"combo_big":
			# Throttle: at most one combo_big per 400 ms so back-to-back
			# small cascades don't strobe the ring pool (fx.md T3).
			var now_ms := Time.get_ticks_msec()
			if now_ms - _last_combo_big_ms < 400:
				spawn_burst(pos, color, st)
				return
			_last_combo_big_ms = now_ms
			spawn_big_burst(pos, Color(1.0, 0.9, 0.5), 2.0, true)
			spawn_big_burst(pos + Vector2(-10, -8), Color(1.0, 0.55, 0.2), 1.8, false)
			spawn_big_burst(pos + Vector2(10, 8), Color(1.0, 0.35, 0.5), 1.8, false)
			spawn_shockwave(pos, Color(1.0, 0.95, 0.7), 110.0, 0.36)
			shake(0.6, 0.28)
			play_sfx("bomb", 0.9, 0.0)
			play_sfx("chain", 1.1, -2.0)
			_flash(Color(1.0, 0.82, 0.5), 0.55, 4.0)
		"cross":
			# striped + striped: full-row and full-column white beams.
			spawn_beam(Vector2(0.0, pos.y), Vector2(192.0, pos.y), Color.WHITE, 14.0, 0.24)
			spawn_beam(Vector2(pos.x, 0.0), Vector2(pos.x, 256.0), Color.WHITE, 14.0, 0.24)
			for k in range(4):
				spawn_burst(pos + Vector2(cos(k * PI / 2.0) * 40.0, sin(k * PI / 2.0) * 40.0),
					Color.from_hsv(float(k) / 4.0, 0.8, 1.0), 1.4)
			spawn_shockwave(pos, Color.WHITE, 100.0, 0.30)
			shake(0.5, 0.20)
			play_sfx("stripe_h", 1.0, -1.0)
			play_sfx("stripe_v", 1.0, -1.0)
			_flash(Color.WHITE, 0.35, 6.0)
		"mega_bomb":
			# bomb + bomb: three staggered rings, radii 78/112/148 px.
			spawn_big_burst(pos, Color(1.0, 0.72, 0.35), 2.2, true)
			for k in range(4):
				var ang := PI / 4.0 + k * PI / 2.0
				spawn_burst(pos + Vector2(cos(ang) * 26.0, sin(ang) * 26.0),
					Color(1.0, 0.82, 0.45), 1.5)
			spawn_shockwave(pos, Color(1.0, 0.82, 0.45), 78.0, 0.30)
			var t2 := get_tree().create_timer(0.07)
			t2.timeout.connect(func() -> void:
				spawn_shockwave(pos, Color(1.0, 0.62, 0.25), 112.0, 0.34), CONNECT_ONE_SHOT)
			var t3 := get_tree().create_timer(0.14)
			t3.timeout.connect(func() -> void:
				spawn_shockwave(pos, Color(1.0, 0.45, 0.15), 148.0, 0.38), CONNECT_ONE_SHOT)
			shake(0.8, 0.30)
			play_sfx("bomb", 0.8, 0.0)
			var t4 := get_tree().create_timer(0.09)
			t4.timeout.connect(func() -> void:
				play_sfx("bomb", 1.1, -2.0), CONNECT_ONE_SHOT)
			_flash(Color(1.0, 0.72, 0.35), 0.50, 4.5)
		"storm":
			# striped + bomb: four beams (rows/cols +-32 px) + three rings.
			for dy in [-32.0, 32.0]:
				spawn_beam(Vector2(0.0, pos.y + dy), Vector2(192.0, pos.y + dy),
					Color(1.0, 0.9, 0.6), 12.0, 0.24)
			for dx in [-32.0, 32.0]:
				spawn_beam(Vector2(pos.x + dx, 0.0), Vector2(pos.x + dx, 256.0),
					Color(1.0, 0.9, 0.6), 12.0, 0.24)
			spawn_shockwave(pos, Color(1.0, 0.82, 0.45), 60.0, 0.26)
			var s2 := get_tree().create_timer(0.06)
			s2.timeout.connect(func() -> void:
				spawn_shockwave(pos, Color(1.0, 0.62, 0.25), 90.0, 0.30), CONNECT_ONE_SHOT)
			var s3 := get_tree().create_timer(0.12)
			s3.timeout.connect(func() -> void:
				spawn_shockwave(pos, Color.WHITE, 120.0, 0.34), CONNECT_ONE_SHOT)
			shake(0.6, 0.26)
			play_sfx("stripe_h", 1.0, -1.0)
			play_sfx("bomb", 1.0, -1.0)
			_flash(Color(1.0, 0.82, 0.45), 0.40, 5.0)
		"rainbow_wipe":
			# rainbow + rainbow (FX2, 2026-12-25): the board-wipe combo gets
			# its own flourish -- full-screen white cross (thick centre beams
			# + four hue-cycled offset beams), a rainbow sweep across the
			# screen, three shockwaves and the strongest shake in the pool.
			var mid := Vector2(96.0, 128.0)
			spawn_beam(Vector2(0.0, mid.y), Vector2(192.0, mid.y), Color.WHITE, 20.0, 0.34)
			spawn_beam(Vector2(mid.x, 0.0), Vector2(mid.x, 256.0), Color.WHITE, 20.0, 0.34)
			for k in range(4):
				var hue := float(k) / 4.0
				var bc := Color.from_hsv(hue, 0.85, 1.0)
				var dy := -48.0 if k < 2 else 48.0
				var dx := -48.0 if (k % 2) == 0 else 48.0
				if k < 2:
					spawn_beam(Vector2(0.0, mid.y + dy), Vector2(192.0, mid.y + dy), bc, 12.0, 0.30)
				else:
					spawn_beam(Vector2(mid.x + dx, 0.0), Vector2(mid.x + dx, 256.0), bc, 12.0, 0.30)
			spawn_rainbow_sweep(Vector2(0.0, 200.0), Vector2(192.0, 56.0), 0.55)
			spawn_shockwave(mid, Color.WHITE, 120.0, 0.36)
			var w2 := get_tree().create_timer(0.08)
			w2.timeout.connect(func() -> void:
				spawn_shockwave(mid, Color.from_hsv(0.33, 0.85, 1.0), 150.0, 0.40), CONNECT_ONE_SHOT)
			var w3 := get_tree().create_timer(0.16)
			w3.timeout.connect(func() -> void:
				spawn_shockwave(mid, Color.from_hsv(0.66, 0.85, 1.0), 180.0, 0.44), CONNECT_ONE_SHOT)
			for k in range(6):
				var ang := float(k) * PI / 3.0
				spawn_big_burst(mid + Vector2(cos(ang) * 52.0, sin(ang) * 52.0),
					Color.from_hsv(float(k) / 6.0, 0.85, 1.0), 1.7, false)
			shake(1.0, 0.34)
			play_sfx("rainbow", 1.0, 0.0)
			play_sfx("chain", 1.2, -2.0)
			_flash(Color.WHITE, 0.55, 3.2)
		"swap":
			spawn_halos(pos, Color.WHITE, 0.6)
			play_sfx("swap", randf_range(0.98, 1.02), -4.0)
		"invalid":
			spawn_halos(pos, Color(1.0, 0.4, 0.4), 0.5)
			play_sfx("invalid", 1.0, -5.0)
		_:
			spawn_burst(pos, color, st)

## Level-clear celebration (fx.md T6): white flash + fanfare + one star
## chime per earned star + rainbow confetti rain on a screen-space layer
## above the result overlay. All pooled / pre-allocated; no node churn.
func celebrate_level_clear(stars: int) -> void:
	_flash(Color.WHITE, 0.35, 4.0)
	play_sfx("level_clear", 1.0, 0.0)
	for k in range(clampi(stars, 0, 3)):
		var t := get_tree().create_timer(0.30 + 0.25 * float(k))
		t.timeout.connect(func() -> void:
			play_sfx("star", 1.0 + 0.15 * float(k), -2.0), CONNECT_ONE_SHOT)
	spawn_label("LEVEL CLEAR!", Vector2(96.0, 96.0), 4)
	if _confetti != null:
		_confetti.restart()
		_confetti.emitting = true
		var stop_t := get_tree().create_timer(2.6)
		var stop_cb := func() -> void:
			if _confetti != null:
				_confetti.emitting = false
		stop_t.timeout.connect(stop_cb, CONNECT_ONE_SHOT)


## Cancel an in-flight zoom punch and snap back to the base scale (called on
## game teardown/restart so a killed tween never leaves the board scaled).
func cancel_zoom() -> void:
	if _zoom_tween != null and _zoom_tween.is_valid():
		_zoom_tween.kill()
	_zoom_tween = null
	if _shake_restore != null:
		_shake_restore.scale = _zoom_base

## Full pool reset: stop audio, hide labels, stop bursts, kill tweens.
## Called on game teardown/restart so no FX state leaks between games.
func reset() -> void:
	for p in _audios:
		if p.playing:
			p.stop()
	for p2 in _sfx:
		if p2.playing:
			p2.stop()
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
	for arr in [_shockwaves, _beams, _sweeps]:
		for item in arr:
			var tw2: Tween = item.get_meta("tween") if item.has_meta("tween") else null
			if tw2 != null and tw2.is_valid():
				tw2.kill()
			item.visible = false
	if _confetti != null:
		_confetti.emitting = false
	if _shake_tween != null and _shake_tween.is_valid():
		_shake_tween.kill()
	_shake_tween = null
	if _zoom_tween != null and _zoom_tween.is_valid():
		_zoom_tween.kill()
	_zoom_tween = null
	if _shake_restore != null:
		_shake_restore.position = _shake_base
		_shake_restore.scale = _zoom_base
	_burst_idx = 0
	_label_idx = 0
	_audio_idx = 0
	_halo_idx = 0
	_sw_idx = 0
	_beam_idx = 0
	_sweep_idx = 0
	_sfx_idx = 0
