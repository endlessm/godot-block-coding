extends "res://prototype/milestone2/fixtures/signal_wrapper_generated.gd"


func _on_ping(value: int) -> void:
	hits.append("user_wrapper:%d" % value)
