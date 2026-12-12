extends SceneTree

const Humanoid = preload("res://scripts/humanoid.gd")
const Ped = preload("res://scripts/ped.gd")
const FX = preload("res://scripts/fx.gd")

class TestWorld extends Node3D:
	var world2: Node = null
	var islets: Node = null
	var city: Node = null

class TestVehicle extends VehicleBody3D:
	var body_size := Vector3(2.0, 1.5, 4.0)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	Humanoid.SKIN_ALL = false
	FX.blood_on = false
	var world := TestWorld.new()
	world.name = "RagdollRegressionWorld"
	root.add_child(world)
	current_scene = world

	# Repetição do ragdoll puro: criação, proteção contra duplicação e limpeza.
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
			_fail("esperados 22 nós temporários, encontrados %d" % temporary.size())
			return
		for node in temporary:
			if is_instance_valid(node):
				node.queue_free()
		body.queue_free()
		await process_frame
		await physics_frame
		if get_nodes_in_group("tmp").size() != 0:
			_fail("vazamento de nós temporários no ciclo %d" % cycle)
			return

	# Caminho real Ped.hit() com um VehicleBody3D como origem do atropelamento.
	var vehicle := TestVehicle.new()
	world.add_child(vehicle)
	vehicle.global_position = Vector3.ZERO
	var ped = Ped.new()
	world.add_child(ped)
	var ped_body = Humanoid.new()
	ped.add_child(ped_body)
	ped.body = ped_body
	ped_body.build(Color(0.2, 0.4, 0.8), Color(0.1, 0.1, 0.15), Color(0.7, 0.5, 0.35), Color(0.08, 0.05, 0.03))
	ped.hit(vehicle, Vector3(0.0, 4.0, 3.0), false)
	if not ped.down or not ped_body.ragdolled or ped_body.parts.size() != 11:
		_fail("Ped.hit() não concluiu a transição para ragdoll")
		return
	for rb in ped_body.parts:
		if not is_instance_valid(rb) or not rb.get_collision_exceptions().has(vehicle):
			_fail("exceção temporária de colisão com o veículo não foi aplicada")
			return
	# Uma segunda colisão no mesmo NPC não pode criar outro conjunto de corpos.
	ped.hit(vehicle, Vector3(0.0, 8.0, 0.0), false)
	if get_nodes_in_group("tmp").size() != 22:
		_fail("colisão repetida duplicou os nós do ragdoll")
		return
	await create_timer(0.25).timeout
	for rb in ped_body.parts:
		if is_instance_valid(rb) and rb.get_collision_exceptions().has(vehicle):
			_fail("exceção de colisão não foi removida após o intervalo")
			return
	for node in get_nodes_in_group("tmp"):
		if is_instance_valid(node):
			node.queue_free()
	ped.queue_free()
	vehicle.queue_free()
	await process_frame
	await physics_frame
	if get_nodes_in_group("tmp").size() != 0:
		_fail("vazamento após o teste integrado de atropelamento")
		return

	world.queue_free()
	await process_frame
	print("RAGDOLL_REGRESSION_OK cycles=3 bodies=11 joints=10 duplicate_guard=ok cleanup=ok")
	print("PED_IMPACT_REGRESSION_OK hit=ok vehicle_exception=temporary duplicate_hit=guarded cleanup=ok")
	quit(0)

func _fail(message: String) -> void:
	push_error("RAGDOLL_REGRESSION_FAIL: " + message)
	quit(1)
