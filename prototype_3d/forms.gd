@tool
extends RefCounted

# Model forward is local -Z. All pivots are relative to the feet.
static func joint(parent: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	parent.add_child(n)
	n.position = pos
	return n


static func part(parent: Node3D, pos: Vector3, dims: Vector3, tint: String, kind := 0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	if kind == 0:
		m.mesh = BoxMesh.new()
	elif kind == 1:
		var ball := SphereMesh.new()
		ball.radial_segments = 20
		ball.rings = 10
		m.mesh = ball
	else:
		var ball := SphereMesh.new()
		ball.radial_segments = 7
		ball.rings = 3
		var surface := SurfaceTool.new()
		surface.create_from(ball, 0)
		surface.deindex()
		surface.generate_normals()
		m.mesh = surface.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(tint)
	mat.roughness = 0.92
	m.material_override = mat
	parent.add_child(m)
	m.position = pos
	m.scale = dims
	return m


static func actor(parent: Node3D, hero: bool) -> Node3D:
	var root := joint(parent, Vector3.ZERO)
	var torso := joint(root, Vector3(0,0.52,0))
	var shape := 1 if hero else 2
	var bone := "ffedc9"
	var dark := "342333"
	part(torso, Vector3.ZERO, Vector3(.58,.62,.44), "693b2e" if hero else "353853", shape)
	part(torso, Vector3(0,-.09,0), Vector3(.61,.13,.47), dark, shape)
	part(torso, Vector3(0,-.09,-.23), Vector3(.14,.11,.05), "ffbe42")
	if hero:
		part(torso, Vector3(0,.63,0), Vector3(1,1.02,.97), "c71b35",1)
		part(torso, Vector3(0,.63,-.27), Vector3(.79,.77,.53), "8f1229",1)
		part(torso, Vector3(0,.63,-.31), Vector3(.71,.7,.51), "211622",1)
		part(torso, Vector3(0,.83,.39), Vector3(.53,.44,.78), "ad122f",1).rotation.x = .45
		part(torso, Vector3(0,.24,0), Vector3(.77,.23,.64), "f13539",1)
		part(torso, Vector3(0,.03,.43), Vector3(.72,.16,.95), "b51633",1).rotation.x = .5
	else:
		part(torso, Vector3(0,.60,0), Vector3(.92,.91,.87), bone,2)
		part(torso, Vector3(0,.36,-.23), Vector3(.47,.27,.32), bone)
		part(torso, Vector3(0,.48,-.4), Vector3(.09,.09,.08), dark)
		for j in [-1,0,1]:
			part(torso, Vector3(.115*j,.31,-.397), Vector3(.025,.085,.025), dark)
	for side in [-1,1]:
		var x := float(side)*.18
		part(torso, Vector3(x,.68,-.534 if hero else -.366), Vector3(.078,.17,.067) if hero else Vector3(.25,.19,.13), "fff0ab" if hero else dark,shape).rotation.z = x*1.9 if not hero else 0.0
		part(root, Vector3(x,.16,0), Vector3(.29,.32,.43), dark,shape)
		part(torso, Vector3(x*1.75,.09,0), Vector3(.24,.31,.29), "532934" if hero else bone,shape)
	weapon(torso, hero)
	return root


static func weapon(torso: Node3D, hero: bool) -> void:
	var hand := joint(torso,Vector3(-.34,.07,-.08))
	hand.name = "Sword"
	part(hand, Vector3(0,0,-.19), Vector3(.22,.22,.26),"402439",1)
	part(hand, Vector3(0,0,-.36), Vector3(.41,.10,.09),"ffb337")
	part(hand, Vector3(0,0,-.77), Vector3(.15,.07,.78),"d1eaff")
	part(hand, Vector3(0,.038,-.77), Vector3(.043,.02,.77),"ffffff")
	part(hand, Vector3(0,0,-1.16), Vector3(.107,.065,.107),"d1eaff").rotation.y = PI/4
	hand.rotation.x = .14
	hand.rotation.y = .42 if hero else .65
