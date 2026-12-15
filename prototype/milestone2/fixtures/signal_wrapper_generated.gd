extends "res://prototype/milestone2/fixtures/custom_base.gd"

var hits: Array[String] = []


func _ready() -> void:
	ping.connect(_on_ping)


func _on_ping(value: int) -> void:
	hits.append("generated_wrapper:%d" % value)


func _flowblocks_on_ping(value: int) -> void:
	hits.append("generated_hook:%d" % value)
