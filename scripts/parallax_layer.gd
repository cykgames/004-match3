class_name ThemeParallaxLayer
extends Node2D

## One background parallax layer. Carries the structural fingerprint data
## (parallax factor + kind); ThemeApplier builds the visual child and
## drives the idle drift from a single _process loop (no per-layer
## scripts, no per-frame allocation).

@export var parallax_factor: float = 0.0
@export var layer_kind: String = ""
var base_position: Vector2 = Vector2.ZERO
