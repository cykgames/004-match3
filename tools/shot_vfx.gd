extends Node

## Windowed VFX screenshot harness (tools/ is excluded from the APK).
## Instantiates the REAL game scene, waits for the intro cascade to settle,
## drives one valid swap (simulated with the untouched match3_core, same
## policy as autoplay), waits for a burst to start emitting, then saves
## build/vfx_shot.png and quits(0).
##
## Run: godot --path . res://tools/shot_vfx.tscn

const GamePrefab = preload("res://scenes/game.tscn")

var _game: Node = null
var _grid: Node = null
var _rng := RandomNumberGenerator.new()
var _phase := 0
var _frames := 0
var _burst_wait := 0

func _ready() -> void:
	_rng.seed = 20261224
	_game = GamePrefab.instantiate()
	add_child(_game)
	_grid = _game.get_node_or_null("CanvasGroup/Grid")

func _process(_delta: float) -> void:
	_frames += 1
	match _phase:
		0:
			# Wait for the intro cascade to finish (grid unlocked).
			if _grid != null and not _grid.action_locked and _frames > 20:
				_select_piece()
				_phase = 1
				_frames = 0
			elif _frames > 900:
				_shoot("intro-settle-timeout", "res://build/vfx_shot.png")
		1:
			# Selection halo visible: save a verification copy (WITHOUT
			# quitting — the pop shot below is the deliverable), then swap.
			if _frames >= 12:
				_shoot("selected", "res://build/vfx_shot_selected.png", false)
				_drive_swap()
				_phase = 2
				_frames = 0
			elif _frames > 600:
				_shoot("select-timeout", "res://build/vfx_shot.png")
		2:
			# Wait until a burst is emitting (pop on screen), +6 frames so
			# the halo/burst are mid-flight, then shoot.
			if _any_burst_emitting():
				_burst_wait += 1
				if _burst_wait >= 6:
					_shoot("pop", "res://build/vfx_shot.png")
			elif _frames > 600:
				_shoot("no-pop-fallback", "res://build/vfx_shot.png")

## Tap-select a middle-board piece so the selection halo is on screen.
func _select_piece() -> void:
	if _grid == null:
		return
	var pieces: Array = _grid.pieces
	var mid := pieces.size() / 2
	for i in range(mid, pieces.size()):
		var p = pieces[i]
		if p != null and p._interactable:
			_grid._on_piece_clicked(p)
			return

func _any_burst_emitting() -> bool:
	if _grid == null:
		return false
	var fx = _grid.get_node_or_null("FxPool")
	if fx == null:
		return false
	for b in fx.get_children():
		if b is GPUParticles2D and (b as GPUParticles2D).emitting:
			return true
	return false

## Pick a random adjacent interactable pair, preferring one that produces a
## match (simulated on a shallow copy) — same policy as tools/autoplay.gd.
func _drive_swap() -> void:
	var pieces: Array = _grid.pieces
	var pairs: Array = []
	for i in range(pieces.size()):
		var a = pieces[i]
		if a == null or not a._interactable:
			continue
		var col = i % _grid.grid_size_x
		var row = int(i / _grid.grid_size_x)
		if col + 1 < _grid.grid_size_x:
			var b = pieces[i + 1]
			if b != null and b._interactable:
				pairs.append([a, b])
		if row + 1 < _grid.grid_size_y:
			var b2 = pieces[i + _grid.grid_size_x]
			if b2 != null and b2._interactable:
				pairs.append([a, b2])
	if pairs.is_empty():
		return
	var chosen: Array = []
	var core = _grid.match3_core
	for _attempt in range(24):
		var pair: Array = pairs[_rng.randi_range(0, pairs.size() - 1)]
		var sim: Array = pieces.duplicate()
		sim[pair[0].index] = pair[1]
		sim[pair[1].index] = pair[0]
		var candidates = core.get_candidate_matches_as_arrays(sim, _grid.cmp_func)
		if not candidates.is_empty():
			chosen = pair
			break
	if chosen.is_empty():
		chosen = pairs[_rng.randi_range(0, pairs.size() - 1)]
	Events.swap_requested.emit(chosen[0], chosen[1])

func _shoot(reason: String, out_path: String, quit_after := true) -> void:
	if quit_after:
		_phase = 3
	var dir := ProjectSettings.globalize_path("res://build")
	DirAccess.make_dir_recursive_absolute(dir)
	var img := get_viewport().get_texture().get_image()
	var out := ProjectSettings.globalize_path(out_path)
	var err := img.save_png(out)
	print("SHOT_VFX: reason=%s save_err=%s path=%s" % [reason, err, out])
	if quit_after:
		print("SHOT_VFX DONE")
		get_tree().quit(0)