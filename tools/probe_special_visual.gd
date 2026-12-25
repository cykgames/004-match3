extends Node2D

## Windowed visual probe: renders one piece per special kind (plain, striped H,
## striped V, bomb, rainbow) on a dark panel so overlay alignment/clipping can
## be inspected at 4x. Run: godot --path . res://tools/probe_special_visual.tscn

const PiecePrefab = preload("res://scenes/piece.tscn")
var _t0 := 0
var _done := false

func _ready() -> void:
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_window().size = Vector2i(960, 256)
	scale = Vector2(4, 4)
	var res: Array = [
		load("res://resources/bat.tres"),
		load("res://resources/candle.tres"),
		load("res://resources/ghost.tres"),
		load("res://resources/hat.tres"),
		load("res://resources/pumpkin.tres"),
	]
	var kinds := [
		[Piece.Special.NONE, 0],
		[Piece.Special.STRIPED_H, 3],
		[Piece.Special.STRIPED_V, 4],
		[Piece.Special.BOMB, 0],
		[Piece.Special.STRIPED_H, 1],
		[Piece.Special.RAINBOW, 2],
	]
	var bg := ColorRect.new()
	bg.color = Color(0.10, 0.08, 0.16)
	bg.size = Vector2(240, 64)
	add_child(bg)
	for i in range(kinds.size()):
		var p: Piece = PiecePrefab.instantiate()
		p.init(res[int(kinds[i][1])], 6)
		p.position = Vector2(20 + i * 40, 32)
		add_child(p)
		if int(kinds[i][0]) != Piece.Special.NONE:
			p.make_special(int(kinds[i][0]), int(kinds[i][1]))
	_t0 = Time.get_ticks_msec()

func _process(_delta: float) -> void:
	if _done:
		return
	if Time.get_ticks_msec() - _t0 >= 700:
		_done = true
		var img := get_viewport().get_texture().get_image()
		var dir := ProjectSettings.globalize_path("res://build")
		DirAccess.make_dir_recursive_absolute(dir)
		var out := dir + "/probe_specials.png"
		print("PROBE save err=%s path=%s" % [img.save_png(out), out])
		get_tree().quit(0)
