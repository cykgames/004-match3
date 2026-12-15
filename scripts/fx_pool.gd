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

func _ready() -> void:
	add_to_group("fx_pool")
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

func spawn_burst(pos: Vector2, color: Color, strength: float = 1.0) -> void:
	if _bursts.is_empty():
		return
	var b: GPUParticles2D = _bursts[_burst_idx]
	_burst_idx = (_burst_idx + 1) % _bursts.size()
	b.position = pos
	var pm := b.process_material as ParticleProcessMaterial
	if pm != null:
		pm.color = color
		pm.initial_velocity_max = 70.0 * strength
	b.restart()

func spawn_label(text: String, at: Vector2, combo: int = 0) -> void:
	if _labels.is_empty():
		return
	var l = _labels[_label_idx]
	_label_idx = (_label_idx + 1) % _labels.size()
	l.show_text(text, at, combo)

func play_score_blip(combo: int) -> void:
	if AudioServer.get_driver_name() == "Dummy":
		return
	if _audios.is_empty():
		return
	var p: AudioStreamPlayer = _audios[_audio_idx]
	_audio_idx = (_audio_idx + 1) % _audios.size()
	p.pitch_scale = 1.0 + mini(combo, 5) * 0.1
	p.play()
