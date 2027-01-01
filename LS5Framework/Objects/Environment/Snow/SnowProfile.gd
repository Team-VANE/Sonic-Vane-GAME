extends Resource

## Fraction of flakes visible at full quality.
@export_range(0.0, 1.0) var intensity: float = 0.6
## Horizontal drift along world X and Z in metres per second.
@export var wind: Vector2 = Vector2(0.8, 0.35)
## Downward speed in metres per second.
@export_range(0.1, 12.0) var fall_speed: float = 2.2
## Peak gust velocity relative to steady wind.
@export_range(0.0, 1.0) var gust_strength: float = 0.2
## Linear wind ambience gain in open air.
@export_range(0.0, 1.0) var wind_gain: float = 0.05
