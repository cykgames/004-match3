extends Node

## Headless regression test for the title-menu layout.
##
## Run: godot --headless --path . res://tools/test_menu_layout.tscn
##
## Bug being guarded (2026-12-26): the title screen was one long VBox of 12
## children; 50 level buttons with the theme 9-patch (12px content margins,
## 37px min height) filled 365px alone, so the VBox was ~671px tall on a
## 216x384 screen. Godot centres overflowing VBox content, so on phones the
## only thing visible was a wall of numbered grey tiles (title, Continue,
## New Game, Exit all pushed off screen). Fix: StartRow / ChapterRow put the
## button pairs side by side, the level grid is a compact-styled
## GridContainer inside a ScrollContainer, and everything must stay inside
## the visible rect at both 216x384 (design) and 216x461 (phone web).

var _passed := 0
var _failed := 0
var _host: Node


func _ready() -> void:
	await _run_all()
	print("TEST_MENU_LAYOUT SUMMARY: passed=%d failed=%d" % [_passed, _failed])
	if _failed == 0:
		print("TEST_MENU_LAYOUT PASS")
	else:
		print("TEST_MENU_LAYOUT FAIL")
	get_tree().quit(0 if _failed == 0 else 1)


func _check(test_name: String, cond: bool) -> void:
	if cond:
		_passed += 1
		print("  ok: " + test_name)
	else:
		_failed += 1
		print("  FAIL: " + test_name)


func _run_all() -> void:
	await _check_view(Vector2i(432, 768), "design")
	await _check_view(Vector2i(824, 1760), "phone")
	await _check_scroll_to_unlocked()


## Build the real main scene for a given window size and assert that the
## whole title menu stays inside the visible rect.
func _check_view(win: Vector2i, label: String) -> void:
	var main := await _spawn_main(win)
	var menu: Control = main.get_node("MainMenuUI")
	var vis := Vector2.ZERO
	var msize := menu.size
	var vbox: Control = menu.get_node("Background/MarginContainer/HBoxContainer")
	var vpos := vbox.position
	var vsize := vbox.size
	var vrect := Rect2(vpos, vsize)
	_check("%s: vbox fills inside the menu rect (%s in %s)" % [label, vrect, Rect2(Vector2.ZERO, msize)],
			vpos.x >= -0.5 and vpos.y >= -0.5 \
			and vpos.x + vsize.x <= msize.x + 0.5 \
			and vpos.y + vsize.y <= msize.y + 0.5)
	var worst := ""
	var bad := 0
	for ch in vbox.get_children():
		var c := ch as Control
		if c == null:
			continue
		var r := Rect2(c.position, c.size)
		if c.position.y < -0.5 or c.position.y + c.size.y > vsize.y + 0.5 \
				or c.position.x < -0.5 or c.position.x + c.size.x > vsize.x + 0.5:
			bad += 1
			worst += " %s=%s" % [c.name, r]
	_check("%s: every menu child inside the vbox (%d outside)%s" % [label, bad, worst], bad == 0)
	# The level grid must live in the scroll viewport and have room to show
	# several rows without pushing the other controls away.
	var scroll := vbox.get_node_or_null("LevelScroll") as ScrollContainer
	var grid := scroll.get_node_or_null("LevelSelect") as GridContainer if scroll != null else null
	_check("%s: LevelScroll + LevelSelect exist" % label, scroll != null and grid != null)
	if scroll != null and grid != null:
		_check("%s: 50 level buttons" % label, grid.get_child_count() == 50)
		_check("%s: scroll viewport %s shows >=4 rows (>=90px)" % [label, str(scroll.size)],
				scroll.size.y >= 90.0)
		var first := grid.get_child(0) as Control
		_check("%s: level tile sized like a compact tile (%s)" % [label, str(first.size)],
				first != null and first.size.y <= 24.0 and first.size.x >= 20.0)
	_check("%s: visible rect is the expected %s" % [label, str(get_viewport().get_visible_rect().size)],
			get_viewport().get_visible_rect().size.x == 216.0)
	main.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame


## After unlocking level 30 the matching tile must be enabled and the scroll
## must move so the tile is on screen (the grid is taller than the viewport
## at design height).
func _check_scroll_to_unlocked() -> void:
	var main := await _spawn_main(Vector2i(432, 768))
	main._unlocked_level = 30
	main._current_chapter = 1
	main._build_level_select()
	await get_tree().process_frame
	await get_tree().process_frame
	var scroll := main.get_node("MainMenuUI/Background/MarginContainer/HBoxContainer/LevelScroll") as ScrollContainer
	var grid := scroll.get_node("LevelSelect") as GridContainer
	var b29 := grid.get_child(29) as Button
	var b30 := grid.get_child(30) as Button
	_check("unlock: level 30 enabled", b29 != null and not b29.disabled)
	_check("unlock: level 31 still locked", b30 != null and b30.disabled)
	var top := b29.position.y - scroll.scroll_vertical
	_check("unlock: level 30 tile inside the scroll viewport (y=%.1f, view=%.1f)" % [top, scroll.size.y],
			top >= -0.5 and top + b29.size.y <= scroll.size.y + 0.5)
	main.queue_free()
	await get_tree().process_frame


func _spawn_main(win: Vector2i) -> Node:
	if _host != null and is_instance_valid(_host):
		_host.queue_free()
		await get_tree().process_frame
	_host = Node.new()
	add_child(_host)
	get_window().size = win
	# main._ready doubles a desktop window; pin the target size again so the
	# test exercises the intended phone shape regardless of platform.
	get_window().size = win
	var ps := load("res://scenes/main.tscn") as PackedScene
	var main := ps.instantiate()
	_host.add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	return main
