extends Node

## W5 polish structural-fingerprint tests for 004-match3.
##
## Proves the polish work is GENUINE content, not color swaps:
##   1. SCRIPT_PARSE gate: every touched/added .gd script loads and can
##      instantiate.
##   2. Theme fingerprints: for each of the 3 themes, capture the
##      background parallax layer set (names + parallax factors + kinds),
##      the decor node set (names + kinds), the board frame StyleBox
##      structural params (corner radius / border width), the ambient FX
##      node (name + particle amount) and the UI panel styling. Themes
##      must be STRUCTURALLY distinct pairwise (different node names,
##      different layer compositions, different parallax factor tuples,
##      different frame geometry) -- not merely different colors.
##   3. FX pooling: FxPool pre-allocates a bounded pool; over-spawning
##      bursts/labels must NOT grow the node count (reuse), and pooled
##      labels must hide themselves when idle.
##   4. UI hierarchy: top/bottom bar panels with styled borders, progress
##      bar with a custom rounded fill stylebox, press-feedback script on
##      all bottom-bar buttons.
##   5. Theme reachability: theme_for_level() maps level progression to
##      themes, and Events.level_changed re-applies the theme in-game.
##   6. match3_core.gd is pinned VERBATIM upstream: MD5 must match.
##
## Run: godot --headless --path . res://tools/w5_polish_test.tscn

const GamePrefab = preload("res://scenes/game.tscn")

const TOUCHED_SCRIPTS := [
	"res://scripts/theme_defs.gd",
	"res://scripts/parallax_layer.gd",
	"res://scripts/theme_applier.gd",
	"res://scripts/fx_pool.gd",
	"res://scripts/floating_score_label.gd",
	"res://scripts/button_feedback.gd",
	"res://scripts/piece_group_tweener.gd",
	"res://scripts/grid.gd",
	"res://scripts/game_ui.gd",
	"res://scripts/score_manager.gd",
	"res://scripts/globals/events.gd",
]

## Pinned MD5 of scripts/standalone/match3_core.gd (upstream verbatim).
const MATCH3_CORE_MD5 := "f610b71f878036f844aafcdce8503ae4"

const THEME_COUNT := 3

var _passed := 0
var _failed := 0
var game: Node = null

func _ready():
	await _run_all()
	print("W5_POLISH SUMMARY: passed=%d failed=%d" % [_passed, _failed])
	print("W5_POLISH PASS" if _failed == 0 else "W5_POLISH FAIL")
	get_tree().quit(0 if _failed == 0 else 1)

func _check(name: String, cond: bool) -> void:
	if cond:
		_passed += 1
		print("  ok: " + name)
	else:
		_failed += 1
		print("  FAIL: " + name)

func _run_all():
	_test_script_parse_gate()
	_test_match3_core_pin()
	await _test_game_scene()

# ---------------------------------------------------------------- gate ----

func _test_script_parse_gate():
	for path in TOUCHED_SCRIPTS:
		var s = load(path)
		var ok := s != null
		if ok and s is GDScript:
			ok = s.can_instantiate()
		_check("script parses+instantiates: " + path.get_file(), ok)

func _test_match3_core_pin():
	var md5 := FileAccess.get_md5("res://scripts/standalone/match3_core.gd")
	_check("match3_core.gd MD5 pinned (verbatim upstream)", md5 == MATCH3_CORE_MD5)

# ---------------------------------------------------------- game scene ----

func _test_game_scene():
	game = GamePrefab.instantiate()
	add_child(game)
	var grid = game.get_node_or_null("CanvasGroup/Grid")
	if grid == null:
		_check("game scene has grid", false)
		return
	var frames := 0
	while grid.action_locked and frames < 1200:
		await get_tree().process_frame
		frames += 1
	_check("game scene reaches idle", not grid.action_locked)

	var applier = game.get_node_or_null("ThemeApplier")
	_check("ThemeApplier node exists", applier != null)
	var fx = game.get_node_or_null("CanvasGroup/Grid/FxPool")
	_check("FxPool node exists", fx != null)

	if applier != null:
		await _test_theme_fingerprints(applier)
		await _test_theme_reachability(applier)
	if fx != null:
		await _test_fx_pool(fx)
	_test_ui_hierarchy()

# ------------------------------------------------- theme fingerprints ----

func _capture_fingerprint(applier) -> Dictionary:
	var fp := {"layers": [], "decor": [], "frame": {}, "ambient": {}, "ui": {}}
	var par = game.get_node_or_null("ParallaxBG")
	if par != null:
		for c in par.get_children():
			fp["layers"].append({
				"name": str(c.name),
				"parallax": float(c.get("parallax_factor")),
				"kind": str(c.get_meta("layer_kind", "")),
			})
	var decor = game.get_node_or_null("Decor")
	if decor != null:
		for c in decor.get_children():
			fp["decor"].append({
				"name": str(c.name),
				"kind": str(c.get_meta("decor_kind", "")),
			})
	var bf = game.get_node_or_null("HBoxContainer/MarginContainer/GridBorder/BoardFrame")
	if bf != null:
		var sb: StyleBox = bf.get_theme_stylebox("panel")
		if sb != null:
			var flat := sb as StyleBoxFlat
			if flat != null:
				fp["frame"] = {
					"radius": flat.corner_radius_top_left,
					"border": flat.border_width_bottom,
					"border_color": flat.border_color,
				}
	var amb = get_tree().get_first_node_in_group("ambient_fx")
	if amb != null:
		# amount/lifetime are GPUParticles2D emitter properties.
		fp["ambient"] = {
			"name": str(amb.name),
			"amount": int(amb.amount),
			"lifetime": float(amb.lifetime),
		}
	var top_panel = game.get_node_or_null("HBoxContainer/TopBar/TopBarPanel")
	var bot_panel = game.get_node_or_null("HBoxContainer/BottomBar/BottomBarPanel")
	if top_panel != null and bot_panel != null:
		var tsb: StyleBox = top_panel.get_theme_stylebox("panel")
		var bsb: StyleBox = bot_panel.get_theme_stylebox("panel")
		var tf := tsb as StyleBoxFlat
		var bf2 := bsb as StyleBoxFlat
		fp["ui"] = {
			"top_border": tf.border_width_bottom if tf != null else -1,
			"bottom_border": bf2.border_width_top if bf2 != null else -1,
		}
	return fp

func _layer_names(fp: Dictionary) -> Array:
	var out: Array = []
	for l in fp["layers"]:
		out.append(l["name"])
	return out

func _parallax_tuple(fp: Dictionary) -> Array:
	var out: Array = []
	for l in fp["layers"]:
		out.append(l["parallax"])
	return out

func _decor_names(fp: Dictionary) -> Array:
	var out: Array = []
	for d in fp["decor"]:
		out.append(d["name"])
	return out

func _decor_kinds(fp: Dictionary) -> Array:
	var out: Array = []
	for d in fp["decor"]:
		out.append(d["kind"])
	return out

func _frame_tuple(fp: Dictionary) -> Array:
	var f: Dictionary = fp["frame"]
	return [f.get("radius", -1), f.get("border", -1)]

func _test_theme_fingerprints(applier) -> void:
	var fps: Array = []
	for i in THEME_COUNT:
		applier.apply_theme(i)
		await get_tree().process_frame
		await get_tree().process_frame
		fps.append(_capture_fingerprint(applier))

	# Per-theme structural sanity.
	for i in THEME_COUNT:
		var fp: Dictionary = fps[i]
		_check("theme %d has >=2 parallax layers" % i, fp["layers"].size() >= 2)
		_check("theme %d has >=3 decor nodes" % i, fp["decor"].size() >= 3)
		_check("theme %d layer names unique" % i, _unique(_layer_names(fp)))
		_check("theme %d decor names unique" % i, _unique(_decor_names(fp)))
		var par_ok := true
		for p in _parallax_tuple(fp):
			if not (p > 0.0 and p <= 1.0):
				par_ok = false
		_check("theme %d parallax factors in (0,1]" % i, par_ok)
		_check("theme %d frame stylebox captured" % i, not fp["frame"].is_empty())
		_check("theme %d ambient FX captured" % i, str(fp["ambient"].get("name", "")) != "")

	# Pairwise structural distinctness (NOT color-only).
	for a in THEME_COUNT:
		for b in range(a + 1, THEME_COUNT):
			_check("themes %d/%d layer name sets differ" % [a, b],
				_layer_names(fps[a]) != _layer_names(fps[b]))
			_check("themes %d/%d parallax tuples differ" % [a, b],
				_parallax_tuple(fps[a]) != _parallax_tuple(fps[b]))
			_check("themes %d/%d decor name sets differ" % [a, b],
				_decor_names(fps[a]) != _decor_names(fps[b]))
			_check("themes %d/%d decor kind sets differ" % [a, b],
				_decor_kinds(fps[a]) != _decor_kinds(fps[b]))
			_check("themes %d/%d frame geometry differs" % [a, b],
				_frame_tuple(fps[a]) != _frame_tuple(fps[b]))
			_check("themes %d/%d ambient FX differ" % [a, b],
				fps[a]["ambient"].get("name", "") != fps[b]["ambient"].get("name", ""))

	# Restore theme 0 for downstream tests.
	applier.apply_theme(0)
	await get_tree().process_frame

func _unique(arr: Array) -> bool:
	var seen := {}
	for x in arr:
		if seen.has(x):
			return false
		seen[x] = true
	return true

# ---------------------------------------------------- theme reachability --

func _test_theme_reachability(applier) -> void:
	_check("theme_for_level(1) == 0", applier.theme_for_level(1) == 0)
	_check("theme_for_level(3) == 0", applier.theme_for_level(3) == 0)
	_check("theme_for_level(4) == 1", applier.theme_for_level(4) == 1)
	_check("theme_for_level(7) == 2", applier.theme_for_level(7) == 2)
	_check("theme_for_level(10) == 0", applier.theme_for_level(10) == 0)
	# In-game reachability: level_changed signal re-applies the theme.
	if not Events.has_signal("level_changed"):
		_check("Events.level_changed signal exists", false)
		return
	Events.level_changed.emit(4)
	await get_tree().process_frame
	await get_tree().process_frame
	_check("level_changed(4) applies theme 1", applier.current_theme_index == 1)
	Events.level_changed.emit(7)
	await get_tree().process_frame
	await get_tree().process_frame
	_check("level_changed(7) applies theme 2", applier.current_theme_index == 2)
	applier.apply_theme(0)
	await get_tree().process_frame

# ------------------------------------------------------------- FX pool ----

func _count_nodes(n: Node) -> int:
	var c := 1
	for ch in n.get_children():
		c += _count_nodes(ch)
	return c

func _count_of_type(n: Node, type: String) -> int:
	var c := 0
	if type == "GPUParticles2D":
		if n is GPUParticles2D:
			c += 1
	else:
		if n.get_class() == type:
			c += 1
	for ch in n.get_children():
		c += _count_of_type(ch, type)
	return c

func _test_fx_pool(fx) -> void:
	var max_bursts: int = int(fx.get("MAX_BURSTS"))
	var max_labels: int = int(fx.get("MAX_LABELS"))
	_check("FX budget constants positive", max_bursts > 0 and max_labels > 0)
	var before := _count_nodes(fx)
	# Over-spawn: 4x the budgets. Pool must reuse, never grow.
	for i in range(max_bursts * 4):
		fx.spawn_burst(Vector2(30 + (i % 5) * 30, 60 + (i % 7) * 30), Color(1, 0.6, 0.2), 1.0)
	for i in range(max_labels * 4):
		fx.spawn_label("+%d" % (10 + i), Vector2(60, 80 + (i % 4) * 20), i % 5)
	var after := _count_nodes(fx)
	_check("pool does not grow on over-spawn (%d -> %d)" % [before, after], after == before)
	_check("burst nodes <= MAX_BURSTS", _count_of_type(fx, "GPUParticles2D") <= max_bursts)
	var label_nodes := 0
	for c in fx.get_children():
		if str(c.name).begins_with("FloatingScoreLabel"):
			label_nodes += 1
	_check("label nodes <= MAX_LABELS", label_nodes <= max_labels)
	# Idle: pooled labels hide themselves (no lingering digits over board).
	var frames := 0
	while frames < 90:
		await get_tree().process_frame
		frames += 1
	var any_visible := false
	for c in fx.get_children():
		if str(c.name).begins_with("FloatingScoreLabel") and c.visible:
			any_visible = true
	_check("pooled labels hidden when idle", not any_visible)

# --------------------------------------------------------- UI hierarchy ---

func _test_ui_hierarchy():
	var top_panel = game.get_node_or_null("HBoxContainer/TopBar/TopBarPanel")
	var bot_panel = game.get_node_or_null("HBoxContainer/BottomBar/BottomBarPanel")
	_check("TopBarPanel exists", top_panel != null)
	_check("BottomBarPanel exists", bot_panel != null)
	if top_panel != null:
		var tsb: StyleBox = top_panel.get_theme_stylebox("panel")
		var tf := tsb as StyleBoxFlat
		_check("TopBarPanel styled border", tf != null and tf.border_width_bottom > 0)
	if bot_panel != null:
		var bsb: StyleBox = bot_panel.get_theme_stylebox("panel")
		var bf2 := bsb as StyleBoxFlat
		_check("BottomBarPanel styled border", bf2 != null and bf2.border_width_top > 0)
	var progress = game.get_node_or_null("HBoxContainer/TopBar/HBoxContainer/MarginContainer/CurrentLevelProgress")
	if progress != null:
		var fill: StyleBox = progress.get_theme_stylebox("fill")
		var ff := fill as StyleBoxFlat
		_check("progress bar custom rounded fill", ff != null and ff.corner_radius_top_left > 0)
	else:
		_check("progress bar custom rounded fill", false)
	var feedback_script = load("res://scripts/button_feedback.gd")
	for btn_name in ["Shuffle", "Restart", "Back"]:
		var btn = game.get_node_or_null("HBoxContainer/BottomBar/MarginContainer/HBoxContainer/" + btn_name)
		var ok: bool = btn != null and feedback_script != null and btn.get_script() == feedback_script
		_check("button %s has press-feedback script" % btn_name, ok)
