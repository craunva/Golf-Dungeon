extends OmniLight3D
## A slow, soft flicker for fire and wisp lights in backdrop rooms. Energy
## wanders around its start value by meta "flicker" (fraction, default 0.12).
## Costs one sine sum a frame; no shadows, range unchanged.

var _base := 1.0
var _amount := 0.12
var _t := 0.0


func _ready() -> void:
	_base = light_energy
	_amount = float(get_meta("flicker", 0.12))
	_t = randf() * 10.0


func _process(delta: float) -> void:
	_t += delta
	var w := sin(_t * 7.3) * 0.5 + sin(_t * 12.1 + 1.3) * 0.3 + sin(_t * 2.9 + 0.4) * 0.2
	light_energy = _base * (1.0 + w * _amount)
