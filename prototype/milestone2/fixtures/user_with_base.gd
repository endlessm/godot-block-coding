extends "res://prototype/milestone2/fixtures/custom_base.gd"

var user_extra_var: int = 5


func _flowblocks_on_ready() -> void:
	super._flowblocks_on_ready()
	log.append("user_hook")


func user_extra() -> String:
	return "user_extra"
