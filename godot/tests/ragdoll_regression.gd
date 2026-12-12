extends SceneTree

const Humanoid = preload("res://scripts/humanoid.gd")

class TestWorld extends Node3D:
	var world2: Node = null
	var islets: Node = null
	var city: Node = null

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	Humanoid.SKIN_ALL = false
	var world := TestWorld.new()
	world.name = "RagdollRegressionWorld"
	root.add_child(world)
	current_scene = world

	for cycle in range(3):
		var body = Humanoid.new()
		world.add_child(body)
		body.build(Color(0.2, 0.4, 0.8), Color(0.1, 0.1, 0.15), Color(0.7, 0.5, 0.35), Color(0.08, 0.05, 0.03))
		var result: Array = body.ragdoll(Vector3(0.0, 2.0, 1.0), null, false)
		if result.is_empty():
			_fail("ragdoll não foi criado no ciclo %d" % cycle)
			return
		var rigid_count := 0
		var joint_count := 0
		for child in world.get_children():
			if child is RigidBody3D:
				rigid_count += 1
			elif child is PinJoint3D:
				joint_count += 1
		if rigid_count != 11:
			_fail("esperados 11 corpos rígidos, encontrados %d" % rigid_count)
			return
		if joint_count != 10:
			_fail("esperadas 10 juntas, encontradas %d" % joint_count)
			return
		var duplicate: Array = body.ragdoll(Vector3.ZERO, null, false)
		if not duplicate.is_empty():
			_fail("chamada duplicada criou um segundo ragdoll")
			return
		var temporary := get_nodes_in_group("tmp")
		if temporary.size() != 22:
			_fail("esperados 22 nós temporários (11 corpos, 10 juntas e músculos), encontrados %d" % temporary.size())
			return
		for node in temporary:
			if is_instance_valid(node):
				node.queue_free()
		body.queue_free()
		await process_frame
		await physics_frame
		var remaining := get_nodes_in_group("tmp").size()
		if remaining != 0:
			_fail("vazamento: %d nós temporários após limpeza no ciclo %d" % [remaining, cycle])
			return

	world.queue_free()
	await process_frame
	print("RAGDOLL_REGRESSION_OK cycles=3 bodies=11 joints=10 duplicate_guard=ok cleanup=ok")
	quit(0)

func _fail(message: String) -> void:
	push_error("RAGDOLL_REGRESSION_FAIL: " + message)
	quit(1)
