extends SceneTree

# Signal re-entry experiment.
# Run: godot --path . --headless -s prototype/milestone2/test_signal_reentry.gd

var failures := 0


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("PASS  ", label)
	else:
		failures += 1
		print("FAIL  ", label, (" :: " + detail) if detail != "" else "")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var script = load("res://prototype/milestone2/fixtures/signal_generated_ready.gd")
	var node = script.new()
	root.add_child(node)
	await process_frame
	_check("node connects on first _ready",
		node.get("hits") == ["visual_ready"]
		and node.ping.is_connected(node._flowblocks_on_ping),
		str(node.get("hits")))
	node.ping.emit(1)
	root.remove_child(node)
	root.add_child(node)
	await process_frame
	_check("remove/re-add keeps one connection and does not duplicate",
		node.ping.get_connections().size() == 1
		and node.get("hits") == ["visual_ready", "visual_ping:1"],
		"%s connections=%d" % [str(node.get("hits")), node.ping.get_connections().size()])
	node.ping.emit(2)
	_check("signal still delivers once after re-add",
		node.get("hits") == ["visual_ready", "visual_ping:1", "visual_ping:2"],
		str(node.get("hits")))
	node.request_ready()
	await process_frame
	node.ping.emit(3)
	_check("request_ready plus guard keeps one delivery",
		node.ping.get_connections().size() == 1
		and node.get("hits") == [
			"visual_ready", "visual_ping:1", "visual_ping:2", "visual_ping:3"
		],
		"%s connections=%d" % [str(node.get("hits")), node.ping.get_connections().size()])
	node.free()
	print("=== Done. failures=", failures, " ===")
	quit(1 if failures > 0 else 0)
