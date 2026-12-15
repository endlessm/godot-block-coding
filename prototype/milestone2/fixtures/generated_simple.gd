extends CharacterBody2D

var health: int = 100
var log: Array[String] = []


func _ready() -> void:
	_flowblocks_on_ready()


func _flowblocks_on_ready() -> void:
	log.append("generated_ready")


func heal(amount: int) -> int:
	health += amount
	return health
