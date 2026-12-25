extends Node

## Windowed screenshot harness for the extended-themes pass: plants a
## board of the new piece types (11-22) on chapter 11 and 14 levels and
## shoots the HUD + board. tools/ is excluded from the APK.
##
## Run: godot --path . res://tools/shot_themes.tscn

const GamePrefab = preload("res://scenes/game.tscn")
const GX = 6
const GY = 8

var _game: Node = null
var _grid: Node = null
var _t0 := 0
var _phase := 0
var _shot_idx := 0

const NEW_RES := [
	"res://resources/cat.tres",
	"res://resources/rose.tres",
	"res://resources/balloon.tres",
	"res://resources/clock.tres",
	"res://resources/marble.tres",
	"res://resources/chocolate.tres",
	"res://resources/dessert.tres",
	"res://resources/donut.tres",
	"res://resources/planet.tres",
	"res://resources/black_hole.tres",
	"res://resources/sun.tres",
	"res://resources/top.tres",
]


func _idx(r: int, c: int) -> int:
	return r * GX + c


func _ready() -> void:
	_t0 = Time.get_ticks_msec()
	Events.current_level = 520
	_game = GamePrefab.instantiate()
	add_child(_game)
	_grid = _game.get_node("CanvasGroup/Grid")


func _plant_new() -> void:
	var res: Array = []
	for path in NEW_RES:
		res.append(load(path))
	for r in range(1, GY):
		for c in range(GX):
			var p: Piece = _grid.pieces[_idx(r, c)]
			if p == null or not is_instance_valid(p):
				continue
			var t := (r * 5 + c * 7) % res.size()
			p._piece_res = res[t]
			p.special = Piece.Special.NONE
			p._base_texture = res[t].sprite
			p.texture_rect.texture = res[t].sprite


func _shoot(tag: String) -> void:
	_shot_idx += 1
	var dir := ProjectSettings.globalize_path("res://build")
	DirAccess.make_dir_recursive_absolute(dir)
	var img := get_viewport().get_texture().get_image()
	var out := "%s/themes_%d_%s.png" % [dir, _shot_idx, tag]
	var err := img.save_png(out)
	print("SHOT_THEMES: %s err=%s" % [out, err])


func _ms() -> int:
	return Time.get_ticks_msec() - _t0


func _process(_delta: float) -> void:
	match _phase:
		0:
			if _grid != null and not _grid.action_locked and _ms() > 1200:
				_plant_new()
				_shoot("ch11_board")
				_phase = 1
				_t0 = Time.get_ticks_msec()
		1:
			# Switch to a score-free chapter-14 level for the HUD shot.
			if _ms() > 600:
				_game.queue_free()
				_game = null
				Events.current_level = 700
				_game = GamePrefab.instantiate()
				add_child(_game)
				_grid = _game.get_node("CanvasGroup/Grid")
				_phase = 2
				_t0 = Time.get_ticks_msec()
		2:
			if _grid != null and not _grid.action_locked and _ms() > 1200:
				_shoot("ch14_hud")
				print("SHOT_THEMES DONE")
				get_tree().quit(0)
			elif _ms() > 20000:
				_shoot("timeout")
				get_tree().quit(1)