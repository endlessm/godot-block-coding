extends "res://prototype/milestone2/fixtures/generated_simple.gd"

var user_ready_runs: int = 0


func _flowblocks_on_ready() -> void:
	super._flowblocks_on_ready()
	user_ready_runs += 1
	log.append("user_ready")


func user_method() -> String:
	return "user_method"
