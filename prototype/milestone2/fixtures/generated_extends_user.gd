extends "res://prototype/milestone2/fixtures/user_with_base.gd"

var visual_var: int = 11


func _ready() -> void:
	super._ready()
	_flowblocks_on_ready()


func _flowblocks_on_ready() -> void:
	super._flowblocks_on_ready()
	visual_var += 1
	log.append("visual_ready")


func visual_method() -> String:
	return "visual_method"
