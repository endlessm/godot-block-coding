extends CharacterBody2D

var log: Array[String] = []
var base_var: int = 7
@export var base_export: int = 3
var base_ready_runs: int = 0
var base_init_runs: int = 0
var base_hook_runs: int = 0

signal ping(value: int)


func _init() -> void:
	base_init_runs += 1
	log.append("base_init")


func _enter_tree() -> void:
	log.append("base_enter_tree")


func _ready() -> void:
	base_ready_runs += 1
	log.append("base_ready")


func base_method() -> String:
	return "base_method"


func _flowblocks_on_ready() -> void:
	base_hook_runs += 1
	log.append("base_hook")
