extends Node

## Windowed FPS benchmark for the FX1/FX2 pass (2026-12-25). Phase 0 = 2 s
## baseline (game idle), phase 1 = 6 s stress: big-clear colour pulse + zoom
## punch + shake every 450 ms and a rainbow_wipe flourish every 1 s. Prints
## measured fps per second. Run windowed (not headless):
##   godot --path . res://tools/bench_fx.tscn

const GamePrefab = preload("res://scenes/game.tscn")

var _grid = null
var _fx = null
var _t := 0.0
var _acc := 0.0
var _frames := 0
var _stress := false
var _stress_t := 0.0
var _wave_t := 0.0
var _wipe_t := 0.0

func _ready() -> void:
	var game = GamePrefab.instantiate()
	add_child.call_deferred(game)
	await get_tree().process_frame
	_grid = game.get_node("CanvasGroup/Grid")
	print("BENCH: t0 pieces_null=%d moves=%d locked=%s fxgroup=%d" % [
		_grid.pieces.count(null), _grid.moves_left, str(_grid.action_locked),
		_grid.get_tree().get_nodes_in_group("fx_pool").size()])
	var _wf := 0
	while _grid == null or _grid.action_locked:
		await get_tree().process_frame
		_wf += 1
		if _wf % 60 == 0 and _grid != null:
			print("BENCH: waiting unlock frames=%d locked=%s" % [_wf, str(_grid.action_locked)])
		if _wf > 600:
			print("BENCH: unlock wait timeout, proceeding anyway")
			break
	_fx = _grid._fx_pool()
	print("BENCH: fx=%s group_count=%d pieces_null=%d moves=%d locked=%s" % [
		str(_fx), _grid.get_tree().get_nodes_in_group("fx_pool").size(),
		_grid.pieces.count(null), _grid.moves_left, str(_grid.action_locked)])
	print("BENCH: baseline phase (2 s, no new FX)")

func _process(delta: float) -> void:
	if _grid == null:
		return
	_t += delta
	_acc += delta
	_frames += 1
	if _acc >= 1.0:
		var phase := "baseline" if not _stress else "stress"
		print("BENCH fps phase=%s fps=%.1f" % [phase, float(_frames) / _acc])
		_acc = 0.0
		_frames = 0
	if not _stress:
		if _t >= 2.0:
			_stress = true
			_t = 0.0
			print("BENCH: stress phase (6 s: pulse+zoom+shake @450ms, rainbow_wipe @1s)")
		return
	if _fx == null:
		return  # board still unlocking; _ready assigns _fx when done
	_stress_t += delta
	_wave_t += delta
	_wipe_t += delta
	if _wave_t >= 0.45:
		_wave_t = 0.0
		_fx.spawn_big_pulse(5 + randi() % 8, randi() % 5)
		_fx.shake(0.5, 0.15)
	if _wipe_t >= 1.0:
		_wipe_t = 0.0
		_fx.play_event_fx("rainbow_wipe", Vector2(96.0, 128.0), Color.WHITE, 0)
	if _stress_t >= 6.0:
		print("BENCH DONE")
		get_tree().quit(0)