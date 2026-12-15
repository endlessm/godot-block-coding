extends "res://prototype/milestone2/fixtures/custom_base.gd"

var hits: Array[String] = []


func _ready() -> void:
	if not ping.is_connected(_flowblocks_on_ping):
		ping.connect(_flowblocks_on_ping)
	_flowblocks_on_ready()


func _flowblocks_on_ready() -> void:
	hits.append("visual_ready")


func _flowblocks_on_ping(value: int) -> void:
	hits.append("visual_ping:%d" % value)
