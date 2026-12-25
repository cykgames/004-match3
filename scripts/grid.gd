extends Node2D

## Handle the UI for pieces. Any changing in the pieces happens or is called here.
## Has some important methods related to the Match 3 mechanics.
## Match 3 related methods here are methods that needs to 
## change state (movement, index, etc).

const SPRITE_SIZE = 32
const Match3Core = preload("res://scripts/standalone/match3_core.gd")
const PiecePrefab = preload("res://scenes/piece.tscn")
# Piece type -> match burst color (procedural FX; no new assets).
# Types follow PieceRes.PieceType: BAT, CANDLE, GHOST, HAT, PUMPKIN, SPIDE_WEB.
const PIECE_FX_COLORS := {
	1: Color(1.00, 0.35, 0.80),
	2: Color(1.00, 0.85, 0.20),
	3: Color(0.40, 0.90, 1.00),
	4: Color(0.65, 0.40, 1.00),
	5: Color(1.00, 0.55, 0.10),
	6: Color(0.30, 0.95, 0.55),
	7: Color(0.95, 0.95, 0.85),
	8: Color(0.50, 0.95, 0.25),
	9: Color(1.00, 0.30, 0.45),
	10: Color(1.00, 0.95, 0.25),
}
# grid dimensions
@export var grid_size_x = 6
@export var grid_size_y = 8
# ui spacement
@export var spacement = 0
# pieces that can generated
@export var pieces_resources: Array[PieceRes] = []
# multiplier for each piece type
# types are MATCH_5, MATCH_T, MATCH_4 and MATCH_3
@export var multipliers: Array[int] = []
@onready var pieces_tweener: PieceGroupTweener = $PieceGroupTweener
# can be 0, 1 or 2
var current_diffuculty = 0
var action_locked = false
var require_update = true
var rng = RandomNumberGenerator.new()
var _last_match_type: Match3Core.MatchType   
var _combo_count = 0
# the array containin the pieces
var pieces: Array[Piece] = []
# Tap-tap selection (fun-review H3): first tap selects, second adjacent tap
# swaps. Swipe gestures (_on_piece_swiped) and taps both end up emitting
# Events.swap_requested, so on_swap_requested stays the single swap gate.
var _selected: Piece = null
# most of the "match_3 logic" goes in there
# if a function needs to change the state, it will be in 
# this script instead
var match3_core: Match3Core
# Candy-Crush level state (LevelDefs). moves_left is authoritative here;
# ScoreManager mirrors it for the HUD and judges clear/fail on
# match_resolution_finished.
var moves_left: int = 0
var _level_def: Dictionary = {}
var _moves_consumed: int = 0
# Indices into pieces_resources that may spawn this level (the level
# definition's `pool` of piece type ids, resolved once per level).
var _spawn_pool: Array[int] = []

func _ready() -> void:
    rng.randomize()
    var gen_seed: int = rng.randi()
    seed(gen_seed)
    Events.current_score = 0
    print_debug("Seed:", gen_seed) 
    assert(len(multipliers) == 4)
    assert(not pieces_resources.is_empty(), "Add at least 1 piece resource")
    Events.swap_requested.connect(on_swap_requested)
    Events.shuffle_requested.connect(on_shuffle_requested)
    # Level end: freeze input until the result overlay is dismissed.
    Events.level_cleared.connect(func(_l, _s, _sc): lock_actions())
    Events.level_failed.connect(func(_l, _sc): lock_actions())
    start_level(Events.current_level)

    for i in range(grid_size_x * grid_size_y):
        pieces.push_back(null)
        
    match3_core = Match3Core.new(grid_size_x, grid_size_y)
    # Match3Core extends Node: parent it so it is freed with the grid
    # (upstream never freed it -> one leaked Node per game session).
    add_child(match3_core)

## Load a Candy-Crush level definition: move budget and the number of
## distinct piece types that spawn (difficulty is per-level now, not
## score-threshold driven). Called from _ready with Events.current_level
## (main.gd sets it before instantiating the game scene).
func start_level(level: int) -> void:
    _level_def = LevelDefs.get_level(maxi(1, level))
    moves_left = int(_level_def.get("moves", 20))
    _moves_consumed = 0
    current_diffuculty = clampi(int(_level_def.get("type_count", 3)) - 3, 0, 3)
    # Resolve the level's spawn pool (piece type ids) to indices into
    # pieces_resources. Fall back to the first `type_count` resources
    # when the definition has no pool or a type is not bound.
    _spawn_pool = []
    var pool: Array = _level_def.get("pool", [])
    for t in pool:
        for i in range(pieces_resources.size()):
            if int(pieces_resources[i].type) == int(t) and not _spawn_pool.has(i):
                _spawn_pool.append(i)
    if _spawn_pool.is_empty():
        for i in range(mini(int(_level_def.get("type_count", 3)), pieces_resources.size())):
            _spawn_pool.append(i)

## Spend one move (successful swap or shuffle). Returns false when the
## budget is already exhausted, so callers can refuse the action.
func _consume_move() -> bool:
    if moves_left <= 0:
        return false
    moves_left -= 1
    _moves_consumed += 1
    Events.move_used.emit(moves_left)
    return true

## When actios are locked the player cant send inputs, except for quit (Escape).
func lock_actions() -> void:
    action_locked = true
    Events.input_locket = true
func unlock_actions() -> void:
    action_locked = false
    Events.input_locket = false
 
## Swap 2 pieces, animating the swap. 
func swap_pieces(a, b) -> void:
    a.next_index = b.index
    b.next_index = a.index
    pieces[a.index] = b
    pieces[b.index] = a
    var both = [a, b]
    pieces_tweener.animate_position(both, grid_size_x, spacement, SPRITE_SIZE)
    await pieces_tweener.animate_position_finished 

## Swap all pieces. Each piece goes to a new random spot.
func on_shuffle_requested() -> void:
    assert(not action_locked)
    _clear_selection()
    # A shuffle costs one move (Candy-Crush style), not a level.
    if not _consume_move():
        return
    lock_actions()
    var total_pieces = grid_size_x * grid_size_y
    var to_swap: Array = []
    
    var shuffled_grid: Array = []
    for i in range(total_pieces): shuffled_grid.push_back(i)
    shuffled_grid.shuffle()

    var start = 0 if total_pieces % 2 == 0 else 1
    for i in range(start, total_pieces, 2):
        var index_a = shuffled_grid[i]
        var index_b = shuffled_grid[i+1]
        var a = pieces[index_a]
        var b = pieces[index_b]
        to_swap.push_back(a)
        to_swap.push_back(b)
        a.next_index = b.index
        b.next_index = a.index
        pieces[a.index] = b
        pieces[b.index] = a
    
    pieces_tweener.animate_position(to_swap, grid_size_x, spacement, SPRITE_SIZE)
    await pieces_tweener.animate_position_finished 
    unlock_actions()
    try_next_match()

## Emited when the user press the swap button. Can or cannot happen.
func on_swap_requested(a, b) -> void:
    _clear_selection()
    if action_locked:
        return
    if not are_neighbors(a.index, b.index):
        return
    if not (a._interactable and b._interactable):
        return
        
    lock_actions()
    await swap_pieces(a, b)
    var candidates = match3_core.get_candidate_matches_as_arrays(pieces, cmp_func)
    if candidates.is_empty():
        # No match: swap back, no move spent (Candy-Crush rule).
        await swap_pieces(a, b)
    else:
        _consume_move()
    unlock_actions()
    try_next_match()

## Tap-tap selection handler: first tap picks a piece, a second tap on an
## adjacent piece swaps them; tapping the same piece deselects; a tap on a
## non-adjacent piece moves the selection. Mirrors the drag swap path by
## emitting the same Events.swap_requested signal.
func _on_piece_clicked(p: Piece) -> void:
    if action_locked:
        return
    if not p._interactable:
        return
    if _selected == null:
        _selected = p
        p.set_selected(true)
    elif _selected == p:
        _selected.set_selected(false)
        _selected = null
    elif are_neighbors(_selected.index, p.index):
        var a := _selected
        a.set_selected(false)
        _selected = null
        Events.swap_requested.emit(a, p)
    else:
        _selected.set_selected(false)
        _selected = p
        p.set_selected(true)

## Swipe handler: a swipe commits a swap with the neighbour one cell in the
## swipe direction (dominant axis resolved by piece_texture). Out-of-board or
## non-interactable targets are ignored, so the piece simply stays put; a
## neighbour swap that yields no match is undone by on_swap_requested (the
## piece animates back to its own cell).
func _on_piece_swiped(p: Piece, dir: Vector2i) -> void:
    if action_locked or p == null or not is_instance_valid(p):
        return
    if not p._interactable or p.index < 0 or dir == Vector2i.ZERO:
        return
    var col = p.index % grid_size_x
    @warning_ignore("integer_division")
    var row = int(p.index / grid_size_x)
    var target_col = col + dir.x
    var target_row = row + dir.y
    if target_col < 0 or target_col >= grid_size_x:
        return
    if target_row < 0 or target_row >= grid_size_y:
        return
    var neighbor: Piece = pieces[target_row * grid_size_x + target_col]
    if neighbor == null or not is_instance_valid(neighbor) or not neighbor._interactable:
        return
    _clear_selection()
    Events.swap_requested.emit(p, neighbor)

func _clear_selection() -> void:
    if _selected != null and is_instance_valid(_selected):
        _selected.set_selected(false)
    _selected = null

## Create a new piece and add it as a child.  
func create_piece_as_child(index) -> Piece:
    var new_piece = PiecePrefab.instantiate()
    
    var rand_piece_res = pieces_resources[_spawn_pool[randi_range(0, _spawn_pool.size() - 1)]]
    
    new_piece.init(rand_piece_res, grid_size_x)
    # todo: create a single function for position
    var p_col = (index % grid_size_x)
    var p_row = 0
    var p_pos = Vector2(p_col * (SPRITE_SIZE + spacement), p_row * (SPRITE_SIZE + spacement))
    new_piece.position = p_pos
    add_child(new_piece)
    new_piece.index = index
    new_piece.piece_clicked.connect(_on_piece_clicked)
    new_piece.piece_swiped.connect(_on_piece_swiped)
    
    return new_piece

## Starting from the 2nd row from bottom to top, try to move
## all pieces 1 row to the bottom.
func try_move_all_pieces_1_row_down() -> Array:
    # first row is dispenser
    # last row ignored
    var moved_pieces = []
    var start = grid_size_x * (grid_size_y - 1) - 1
    var end = -1
    var step = -1
    for i in range(start, end, step):
        @warning_ignore("integer_division")
        var row = int(i / grid_size_x) 
        var col = i % grid_size_x
        var index_bellow = (row + 1) * grid_size_x + col
        assert(index_bellow >= 0 and index_bellow < grid_size_x * grid_size_y)
        if pieces[index_bellow] == null and pieces[i] != null:
            moved_pieces.push_back(pieces[i])
            pieces[i].next_index = index_bellow
            pieces[index_bellow] = pieces[i]
            pieces[i] = null
    return moved_pieces

## The "Dispenser" is the first row where pieces are created.
## It's not visible in the UI. Pieces created there are moved to the bottom
## when necessary.
## For each piece in the dispenser, if it is empty (null),
## add a new piece.
func fill_dispenser() -> bool:
    var one_or_more_filled = false
    for i in range(0, grid_size_x):
        if pieces[i] == null:
            var p = create_piece_as_child(i)
            pieces[i] = p
            one_or_more_filled = true
            
    return one_or_more_filled

## Debug variable used to ensure that this method is not called twice
## before the first call finish.
var __debug_match_call_count = 0
## Try to find a new match (user score).
func try_next_match() -> void:
    # This should ALWAYS be true or bad things will happen.
    # If it's more that 1, that means that this function was called some 
    # other place and it's still awaiting some signal. Calling again may 
    # queue_free() nodes that are being awaited, so don't.
    __debug_match_call_count += 1
    assert(__debug_match_call_count == 1)
    # VERY IMPORTANT. NOT USE BEFORE READ.
    
    if action_locked:
        return
    
    lock_actions()
    require_update = true
    _combo_count = -1
    # require update is triggered when there is "candidates"
    # candidates are matchable-pieces (pieces that can be scored)
    while require_update:
        _combo_count += 1
        Events.combo_changed.emit(_combo_count)
        if _combo_count == 1:
            Events.combo_started.emit()
        
        # continually move the pieces down until it can no longer
        while true:
            fill_dispenser()
            var dropped_pieces = try_move_all_pieces_1_row_down()
            if dropped_pieces.is_empty():
                break
            else:
                pieces_tweener.animate_position(dropped_pieces, grid_size_x, spacement, SPRITE_SIZE)
                await pieces_tweener.animate_position_finished
        
        # handles the match (score)
        match3_core.reset_removed_from_poll()
        var candidates = match3_core.get_candidate_matches_as_arrays(pieces, cmp_func)
        
        var next_match: Match3Core.MatchData = match3_core.get_most_valuable_match(candidates)
        match3_core.remove_from_poll(next_match.indexes)
        
        require_update = not candidates.is_empty()
        
        var scored_pieces: Array = next_match.indexes.map(func(x): return pieces[x])
        if not scored_pieces.is_empty():
            _last_match_type = next_match.type
            var multiplier = multipliers[4 - _last_match_type] # skip "NO_MATCH"
            multiplier = multiplier + _combo_count
            # Collect-goal bookkeeping: report cleared types for this batch.
            var type_counts := {}
            for p in scored_pieces:
                if p != null and is_instance_valid(p):
                    var t := int(p._piece_res.type)
                    type_counts[t] = int(type_counts.get(t, 0)) + 1
            if not type_counts.is_empty():
                Events.piece_type_matched.emit(type_counts)
            pieces_tweener.animate_score(scored_pieces, multiplier, _combo_count)
            _spawn_match_fx(scored_pieces, multiplier, _combo_count)
            await pieces_tweener.animate_score_finished
        
        var indexes_removed_from_poll = match3_core.get_removed_from_poll_indexes()
        
        for i in indexes_removed_from_poll:
            pieces[i].queue_free()
            pieces[i] = null
        
    unlock_actions()
    Events.combo_ended.emit(_combo_count)
    if Events.current_level < 0:
        Events.game_over.emit(Events.current_score)
    # Cascades settled: ScoreManager judges clear/fail here (only after
    # at least one move was spent, so the opening cascade never ends a
    # level on its own).
    if _moves_consumed > 0:
        Events.match_resolution_finished.emit()

    __debug_match_call_count -= 1

## Used to compare pieces. This method is passed to "match_3_core.gd" to 
## check for equality. 
func cmp_func(a: Piece, b: Piece) -> bool:
    if a.used or b.used: return false
    
    var match_with = b._piece_res.matches.any(func (x):
        return x == a._piece_res.type
    )
    return match_with

## Return true the pieces a and b are ajacent to each other (diagonally doesn't counts).
func are_neighbors(a, b) -> bool:
    var col_a = a % grid_size_x
    var col_b = b % grid_size_x
    var row_a = int(a / grid_size_x)
    var row_b = int(b / grid_size_x)
    
    var v_neighbor = (col_a == col_b) and (abs(row_a - row_b) == 1)
    var h_neighbor = (row_a == row_b) and (abs(col_a - col_b) == 1)
    
    return v_neighbor or h_neighbor

## W5 polish: spawn pooled match FX (particle bursts per scored piece, plus
## a floating label for big matches / combos). Uses the FxPool ring buffers,
## so no nodes are allocated here. Positions are grid-local (FxPool is a
## child of Grid at the origin).
func _spawn_match_fx(scored_pieces: Array, multiplier: int, combo: int) -> void:
    var fx = get_tree().get_first_node_in_group("fx_pool")
    if fx == null or not fx.has_method("spawn_burst"):
        return
    var centroid := Vector2.ZERO
    var count := 0
    var pts := 0
    for p in scored_pieces:
        if p == null or not is_instance_valid(p):
            continue
        var col: Color = PIECE_FX_COLORS.get(int(p._piece_res.type), Color.WHITE)
        fx.spawn_burst(p.position, col, 1.0 + 0.25 * mini(combo, 4))
        # VFX pass: soft additive halo pop under the particle burst (pooled,
        # self-hiding; no nodes allocated here).
        if fx.has_method("spawn_halos"):
            fx.spawn_halos(p.position, col, 1.0 + 0.25 * mini(combo, 4))
        centroid += p.position
        count += 1
        pts += int(p._piece_res.points) * multiplier
    if count == 0:
        return
    centroid /= float(count)
    # VFX pass: one-shot screen flash for big cascades / combo pops only
    # (never on plain 3-matches or every swap). No-op in headless.
    if combo >= 2 or count >= 5:
        var vfx = get_node_or_null("/root/VisualFx")
        if vfx != null and vfx.has_method("flash"):
            var warm := Color(1.0, 0.62, 0.25)
            vfx.flash(warm, 0.20 + 0.02 * mini(combo, 4), 5.0)
    # Floating label only for big matches (4+) or cascades (combo >= 2):
    # keeps the board readable and never lingers (0.35s rise+fade).
    if count >= 4:
        fx.spawn_label("+" + str(pts), centroid + Vector2(0.0, -18.0), combo)
    elif combo >= 2:
        fx.spawn_label("COMBO x" + str(combo + 1), centroid + Vector2(0.0, -18.0), combo)
