extends Node

## Headless state-assertion tests for the swipe-to-swap input path
## (piece_texture.gd -> Piece.piece_swiped -> grid._on_piece_swiped ->
## Events.swap_requested). Verifies the swipe direction picks the neighbour,
## short gestures stay taps, out-of-board / locked swipes are ignored, and a
## real swap with no match returns both pieces to their original cells.
##
## Run: godot --headless --path . res://tools/test_swipe.tscn

const GamePrefab = preload("res://scenes/game.tscn")
const GX = 6

var _passed = 0
var _failed = 0
var _swaps: Array = []

func _ready():
	await _run()
	print("TEST_SWIPE SUMMARY: passed=%d failed=%d" % [_passed, _failed])
	print("TEST_SWIPE PASS" if _failed == 0 else "TEST_SWIPE FAIL")
	get_tree().quit(0 if _failed == 0 else 1)

func _check(name: String, cond: bool) -> void:
	if cond:
		_passed += 1
		print("  ok: " + name)
	else:
		_failed += 1
		print("  FAIL: " + name)

func _spy(a, b) -> void:
	_swaps.append([a, b])

func _idle(grid) -> void:
	var frames = 0
	while grid.action_locked and frames < 20000:
		await get_tree().process_frame
		frames += 1

# --- synthesized input events (positions are control-local) ---
func _touch(pos: Vector2, pressed: bool) -> InputEventScreenTouch:
	var ev := InputEventScreenTouch.new()
	ev.index = 0
	ev.position = pos
	ev.pressed = pressed
	return ev

func _drag(pos: Vector2, rel: Vector2) -> InputEventScreenDrag:
	var ev := InputEventScreenDrag.new()
	ev.index = 0
	ev.position = pos
	ev.relative = rel
	return ev

func _mouse_button(pos: Vector2, pressed: bool) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.position = pos
	ev.pressed = pressed
	return ev

func _mouse_motion(pos: Vector2, rel: Vector2) -> InputEventMouseMotion:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.relative = rel
	return ev

## Press at the rect centre, move by `delta`, release at start+delta.
## `steps` splits the motion across drag events (like a real finger).
func _swipe(p: Piece, delta: Vector2, use_mouse := false, release := true, steps := 2) -> void:
	var tr: TextureRect = p.texture_rect
	var start: Vector2 = tr.size / 2.0
	if use_mouse:
		tr._gui_input(_mouse_button(start, true))
		for i in range(1, steps + 1):
			var t := float(i) / float(steps)
			tr._gui_input(_mouse_motion(start + delta * t, delta / float(steps)))
		if release:
			tr._gui_input(_mouse_button(start + delta, false))
	else:
		tr._gui_input(_touch(start, true))
		for i in range(1, steps + 1):
			var t := float(i) / float(steps)
			tr._gui_input(_drag(start + delta * t, delta / float(steps)))
		if release:
			tr._gui_input(_touch(start + delta, false))

func _run():
	var game = GamePrefab.instantiate()
	add_child(game)
	var grid = game.get_node("CanvasGroup/Grid")
	await _idle(grid)
	_check("grid reaches idle", not grid.action_locked)

	# 0. Direction resolution: dominant axis wins, ties go horizontal.
	_check("dir right", PieceTextureDir.right() == Vector2i(1, 0))
	_check("dir left", PieceTextureDir.left() == Vector2i(-1, 0))
	_check("dir up", PieceTextureDir.up() == Vector2i(0, -1))
	_check("dir down", PieceTextureDir.down() == Vector2i(0, 1))
	_check("dir tie goes horizontal", PieceTextureDir.tie() == Vector2i(1, 0))

	# Detach the real swap handler so swipes only hit the spy.
	Events.swap_requested.disconnect(grid.on_swap_requested)
	Events.swap_requested.connect(_spy)

	# Find an interior piece with all four neighbours interactable.
	var a: Piece = null
	for i in range(grid.pieces.size()):
		var p = grid.pieces[i]
		if p == null or not p._interactable:
			continue
		var col = i % GX
		var row = int(i / GX)
		if col < 1 or col > GX - 2 or row < 2 or row > grid.grid_size_y - 2:
			continue
		var ok = true
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var q = grid.pieces[(row + d.y) * GX + (col + d.x)]
			if q == null or not q._interactable:
				ok = false
		if ok:
			a = p
			break
	_check("found interior piece with 4 neighbours", a != null)
	if a == null:
		return
	var ia: int = a.index

	# 1. Touch swipe right -> right neighbour.
	_swipe(a, Vector2(20, 2))
	_check("touch swipe right emits one swap", _swaps.size() == 1)
	_check("right target is index+1", _swaps.size() == 1 and _swaps[0][0] == a and _swaps[0][1] == grid.pieces[ia + 1])

	# 2. Mouse swipe left -> left neighbour.
	_swaps.clear()
	_swipe(a, Vector2(-18, -3), true)
	_check("mouse swipe left targets index-1", _swaps.size() == 1 and _swaps[0][1] == grid.pieces[ia - 1])

	# 3. Touch swipe up -> row above.
	_swaps.clear()
	_swipe(a, Vector2(4, -20))
	_check("swipe up targets index-GX", _swaps.size() == 1 and _swaps[0][1] == grid.pieces[ia - GX])

	# 4. Mouse swipe down -> row below.
	_swaps.clear()
	_swipe(a, Vector2(-5, 18), true)
	_check("swipe down targets index+GX", _swaps.size() == 1 and _swaps[0][1] == grid.pieces[ia + GX])

	# 5. Diagonal: dominant axis wins (mostly right, a bit up).
	_swaps.clear()
	_swipe(a, Vector2(18, -9))
	_check("diagonal right-up picks right", _swaps.size() == 1 and _swaps[0][1] == grid.pieces[ia + 1])

	# 6. Release after a committed swipe must not also fire a tap click.
	_check("committed swipe emits exactly one swap (no tap click)", _swaps.size() == 1)
	_check("committed swipe leaves no selection", grid._selected == null)

	# 7. Sub-threshold gesture is a tap -> selection, no swap.
	_swaps.clear()
	_swipe(a, Vector2(5, 3))
	_check("short drag is a tap (no swap)", _swaps.is_empty())
	_check("short drag selects the piece", grid._selected == a)
	grid._clear_selection()
	_swaps.clear()

	# 8. Rightmost column swiping right: no neighbour, no swap.
	var right_edge: Piece = null
	for i in range(grid.pieces.size()):
		var p = grid.pieces[i]
		if p != null and p._interactable and i % GX == GX - 1:
			right_edge = p
			break
	_check("found right-edge piece", right_edge != null)
	if right_edge != null:
		_swipe(right_edge, Vector2(20, 0))
		_check("swipe off the right edge is ignored", _swaps.is_empty())

	# 9. Top interactable row swiping up hits the dispenser row (not interactable).
	var top_row_piece: Piece = null
	for i in range(grid.pieces.size()):
		var p = grid.pieces[i]
		if p != null and p._interactable and int(i / GX) == 1:
			top_row_piece = p
			break
	_check("found top-row piece", top_row_piece != null)
	if top_row_piece != null:
		_swipe(top_row_piece, Vector2(0, -20))
		_check("swipe up into dispenser row is ignored", _swaps.is_empty())

	# 10. Locked input ignores swipes.
	grid.lock_actions()
	_swipe(a, Vector2(20, 0))
	_check("locked swipe ignored", _swaps.is_empty())
	grid.unlock_actions()

	# 11. Real handler: swipe of a no-match pair animates back to the cells.
	Events.swap_requested.disconnect(_spy)
	Events.swap_requested.connect(grid.on_swap_requested)
	var pa: Piece = null
	var pb: Piece = null
	var pair_dir: Vector2i = Vector2i.ZERO
	for i in range(grid.pieces.size()):
		var p = grid.pieces[i]
		if p == null or not p._interactable:
			continue
		var col = i % GX
		if col >= GX - 1:
			continue
		var q = grid.pieces[i + 1]
		if q == null or not q._interactable:
			continue
		# Probe: swap in the pieces array and ask the core for candidates.
		grid.pieces[i] = q
		grid.pieces[i + 1] = p
		grid.match3_core.reset_removed_from_poll()
		var cands = grid.match3_core.get_candidate_matches_as_arrays(grid.pieces, grid.cmp_func)
		grid.pieces[i] = p
		grid.pieces[i + 1] = q
		grid.match3_core.reset_removed_from_poll()
		if cands.is_empty():
			pa = p
			pb = q
			pair_dir = Vector2i(1, 0)
			break
	_check("found adjacent no-match pair", pa != null)
	if pa != null:
		var ia0: int = pa.index
		var ib0: int = pb.index
		var home_a: Vector2 = pa.position
		var home_b: Vector2 = pb.position
		_swipe(pa, Vector2(20, 0))
		await _idle(grid)
		await get_tree().process_frame
		_check("invalid swap: piece a index restored", pa.index == ia0)
		_check("invalid swap: piece b index restored", pb.index == ib0)
		_check("invalid swap: a back at original cell", pa.position.distance_to(home_a) < 0.5)
		_check("invalid swap: b back at original cell", pb.position.distance_to(home_b) < 0.5)
		_check("invalid swap: pieces array restored", grid.pieces[ia0] == pa and grid.pieces[ib0] == pb)

	# 12. End-to-end routing: events pushed through the real viewport GUI
	# pipeline (not calling _gui_input directly) must reach the piece Control
	# and commit the swipe, like a finger on the phone.
	Events.swap_requested.disconnect(grid.on_swap_requested)
	Events.swap_requested.connect(_spy)
	_swaps.clear()
	_swipe_via_viewport(a, Vector2(20, 2), false)
	await get_tree().process_frame
	_check("viewport-routed touch swipe emits one swap", _swaps.size() == 1 and _swaps[0][1] == grid.pieces[ia + 1])
	_swaps.clear()
	_swipe_via_viewport(a, Vector2(-20, 2), true)
	await get_tree().process_frame
	_check("viewport-routed mouse swipe emits one swap", _swaps.size() == 1 and _swaps[0][1] == grid.pieces[ia - 1])


## Push a full press/move/release gesture through Viewport.push_input so the
## real GUI routing (pick control under pointer, drag focus) is exercised.
func _swipe_via_viewport(p: Piece, delta: Vector2, use_mouse: bool) -> void:
	var tr: TextureRect = p.texture_rect
	var xf: Transform2D = tr.get_global_transform_with_canvas()
	var c: Vector2 = tr.size / 2.0
	var start: Vector2 = xf * c
	var mid: Vector2 = xf * (c + delta * 0.5)
	var end: Vector2 = xf * (c + delta)
	var vp := get_viewport()
	if use_mouse:
		vp.push_input(_mouse_button(start, true), true)
		vp.push_input(_mouse_motion(mid, mid - start), true)
		vp.push_input(_mouse_motion(end, end - mid), true)
		vp.push_input(_mouse_button(end, false), true)
	else:
		vp.push_input(_touch(start, true), true)
		vp.push_input(_drag(mid, mid - start), true)
		vp.push_input(_drag(end, end - mid), true)
		vp.push_input(_touch(end, false), true)


## Tiny helper so _swipe_dir is exercised with readable constants.
class PieceTextureDir:
	static func right() -> Vector2i: return _dir(Vector2(20, 2))
	static func left() -> Vector2i: return _dir(Vector2(-20, 3))
	static func up() -> Vector2i: return _dir(Vector2(3, -20))
	static func down() -> Vector2i: return _dir(Vector2(-4, 18))
	static func tie() -> Vector2i: return _dir(Vector2(14, 14))
	static func _dir(v: Vector2) -> Vector2i:
		return preload("res://scripts/piece_texture.gd")._swipe_dir(v)
