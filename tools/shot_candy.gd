extends Node

## Windowed screenshot harness for the candy/special-pieces pass (tools/ is
## excluded from the APK). Plants a deterministic board with a striped, a
## bomb and a rainbow token, shoots it, then plants a match that detonates
## the bomb -> chain-fires the striped row and captures the explosion frames.
## Time-based (Time.get_ticks_msec) because a windowed Godot run is unlocked.
##
## Run: godot --path . res://tools/shot_candy.tscn

const GamePrefab = preload("res://scenes/game.tscn")
const GX = 6
const GY = 8

var _game: Node = null
var _grid: Node = null
var _res: Array = []
var _phase := 0
var _t0 := 0
var _shot_idx := 0

func _idx(r: int, c: int) -> int:
	return r * GX + c

func _ready() -> void:
	_res = [
		load("res://resources/bat.tres"),
		load("res://resources/candle.tres"),
		load("res://resources/ghost.tres"),
		load("res://resources/hat.tres"),
		load("res://resources/pumpkin.tres"),
	]
	_game = GamePrefab.instantiate()
	add_child(_game)
	_grid = _game.get_node("CanvasGroup/Grid")
	_t0 = Time.get_ticks_msec()

func _plant(idx: int, type_idx: int, special_kind: int = 0, rainbow_color: int = -1) -> void:
	var p: Piece = _grid.pieces[idx]
	p._piece_res = _res[type_idx]
	p.special = Piece.Special.NONE
	p.rainbow_color = -1
	p._base_texture = _res[type_idx].sprite
	p.texture_rect.texture = _res[type_idx].sprite
	if special_kind != 0:
		p.make_special(special_kind, rainbow_color if rainbow_color >= 0 else type_idx)

func _fill_pattern() -> void:
	for r in range(1, GY):
		for c in range(GX):
			_plant(_idx(r, c), (r * 2 + c * 3) % 5)

func _plant_display_board() -> void:
	_fill_pattern()
	# Special tokens on display (distinct colours behind them).
	_plant(_idx(2, 1), 3, Piece.Special.STRIPED_H)   # green, row clearer
	_plant(_idx(3, 2), 0, Piece.Special.BOMB)        # red, 3x3 bomb
	_plant(_idx(5, 4), 2, Piece.Special.RAINBOW, 4)  # rainbow colour bomb
	# A valid match right next to the bomb so the detonation is easy to drive:
	# row 3 cols 2-4 = red (bomb at (3,2) is red too).
	_plant(_idx(3, 3), 0)
	_plant(_idx(3, 4), 0)

func _shoot(tag: String) -> void:
	_shot_idx += 1
	var dir := ProjectSettings.globalize_path("res://build")
	DirAccess.make_dir_recursive_absolute(dir)
	var img := get_viewport().get_texture().get_image()
	var out := "%s/candy_%d_%s.png" % [dir, _shot_idx, tag]
	var err := img.save_png(out)
	print("SHOT_CANDY: %s err=%s" % [out, err])

func _board_full() -> bool:
	for i in range(GX, GX * GY):
		if _grid.pieces[i] == null or not is_instance_valid(_grid.pieces[i]):
			return false
	return true

func _ms() -> int:
	return Time.get_ticks_msec() - _t0

func _phase_at(phase: int) -> void:
	_phase = phase
	_t0 = Time.get_ticks_msec()

func _process(_delta: float) -> void:
	match _phase:
		0:
			if _grid != null and not _grid.action_locked and _ms() > 1200 and _board_full():
				_plant_display_board()
				_phase_at(1)
			elif _ms() > 20000:
				_shoot("timeout")
				get_tree().quit(1)
		1:
			if _ms() >= 400:
				_shoot("board_specials")
				_grid._specials_armed = true
				_grid._last_swap_cells = [_idx(3, 3)]
				_grid.try_next_match()
				_phase_at(2)
		2:
			var t := _ms()
			if t >= 140:
				_shoot("bomb_blast")
				_phase_at(3)
		3:
			if _ms() >= 180:
				_shoot("chain_row")
				_phase_at(4)
		4:
			if _ms() >= 180:
				_shoot("chain_halo")
				_phase_at(5)
		5:
			if not _grid.action_locked or _ms() > 8000:
				_shoot("after_settle")
				print("SHOT_CANDY DONE created=%d" % _grid._special_created)
				get_tree().quit(0)
