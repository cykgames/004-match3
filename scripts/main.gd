extends Node2D

# The main node. Handle scene changes and some inputs.
# Touch additions: restart_game() / back_to_menu() are called by the
# on-screen buttons in GameUI; Android hardware back maps to _go_back().

const UiGamePrefab = preload("res://scenes/game.tscn")
const UiGameOverPrefab = preload("res://scenes/game_over.tscn")
const UiLevelResultPrefab = preload("res://scenes/level_result.tscn")
@onready var ui_menu = $MainMenuUI
var ui_game = null
var ui_game_over = null
var ui_level_result = null

# Best-score persistence for the title screen (branding pass). Lives in
# user:// so it survives restarts; no gameplay values are touched.
const BEST_SCORE_FILE := "user://spooky_swap_best.cfg"
var _best_score := 0

# Candy-Crush progression: highest unlocked level + best stars per level.
const PROGRESS_FILE := "user://spooky_swap_progress.cfg"
var _unlocked_level := 1
var _stars: Dictionary = {}
var _current_chapter := 1

func _ready():
    # Desktop convenience only; on phones and in the browser the window IS the
    # screen. On web the canvas is already the browser viewport (device pixels),
    # so doubling it zoomed the whole 216x384 UI to 2x and cropped it (only a
    # 2.5-column slice of the level grid was visible on a phone).
    if not (OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("web")):
        get_window().size *= 2
        get_window().position = Vector2.ZERO
    Events.game_over.connect(on_game_over)
    Events.level_cleared.connect(on_level_cleared)
    Events.level_failed.connect(on_level_failed)
    # Audio layer only: the menu track plays on the title screen (Music
    # autoload, no-op in headless). Gameplay untouched.
    var mm := get_node_or_null("/root/Music")
    if mm != null and mm.has_method("play_menu"):
        mm.call("play_menu")
    # Android hardware back button (Window signal, API 33+ handled by Godot).
    get_window().go_back_requested.connect(_on_go_back_request)
    # UI roots are Controls parented to a Node2D: their anchor reference
    # area is zero, so full-rect anchors collapse to the minimum size
    # centered on the origin. Size them against the viewport instead.
    get_viewport().size_changed.connect(_refit_ui)
    _fit_ui(ui_menu)
    _best_score = _load_best_score()
    _load_progress()
    _current_chapter = LevelDefs.chapter_of(_unlocked_level)
    _refresh_best_label()
    _build_level_select()

func on_game_over(score):
    if int(score) > _best_score:
        _best_score = int(score)
        _save_best_score()
    _refresh_best_label()
    # Audio layer only: game-over sting (Music autoload, no-op in headless).
    var mm := get_node_or_null("/root/Music")
    if mm != null and mm.has_method("play_game_over"):
        mm.call("play_game_over")
    _clear_ui_game_over()
    ui_game_over = UiGameOverPrefab.instantiate()
    ui_game_over.init(score)
    add_child(ui_game_over)
    _fit_ui(ui_game_over)

func _on_btn_new_game_pressed():
    start_level(1)

## Start a specific level (level select / Next / Retry). Sets
## Events.current_level before instantiating so grid + ScoreManager
## load the right LevelDefs definition.
func start_level(level: int) -> void:
    Events.current_level = clampi(level, 1, LevelDefs.LEVEL_COUNT)
    _clear_ui_game()
    _clear_ui_game_over()
    _clear_ui_level_result()
    ui_game = UiGamePrefab.instantiate()
    add_child(ui_game)
    _fit_ui(ui_game)

func on_level_cleared(level: int, stars: int, score: int) -> void:
    _note_score(int(score))
    if level + 1 > _unlocked_level:
        _unlocked_level = level + 1
    if stars > int(_stars.get(level, 0)):
        _stars[level] = stars
    _save_progress()
    _current_chapter = LevelDefs.chapter_of(_unlocked_level)
    _build_level_select()
    var fx = get_tree().get_first_node_in_group("fx_pool")
    if fx != null and fx.has_method("celebrate_level_clear"):
        fx.call("celebrate_level_clear", stars)
    _show_level_result(true, level, stars, int(score))

func on_level_failed(level: int, score: int) -> void:
    _note_score(int(score))
    _show_level_result(false, level, 0, int(score))

func _show_level_result(cleared: bool, level: int, stars: int, score: int) -> void:
    _clear_ui_level_result()
    ui_level_result = UiLevelResultPrefab.instantiate()
    ui_level_result.init(cleared, level, stars, score)
    add_child(ui_level_result)
    _fit_ui(ui_level_result)

func _note_score(score: int) -> void:
    if score > _best_score:
        _best_score = score
        _save_best_score()
    _refresh_best_label()

## Pin a UI root Control to the viewport visible rect. Controls under a
## Node2D have a zero anchor reference area (Godot 4), so anchors alone
## cannot fill the screen; explicit size + top-left anchors are stable.
func _fit_ui(ctrl):
    if not is_instance_valid(ctrl):
        return
    ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT)
    ctrl.grow_horizontal = Control.GROW_DIRECTION_BEGIN
    ctrl.grow_vertical = Control.GROW_DIRECTION_BEGIN
    ctrl.position = Vector2.ZERO
    ctrl.size = get_viewport().get_visible_rect().size

func _refit_ui():
    _fit_ui(ui_menu)
    _fit_ui(ui_game)
    _fit_ui(ui_game_over)
    _fit_ui(ui_level_result)

func _on_btn_exit_pressed():
    get_tree().quit()

## On-screen Restart button (GameUI) delegates here.
func restart_game():
    _on_btn_new_game_pressed()

## On-screen Menu button (GameUI) delegates here.
func back_to_menu():
    _clear_ui_game()
    _clear_ui_game_over()
    _clear_ui_level_result()
    _refresh_best_label()
    _build_level_select()
    # Audio layer only: returning to the menu restores the menu track.
    var mm := get_node_or_null("/root/Music")
    if mm != null and mm.has_method("play_menu"):
        mm.call("play_menu")

# The game / game-over screens can free themselves (game_over signal,
# "Main Menu" button), so references may be freed instances: always guard
# with is_instance_valid() instead of truthiness checks.
func _clear_ui_game():
    if is_instance_valid(ui_game):
        ui_game.queue_free()
    ui_game = null

func _clear_ui_game_over():
    if is_instance_valid(ui_game_over):
        ui_game_over.queue_free()
    ui_game_over = null

func _clear_ui_level_result():
    if is_instance_valid(ui_level_result):
        ui_level_result.queue_free()
    ui_level_result = null

func _on_go_back_request():
    _go_back()

func _input(event):
    if event.is_action_pressed("GoBack"):
        _go_back()

func _go_back():
    if is_instance_valid(ui_level_result):
        _clear_ui_level_result()
    elif is_instance_valid(ui_game_over):
        _clear_ui_game_over()
    elif is_instance_valid(ui_game):
        _clear_ui_game()
    else:
        get_tree().quit()

## Compact tile look for the 50 level buttons: the shared theme 9-patch
## button needs 12px content margins on every side (min height 37), so 9
## rows of levels alone were 365px tall and pushed the whole title menu
## off a 216x384 screen. These flat boxes keep the same grey-blue tile
## colour at ~19px per row so the grid fits inside the menu's scroll area.
const LEVEL_TILE_BG := Color(0.663, 0.718, 0.706)
const LEVEL_TILE_BORDER := Color(0.78, 0.83, 0.82)

static func _level_tile_box(bg: Color, border: Color) -> StyleBoxFlat:
    var sb := StyleBoxFlat.new()
    sb.bg_color = bg
    sb.border_color = border
    sb.set_border_width_all(1)
    sb.set_corner_radius_all(3)
    sb.content_margin_left = 2
    sb.content_margin_right = 2
    sb.content_margin_top = 1
    sb.content_margin_bottom = 1
    return sb

## Level-select buttons for the current chapter (50 levels) on the
## title screen; locked levels are disabled. Only the current chapter
## is built, so the menu stays light with 500 levels. Rebuilt whenever
## progress or the chapter changes.
func _build_level_select() -> void:
    var container := get_node_or_null("MainMenuUI/Background/MarginContainer/HBoxContainer/LevelScroll/LevelSelect") as GridContainer
    if container == null:
        return
    _current_chapter = clampi(_current_chapter, 1, LevelDefs.CHAPTER_COUNT)
    var rng_range: Array = LevelDefs.chapter_range(_current_chapter)
    var lbl := get_node_or_null("MainMenuUI/Background/MarginContainer/HBoxContainer/ChapterLabel") as Label
    if lbl != null:
        lbl.text = "Chapter %d: %s (%d-%d)" % [_current_chapter,
            LevelDefs.chapter_name(rng_range[0]), rng_range[0], rng_range[1]]
    var prev_btn := get_node_or_null("MainMenuUI/Background/MarginContainer/HBoxContainer/ChapterRow/PrevChapter") as Button
    if prev_btn != null:
        prev_btn.disabled = _current_chapter <= 1
    var next_btn := get_node_or_null("MainMenuUI/Background/MarginContainer/HBoxContainer/ChapterRow/NextChapter") as Button
    if next_btn != null:
        next_btn.disabled = _current_chapter >= LevelDefs.CHAPTER_COUNT
    var cont := get_node_or_null("MainMenuUI/Background/MarginContainer/HBoxContainer/StartRow/Continue") as Button
    if cont != null:
        cont.disabled = _unlocked_level <= 1
        cont.text = "Continue · Lv %d" % mini(_unlocked_level, LevelDefs.LEVEL_COUNT)
    for c in container.get_children():
        c.queue_free()
    var sb_normal := _level_tile_box(LEVEL_TILE_BG, LEVEL_TILE_BORDER)
    var sb_hover := _level_tile_box(LEVEL_TILE_BG.lightened(0.14), LEVEL_TILE_BORDER)
    var sb_pressed := _level_tile_box(LEVEL_TILE_BG.darkened(0.18), LEVEL_TILE_BORDER)
    var sb_disabled := _level_tile_box(Color(0.42, 0.48, 0.49), Color(0.5, 0.56, 0.57))
    var sb_focus := StyleBoxEmpty.new()
    for i in range(int(rng_range[0]), int(rng_range[1]) + 1):
        var b := Button.new()
        b.custom_minimum_size = Vector2(0, 18)
        b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        b.add_theme_font_size_override("font_size", 11)
        b.add_theme_stylebox_override("normal", sb_normal)
        b.add_theme_stylebox_override("hover", sb_hover)
        b.add_theme_stylebox_override("pressed", sb_pressed)
        b.add_theme_stylebox_override("disabled", sb_disabled)
        b.add_theme_stylebox_override("focus", sb_focus)
        b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.55))
        b.text = "%d%s" % [i, " ★" if int(_stars.get(i, 0)) > 0 else ""]
        b.disabled = i > _unlocked_level
        var lvl := i
        b.pressed.connect(func(): start_level(lvl))
        container.add_child(b)
    var scroll := get_node_or_null("MainMenuUI/Background/MarginContainer/HBoxContainer/LevelScroll") as ScrollContainer
    if scroll != null:
        scroll.scroll_vertical = 0
        _scroll_to_unlocked.call_deferred(scroll, container, int(rng_range[0]), int(rng_range[1]))

## Keep the next level to play inside the level scroll area (the grid is
## taller than its viewport: 50 levels = 9 rows).
func _scroll_to_unlocked(scroll: ScrollContainer, grid: GridContainer, first: int, last: int) -> void:
    if not is_instance_valid(scroll) or not is_instance_valid(grid):
        return
    var idx := clampi(_unlocked_level, first, last) - first
    if idx < 0 or idx >= grid.get_child_count():
        return
    var btn := grid.get_child(idx) as Control
    if btn == null:
        return
    var view_h := scroll.size.y
    var max_scroll := maxf(0.0, grid.size.y - view_h)
    var want := btn.position.y - (view_h - btn.size.y) * 0.5
    scroll.scroll_vertical = int(clampf(want, 0.0, max_scroll))

func _on_btn_continue_pressed() -> void:
    start_level(mini(_unlocked_level, LevelDefs.LEVEL_COUNT))

func _on_prev_chapter_pressed() -> void:
    _current_chapter = maxi(1, _current_chapter - 1)
    _build_level_select()

func _on_next_chapter_pressed() -> void:
    _current_chapter = mini(LevelDefs.CHAPTER_COUNT, _current_chapter + 1)
    _build_level_select()

func _load_progress() -> void:
    var cfg := ConfigFile.new()
    if cfg.load(PROGRESS_FILE) != OK:
        return
    _unlocked_level = maxi(1, int(cfg.get_value("progress", "unlocked", 1)))
    _stars = {}
    for i in range(1, LevelDefs.LEVEL_COUNT + 1):
        var s := int(cfg.get_value("stars", str(i), 0))
        if s > 0:
            _stars[i] = s

func _save_progress() -> void:
    var cfg := ConfigFile.new()
    cfg.set_value("progress", "unlocked", _unlocked_level)
    for i in _stars:
        cfg.set_value("stars", str(i), int(_stars[i]))
    cfg.save(PROGRESS_FILE)

func _load_best_score() -> int:
    var cfg := ConfigFile.new()
    if cfg.load(BEST_SCORE_FILE) != OK:
        return 0
    return int(cfg.get_value("score", "best", 0))

func _save_best_score() -> void:
    var cfg := ConfigFile.new()
    cfg.set_value("score", "best", _best_score)
    cfg.save(BEST_SCORE_FILE)

func _refresh_best_label() -> void:
    var lbl := get_node_or_null("MainMenuUI/Background/MarginContainer/HBoxContainer/BestScore") as Label
    if lbl != null:
        lbl.text = "BEST %d" % _best_score
