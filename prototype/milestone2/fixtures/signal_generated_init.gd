extends "res://prototype/milestone2/fixtures/custom_base.gd"

var hits: Array[String] = []


func _init() -> void:
	ping.connect(_on_ping)


func _on_ping(value: int) -> void:
	hits.append("generated_on_ping:%d" % value)
