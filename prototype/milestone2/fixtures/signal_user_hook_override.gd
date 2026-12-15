extends "res://prototype/milestone2/fixtures/signal_generated_ready.gd"


func _flowblocks_on_ready() -> void:
	hits.append("user_ready")


func _flowblocks_on_ping(value: int) -> void:
	super._flowblocks_on_ping(value)
	hits.append("user_ping:%d" % value)


func _on_ping(_value: int) -> void:
	hits.append("user_on_ping")
