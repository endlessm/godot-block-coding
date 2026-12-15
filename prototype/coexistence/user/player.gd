# Player - Handwritten GDScript
# Extends the FlowBlocks-generated script

extends "res://prototype/coexistence/generated/player_blocks.gd"

# === Custom Variables ===
var special_ability_cooldown: float = 0.0
var max_health: int = 100
var is_invincible: bool = false

# === Custom Lifecycle (Option 1: Override internal functions) ===

func _flowblocks_on_ready():
	# This runs INSTEAD OF the generated _flowblocks_on_ready
	# Call super to run visual logic too
	super._flowblocks_on_ready()
	print("Custom: Player fully initialized with special abilities!")
	max_health = health

func _flowblocks_on_physics_process(delta: float):
	# Add custom physics logic BEFORE visual logic
	if special_ability_cooldown > 0:
		special_ability_cooldown -= delta
	
	# Run visual logic (movement, etc.)
	super._flowblocks_on_physics_process(delta)
	
	# Add custom logic AFTER visual logic
	if Input.is_action_just_pressed("ui_accept"):
		special_ability()

# === Custom Functions ===

func take_damage(amount: int) -> void:
	# Custom damage logic with invincibility
	if is_invincible:
		print("Custom: Invincible! No damage taken.")
		return
	
	# Call generated take_damage
	super.take_damage(amount)
	
	# Custom: brief invincibility after hit
	is_invincible = true
	await get_tree().create_timer(1.0).timeout
	is_invincible = false

func special_ability() -> void:
	if special_ability_cooldown > 0:
		return
	
	special_ability_cooldown = 5.0
	print("Custom: Special ability activated! 💥")
	
	# Can call generated functions
	heal(20)

func _on_body_entered(body: Node2D) -> void:
	# This would override the signal handler entirely
	# Better to override _flowblocks_on_body_entered instead
	pass

# === Example of calling generated API ===

func debug_print_status() -> void:
	print("=== Player Status ===")
	print("Health: ", get_health(), "/", max_health)
	print("Speed: ", speed)
	print("Cooldown: ", special_ability_cooldown)