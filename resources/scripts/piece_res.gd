extends Resource
class_name PieceRes

enum PieceType {
    NONE,
    BAT,
    CANDLE,
    GHOST,
    HAT,
    PUMPKIN,
    SPIDE_WEB,
    SKULL,
    TOAD,
    CANDY,
    LIGHTNING,
    # --- Extended themes (types 11-22, append-only; see docs/design/pieces_art.md) ---
    CAT,          # 11 cute animals
    ROSE,         # 12 flowers
    BALLOON,      # 13 balloons
    CLOCK,        # 14 clocks
    MARBLE,       # 15 marbles
    CHOCOLATE,    # 16 chocolate
    DESSERT,      # 17 desserts (pudding / ice cream)
    DONUT,        # 18 donuts
    PLANET,       # 19 nine planets (ringed planet)
    BLACK_HOLE,   # 20 black hole
    SUN,          # 21 sun
    SPINNING_TOP, # 22 spinning top
    # --- Nine-planet roster (types 23-30, append-only): one base planet +
    #     eight ring/stripe/hue variants on the same planet sprite base, so
    #     several planets can sit on one board and stay distinguishable. ---
    MERCURY,      # 23
    VENUS,        # 24
    EARTH,        # 25
    MARS,         # 26
    JUPITER,      # 27
    SATURN,       # 28
    URANUS,       # 29
    NEPTUNE,      # 30
}

@export var sprite: Texture2D
@export var points: int
@export var type: PieceType
@export var matches: Array[PieceType]
