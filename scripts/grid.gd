extends Node2D

## Handle the UI for pieces. Any changing in the pieces happens or is called here.
## Has some important methods related to the Match 3 mechanics.
## Match 3 related methods here are methods that needs to 
## change state (movement, index, etc).

const SPRITE_SIZE = 32
const Match3Core = preload("res://scripts/standalone/match3_core.gd")
const PiecePrefab = preload("res://scenes/piece.tscn")
# Piece type -> match burst color. Aligned with the candy palette
# (vivid, well-separated hues: red / orange / yellow / green / blue / purple).
const PIECE_FX_COLORS := {
	# Types 1-6: candy tokens (candy pass art).
	1: Color(0.96, 0.22, 0.30),
	2: Color(1.00, 0.58, 0.14),
	3: Color(1.00, 0.90, 0.22),
	4: Color(0.22, 0.86, 0.46),
	5: Color(0.22, 0.50, 1.00),
	6: Color(0.74, 0.30, 1.00),
	# Types 7-10: bright Halloween tokens (level-system art).
	7: Color(0.95, 0.95, 0.85),
	8: Color(0.50, 0.95, 0.25),
	9: Color(1.00, 0.30, 0.45),
	10: Color(1.00, 0.95, 0.25),
	# Types 11-22: extended themes (docs/design/pieces_art.md).
	11: Color(1.00, 0.37, 0.64),  # CAT pink
	12: Color(1.00, 0.18, 0.38),  # ROSE red-pink
	13: Color(0.00, 0.81, 1.00),  # BALLOON cyan
	14: Color(1.00, 0.62, 0.11),  # CLOCK orange
	15: Color(0.18, 0.61, 1.00),  # MARBLE blue
	16: Color(0.88, 0.48, 0.16),  # CHOCOLATE caramel
	17: Color(0.24, 0.90, 0.55),  # DESSERT mint
	18: Color(1.00, 0.30, 0.55),  # DONUT pink
	19: Color(0.72, 0.42, 1.00),  # PLANET violet
	20: Color(1.00, 0.42, 0.10),  # BLACK_HOLE accretion orange
	21: Color(1.00, 0.84, 0.04),  # SUN yellow
	22: Color(0.70, 0.53, 1.00),  # SPINNING_TOP violet
}
## Chain escalation cap: each special blast wave adds +1 multiplier up to this.
const MAX_CHAIN_BONUS := 4
## Hard safety bound for special chain expansion (the fixpoint is <= N anyway).
const MAX_CHAIN_WAVES := 12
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
# --- special pieces / chain reactions (candy pass) ---
## Cells involved in the last accepted swap ([a.index, b.index] after swap);
## consumed by the first try_next_match() iteration to place the new special.
var _last_swap_cells: Array = []
## Swap-triggered clear plan (special+special / rainbow pairing), consumed by
## the first iteration as extra chain seeds.
var _pending_special_clear: Array = []
## Bonus multiplier from the deepest chain wave this iteration.
var _chain_bonus := 0
## [[cell_index, special_kind], ...] produced by _expand_chain() for FX.
var _chain_origins: Array = []
## Specials are only CREATED after the first accepted player swap, so the
## opening cascade stays special-free (and the headless swap tests stay valid).
var _specials_armed := false
## Running count of specials created this game (also read by tests).
var _special_created := 0
var _shake_tween: Tween = null
var _shake_base := Vector2.ZERO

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
    Events.medium_dificulty_reached.connect(func(): current_diffuculty += 1)
    Events.hard_dificulty_reached.connect(func(): current_diffuculty += 1)
    # Level end: freeze input until the result overlay is dismissed.
    Events.level_cleared.connect(func(_l, _s, _sc): lock_actions())
    Events.level_failed.connect(func(_l, _sc): lock_actions())
    _shake_base = position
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
    _cancel_black_hole_pulls()

## Cancel in-flight black-hole suction nudges before the board moves. Each
## pull tween's return step targets the neighbour position captured when the
## pull started; if a swap/fall moves the piece first, that step snaps it
## back to the stale cell (visually "lifting" it by the rows it moved). Every
## board movement goes through lock_actions() first, so cancelling here (and
## restoring the captured home position) closes the race.
func _cancel_black_hole_pulls() -> void:
    for p in pieces:
        if p == null or not is_instance_valid(p):
            continue
        if p.has_meta("bh_pull_tween"):
            var tw = p.get_meta("bh_pull_tween")
            if tw != null and tw.is_valid():
                tw.kill()
            p.remove_meta("bh_pull_tween")
        if p.has_meta("bh_pull_home"):
            p.position = p.get_meta("bh_pull_home")
            p.remove_meta("bh_pull_home")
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

    var fx = _fx_pool()
    lock_actions()
    await swap_pieces(a, b)
    var candidates = match3_core.get_candidate_matches_as_arrays(pieces, cmp_func)
    var plan: Array = _plan_special_swap(a, b)
    if candidates.is_empty() and plan.is_empty():
        # No match: swap back, no move spent (Candy-Crush rule).
        if fx != null and fx.has_method("play_event_fx"):
            fx.play_event_fx("invalid", (a.position + b.position) * 0.5, Color(1.0, 0.45, 0.40), 0)
        await swap_pieces(a, b)
    else:
        _consume_move()
        _specials_armed = true
        _pending_special_clear = plan
        _last_swap_cells = [a.index, b.index]
        if a.special != Piece.Special.NONE and b.special != Piece.Special.NONE:
            Events.special_combo.emit(int(a.special), int(b.special))
            _play_combo_plan_fx(a, b)
        if fx != null and fx.has_method("play_event_fx"):
            fx.play_event_fx("swap", b.position, Color.WHITE, 0)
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
        __debug_match_call_count -= 1
        return
    
    lock_actions()
    require_update = true
    _combo_count = -1
    var swapped_cells: Array = _last_swap_cells.duplicate()
    _last_swap_cells = []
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

        # Special piece creation: a 4-match / T-shape / 5-match upgrades one
        # of the matched cells into a striped / bomb / rainbow special that
        # survives the clear (unless a same-iteration blast hits it).
        var spawn_cell := -1
        var spawn_kind: int = Piece.Special.NONE
        if _specials_armed and next_match.type != Match3Core.MatchType.NO_MATCH:
            spawn_kind = _kind_for_match(next_match)
            if spawn_kind != Piece.Special.NONE:
                spawn_cell = _pick_special_cell(next_match, swapped_cells)
                if spawn_cell >= 0 and (pieces[spawn_cell] == null or not is_instance_valid(pieces[spawn_cell])):
                    spawn_cell = -1
                    spawn_kind = Piece.Special.NONE

        var seeds: Array = []
        for i in next_match.indexes:
            if i != spawn_cell:
                seeds.append(i)
        if _combo_count == 0 and not _pending_special_clear.is_empty():
            seeds.append_array(_pending_special_clear)
        if _combo_count == 0:
            _pending_special_clear = []

        # Chain expansion: every special caught in the clear fires its own
        # blast (row / col / 3x3 / color sweep), which can hit more specials.
        var cleared: Array = _expand_chain(seeds)
        if not cleared.is_empty():
            match3_core.remove_from_poll(cleared)

        require_update = (not candidates.is_empty()) or (not cleared.is_empty())

        if spawn_cell >= 0 and not (spawn_cell in cleared):
            var sp: Piece = pieces[spawn_cell]
            if sp != null and is_instance_valid(sp):
                sp.make_special(spawn_kind, int(sp._piece_res.type))
                _special_created += 1
                Events.special_created.emit(int(spawn_kind), int(sp._piece_res.type))
                _spawn_special_create_fx(sp, spawn_kind)

        var scored_pieces: Array = []
        for i in cleared:
            if i >= 0 and i < pieces.size() and pieces[i] != null and is_instance_valid(pieces[i]):
                scored_pieces.append(pieces[i])
        if not scored_pieces.is_empty():
            var base_mult: int = 1
            if next_match.type != Match3Core.MatchType.NO_MATCH:
                _last_match_type = next_match.type
                base_mult = multipliers[4 - int(_last_match_type)] # skip "NO_MATCH"
            var multiplier: int = base_mult + _combo_count + _chain_bonus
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
            _spawn_chain_fx(_chain_origins, _combo_count)
            await pieces_tweener.animate_score_finished
        
        for i in cleared:
            if pieces[i] != null and is_instance_valid(pieces[i]):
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
    # Rainbow color bombs never join a normal color match; they only fire
    # through the swap / chain paths.
    if a.special == Piece.Special.RAINBOW or b.special == Piece.Special.RAINBOW:
        return false
    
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

# ---------------------------------------------------------------- specials --

func _fx_pool():
    return get_tree().get_first_node_in_group("fx_pool")

## MatchData -> special kind to create.
func _kind_for_match(next_match: Match3Core.MatchData) -> int:
    match next_match.type:
        Match3Core.MatchType.MATCH_4:
            var idxs: Array = next_match.indexes
            if idxs.size() >= 2:
                var r0 := int(idxs[0] / grid_size_x)
                var r1 := int(idxs[1] / grid_size_x)
                # Horizontal 4-match -> row clearer; vertical -> column clearer.
                return Piece.Special.STRIPED_H if r0 == r1 else Piece.Special.STRIPED_V
            return Piece.Special.STRIPED_H
        Match3Core.MatchType.MATCH_T:
            return Piece.Special.BOMB
        Match3Core.MatchType.MATCH_5:
            return Piece.Special.RAINBOW
    return Piece.Special.NONE

## Which matched cell becomes the special. Prefers the cell the player just
## swapped into, then the T junction, then the sequence middle.
func _pick_special_cell(next_match: Match3Core.MatchData, swapped_cells: Array) -> int:
    var idxs: Array = next_match.indexes
    if idxs.is_empty():
        return -1
    if swapped_cells.size() == 2:
        if swapped_cells[1] in idxs:
            return swapped_cells[1]
        if swapped_cells[0] in idxs:
            return swapped_cells[0]
    if next_match.type == Match3Core.MatchType.MATCH_T:
        for i in idxs:
            var r: int = int(i / grid_size_x)
            var c: int = int(i) % int(grid_size_x)
            var nr := 0
            var nc := 0
            for j in idxs:
                if int(j / grid_size_x) == r:
                    nr += 1
                if j % grid_size_x == c:
                    nc += 1
            if nr >= 3 and nc >= 3:
                return i
        return idxs[idxs.size() / 2]
    if next_match.type == Match3Core.MatchType.MATCH_5:
        return idxs[2] if idxs.size() > 2 else idxs[0]
    if next_match.type == Match3Core.MatchType.MATCH_4:
        return idxs[1] if idxs.size() > 1 else idxs[0]
    return -1

## A cell is blastable when it is a real board cell (not the hidden dispenser
## row 0) holding a live piece.
func _blast_ok(i: int) -> bool:
    return i >= 0 and i < pieces.size() and int(i / grid_size_x) >= 1 \
        and pieces[i] != null and is_instance_valid(pieces[i])

## Cells a special piece clears when it fires.
func _blast_targets(i: int, p: Piece) -> Array:
    var r: int = int(i / grid_size_x)
    var c: int = int(i) % int(grid_size_x)
    var out: Array = []
    match p.special:
        Piece.Special.STRIPED_H:
            for cc in range(grid_size_x):
                out.append(r * grid_size_x + cc)
        Piece.Special.STRIPED_V:
            for rr in range(1, grid_size_y):
                out.append(rr * grid_size_x + c)
        Piece.Special.BOMB:
            for rr in range(maxi(1, r - 1), mini(grid_size_y - 1, r + 1) + 1):
                for cc in range(maxi(0, c - 1), mini(grid_size_x - 1, c + 1) + 1):
                    out.append(rr * grid_size_x + cc)
        Piece.Special.RAINBOW:
            var t: int = p.rainbow_color if p.rainbow_color >= 0 else int(p._piece_res.type)
            for j in range(grid_size_x, grid_size_x * grid_size_y):
                if pieces[j] != null and is_instance_valid(pieces[j]) \
                        and int(pieces[j]._piece_res.type) == t:
                    out.append(j)
    return out

## BFS through specials to fixpoint. Returns the sorted deduped list of all
## cleared board cells; specials found in the set expand their blast first.
func _expand_chain(seeds: Array) -> Array:
    var cleared := {}
    var queue: Array = []
    for i in seeds:
        if _blast_ok(i) and not cleared.has(i):
            cleared[i] = 0
            queue.push_back(i)
    var head := 0
    var max_wave := 0
    _chain_origins = []
    while head < queue.size():
        var i: int = queue[head]
        head += 1
        var p: Piece = pieces[i]
        if p == null or not is_instance_valid(p) or p.special == Piece.Special.NONE:
            continue
        var wave: int = int(cleared[i]) + 1
        if wave > MAX_CHAIN_WAVES:
            continue
        _chain_origins.append([i, p.special, wave])
        var added: Array = []
        for t in _blast_targets(i, p):
            if _blast_ok(t) and not cleared.has(t):
                cleared[t] = wave
                added.append(t)
        if not added.is_empty():
            queue.append_array(added)
            max_wave = maxi(max_wave, wave)
    _chain_bonus = mini(max_wave, MAX_CHAIN_BONUS)
    if not _chain_origins.is_empty():
        Events.chain_reacted.emit(_chain_origins.size(), max_wave)
    var out: Array = cleared.keys()
    out.sort()
    return out

func _dedup_indexes(arr: Array) -> Array:
    var seen := {}
    var out: Array = []
    for x in arr:
        if not seen.has(x):
            seen[x] = true
            out.append(x)
    return out

## Swap-triggered special plans (before any normal match check): returns the
## seed cells to clear, or [] when the pair does not combine.
func _plan_special_swap(a: Piece, b: Piece) -> Array:
    if a == null or b == null:
        return []
    var sa: int = a.special
    var sb: int = b.special
    if sa == Piece.Special.NONE and sb == Piece.Special.NONE:
        return []
    var ia: int = a.index
    var ib: int = b.index
    if ia < 0 or ib < 0:
        return []
    var N: int = grid_size_x * grid_size_y
    # rainbow + rainbow: wipe the whole board.
    if sa == Piece.Special.RAINBOW and sb == Piece.Special.RAINBOW:
        var all_cells: Array = []
        for i in range(grid_size_x, N):
            all_cells.append(i)
        return all_cells
    # rainbow + anything: clear every piece of the partner's color. If the
    # partner is itself a special, convert that whole color into the same
    # special kind first so the expansion detonates them all (chain).
    if sa == Piece.Special.RAINBOW or sb == Piece.Special.RAINBOW:
        var rain: Piece = a if sa == Piece.Special.RAINBOW else b
        var other: Piece = b if sa == Piece.Special.RAINBOW else a
        var rain_idx: int = ia if a == rain else ib
        var target_type: int = int(other._piece_res.type)
        var kind: int = other.special
        var out: Array = []
        if kind != Piece.Special.NONE and kind != Piece.Special.RAINBOW:
            for i in range(grid_size_x, N):
                var q: Piece = pieces[i]
                if q != null and is_instance_valid(q) and q != rain \
                        and int(q._piece_res.type) == target_type \
                        and q.special == Piece.Special.NONE:
                    q.make_special(kind, target_type)
                    out.append(i)
        else:
            for i in range(grid_size_x, N):
                var q2: Piece = pieces[i]
                if q2 != null and is_instance_valid(q2) and q2 != rain \
                        and int(q2._piece_res.type) == target_type:
                    out.append(i)
        out.append(rain_idx)
        return _dedup_indexes(out)
    # both are striped/bomb specials: combined effect centred on b's cell.
    if sa != Piece.Special.NONE and sb != Piece.Special.NONE:
        var striped_a: bool = sa == Piece.Special.STRIPED_H or sa == Piece.Special.STRIPED_V
        var striped_b: bool = sb == Piece.Special.STRIPED_H or sb == Piece.Special.STRIPED_V
        var rb: int = int(ib / grid_size_x)
        var cb: int = int(ib) % int(grid_size_x)
        var out2: Array = []
        if sa == Piece.Special.BOMB and sb == Piece.Special.BOMB:
            for r in range(maxi(1, rb - 2), mini(grid_size_y - 1, rb + 2) + 1):
                for c in range(maxi(0, cb - 2), mini(grid_size_x - 1, cb + 2) + 1):
                    out2.append(r * grid_size_x + c)
            return _dedup_indexes(out2)
        if striped_a and striped_b:
            for c in range(grid_size_x):
                out2.append(rb * grid_size_x + c)
            for r in range(1, grid_size_y):
                out2.append(r * grid_size_x + cb)
            return _dedup_indexes(out2)
        if (striped_a and sb == Piece.Special.BOMB) or (striped_b and sa == Piece.Special.BOMB):
            for r in range(maxi(1, rb - 1), mini(grid_size_y - 1, rb + 1) + 1):
                for c in range(grid_size_x):
                    out2.append(r * grid_size_x + c)
            for r2 in range(1, grid_size_y):
                for c2 in range(maxi(0, cb - 1), mini(grid_size_x - 1, cb + 1) + 1):
                    out2.append(r2 * grid_size_x + c2)
            return _dedup_indexes(out2)
    return []

## FX for a newly created special piece (chime + its match-type flourish).
func _spawn_special_create_fx(p: Piece, kind: int) -> void:
    var fx = _fx_pool()
    if fx == null or not fx.has_method("play_event_fx"):
        return
    var col: Color = PIECE_FX_COLORS.get(int(p._piece_res.type), Color.WHITE)
    match kind:
        Piece.Special.BOMB:
            fx.play_event_fx("mt", p.position, col, _combo_count)
        Piece.Special.RAINBOW:
            fx.play_event_fx("m5", p.position, col, _combo_count)
        _:
            fx.play_event_fx("m4", p.position, col, _combo_count)

## FX for specials that fired during the chain expansion.
func _spawn_chain_fx(origins: Array, combo: int) -> void:
    if origins.is_empty():
        return
    var fx = _fx_pool()
    if fx == null or not fx.has_method("play_event_fx"):
        return
    for entry in origins:
        var i: int = int(entry[0])
        var kind: int = int(entry[1])
        if i < 0 or i >= pieces.size():
            continue
        var p: Piece = pieces[i]
        if p == null or not is_instance_valid(p):
            continue
        var col: Color = PIECE_FX_COLORS.get(int(p._piece_res.type), Color.WHITE)
        var fx_kind := "bomb"
        match kind:
            Piece.Special.STRIPED_H: fx_kind = "stripe_h"
            Piece.Special.STRIPED_V: fx_kind = "stripe_v"
            Piece.Special.BOMB: fx_kind = "bomb"
            Piece.Special.RAINBOW: fx_kind = "rainbow"
        # Stagger by BFS wave so the chain visually propagates instead of
        # flashing all origins at once (docs/design/fx.md T4).
        var delay := 0.0
        if entry.size() > 2:
            delay = float(int(entry[2]) - 1) * 0.07
        if delay <= 0.0:
            fx.play_event_fx(fx_kind, p.position, col, combo)
        else:
            var timer := get_tree().create_timer(delay)
            var cb := func() -> void:
                if is_instance_valid(p):
                    fx.play_event_fx(fx_kind, p.position, col, combo)
            timer.timeout.connect(cb, CONNECT_ONE_SHOT)
    fx.shake(minf(0.35 + 0.12 * minf(float(origins.size()), 4.0), 0.9), 0.20)

## Dedicated FX for a special+special swap (docs/design/fx.md T5): one
## flourish per plan shape, fired once at the swap center.
func _play_combo_plan_fx(a: Piece, b: Piece) -> void:
    var fx = _fx_pool()
    if fx == null or not fx.has_method("play_event_fx"):
        return
    var center: Vector2 = b.position
    var sa: int = int(a.special)
    var sb: int = int(b.special)
    var is_stripe_a := sa == Piece.Special.STRIPED_H or sa == Piece.Special.STRIPED_V
    var is_stripe_b := sb == Piece.Special.STRIPED_H or sb == Piece.Special.STRIPED_V
    if sa == Piece.Special.RAINBOW and sb == Piece.Special.RAINBOW:
        # FX2 (2026-12-25): rainbow + rainbow wipes the whole board -- give
        # it the dedicated full-screen cross-beam flourish.
        fx.play_event_fx("rainbow_wipe", center, Color.WHITE, 0)
    elif sa == Piece.Special.RAINBOW or sb == Piece.Special.RAINBOW:
        fx.play_event_fx("rainbow", center, Color.WHITE, 0)
    elif is_stripe_a and is_stripe_b:
        fx.play_event_fx("cross", center, Color.WHITE, 0)
    elif sa == Piece.Special.BOMB and sb == Piece.Special.BOMB:
        fx.play_event_fx("mega_bomb", center, Color(1.0, 0.72, 0.35), 0)
    elif (is_stripe_a and sb == Piece.Special.BOMB) or (sa == Piece.Special.BOMB and is_stripe_b):
        fx.play_event_fx("storm", center, Color(1.0, 0.82, 0.45), 0)
    else:
        fx.play_event_fx("combo_big", center, Color(1.0, 0.9, 0.5), 0)

## W5 polish: spawn pooled match FX (particle bursts per scored piece, plus
## a floating label for big matches / combos). Uses the FxPool ring buffers,
## so no nodes are allocated here. Positions are grid-local (FxPool is a
## child of Grid at the origin).
func _spawn_match_fx(scored_pieces: Array, multiplier: int, combo: int) -> void:
    var fx = _fx_pool()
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
    # Chain / cascade escalation sound: one rising blip per extra wave.
    if combo >= 1 and fx.has_method("play_sfx"):
        fx.play_sfx("chain", 1.0 + 0.08 * mini(combo, 6), -2.0)
    # VFX pass: one-shot screen flash for big cascades / combo pops only
    # (never on plain 3-matches or every swap). No-op in headless.
    if combo >= 2 or count >= 5:
        var vfx = get_node_or_null("/root/VisualFx")
        if vfx != null and vfx.has_method("flash"):
            var warm := Color(1.0, 0.62, 0.25)
            vfx.flash(warm, 0.20 + 0.02 * mini(combo, 4), 5.0)
    # FX1 (2026-12-25): big-clear colour pulse + board zoom punch for 5+
    # piece waves. Throttled to one per 400 ms inside fx_pool.
    if count >= 5 and fx.has_method("spawn_big_pulse"):
        fx.spawn_big_pulse(count, combo)
    # Floating label only for big matches (4+) or cascades (combo >= 2):
    # keeps the board readable and never lingers (0.35s rise+fade).
    if count >= 4:
        fx.spawn_label("+" + str(pts), centroid + Vector2(0.0, -18.0), combo)
    elif combo >= 2:
        fx.spawn_label("COMBO x" + str(combo + 1), centroid + Vector2(0.0, -18.0), combo)

## Decaying board shake (2D grid offset; the project has no Camera2D).
## Headless is a no-op so layout tests keep exact positions.
func shake(strength: float = 0.5, duration: float = 0.18) -> void:
    var fx = _fx_pool()
    if fx != null and fx.has_method("shake"):
        fx.shake(strength, duration)

func reset_fx_state() -> void:
    if _shake_tween != null and _shake_tween.is_valid():
        _shake_tween.kill()
    _shake_tween = null
    position = _shake_base
    var fx = _fx_pool()
    if fx != null and fx.has_method("cancel_zoom"):
        fx.cancel_zoom()
