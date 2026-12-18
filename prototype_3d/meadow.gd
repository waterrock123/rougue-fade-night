@tool
extends Node3D

const Art = preload("res://prototype_3d/forms.gd")
const SPAWNS := [Vector2(1,0), Vector2(3,-2), Vector2(4,1)]
var obstacles: Dictionary = {}
var targets: Array[Node3D] = []
var hero: Node3D
var camera: Camera3D
var point := Vector2(-2,0)
var aim := Vector2.RIGHT
var swing := 0.0
var phase := 0.0
var stride := 0.0


func _ready() -> void:
	camera = Camera3D.new()
	add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 10
	camera.rotation_degrees.x = -49
	camera.current = true
	var sun := DirectionalLight3D.new()
	add_child(sun)
	sun.rotation_degrees = Vector3(-52,-38,0)
	sun.shadow_enabled = true
	sun.light_energy = 1.1
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("c6dfed")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("ffefdf")
	env.ambient_light_energy = .7
	camera.environment = env
	meadow()
	hero = Art.actor(self,true)
	for spot in SPAWNS:
		var enemy := Art.actor(self,false)
		targets.append(enemy)
		enemy.position = ground(spot)
		enemy.rotation.y = 1.1
	update_pose(0, false)


static func ground(p: Vector2) -> Vector3:
	return Vector3(p.x,0,p.y)


func meadow() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 654321
	Art.part(self,Vector3(0,-.51,0),Vector3(42,1,36),"a6ca59")
	for x in range(-14,15):
		for z in range(-11,12):
			var cell := Vector2i(x,z)
			var p := ground(cell)
			var height := 0.0
			if abs(x) >= 10 or abs(z) >= 7 or (x in range(-5,-1) and z in range(-5,-3)):
				height = .86
				Art.part(self,p+Vector3.UP*.36,Vector3.ONE,"b67645")
				Art.part(self,p+Vector3.UP*.8,Vector3(1,.2,1),"84bb45")
				obstacles[cell] = true
			elif abs(z+roundi(sin(x*.52)*1.5)) <= 1:
				Art.part(self,p+Vector3.DOWN*.05,Vector3(1,.1,1),"eac27c")
				continue
			if cell in [Vector2i(-6,-2),Vector2i(5,-4),Vector2i(-4,4),Vector2i(7,3),Vector2i(0,-5)]:
				tree(p+Vector3.UP*height)
				obstacles[cell] = true
			elif cell in [Vector2i(-3,2),Vector2i(2,3),Vector2i(4,-3),Vector2i(-7,1)]:
				Art.part(self,p,Vector3(1.22,1.3,1.1),"878899",2)
				Art.part(self,p+Vector3(.39,0,.33),Vector3(.55,.55,.5),"b4adab",2)
				obstacles[cell] = true
			elif rng.randf() < .18:
				tuft(p+Vector3.UP*height,rng)


func tuft(p: Vector3, rng: RandomNumberGenerator) -> void:
	for i in 3:
		var q := p+Vector3(rng.randf_range(-.3,.3),.065,rng.randf_range(-.3,.3))
		Art.part(self,q,Vector3(.09,.25,.12),"669f40",2).rotation.z = i-.9
		if i == 0:
			Art.part(self,q+Vector3.UP*.1,Vector3(.16,.12,.16),"fff3b0",2)


func tree(p: Vector3) -> void:
	Art.part(self,p+Vector3.UP*.7,Vector3(.48,1.5,.47),"714027")
	for i in 4:
		var q := Vector3(cos(i*2.1)*.6,1.85,sin(i*2.1)*.6) if i<3 else Vector3.UP*2.5
		Art.part(self,p+q,Vector3(1.98,1.85,1.88),["558837","70aa39","89bb35","a8cd47"][i],2)


# Resolve each axis in 2D against the same cells that built the raised terrain.
func walk(delta_move: Vector2) -> void:
	for axis in [Vector2.RIGHT,Vector2.DOWN]:
		var next: Vector2 = point+delta_move*axis
		var blocked := false
		for corner in [Vector2(-1,-1),Vector2(-1,1),Vector2(1,-1),Vector2(1,1)]:
			if obstacles.has(Vector2i((next+corner*.28).round())):
				blocked = true
		if not blocked:
			point = next


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var movement := Input.get_vector("leftmove","rightmove","upmove","downmove")
	var before := point
	walk(movement*delta*4.2)
	var mouse := get_viewport().get_mouse_position()
	var ray := camera.project_ray_origin(mouse)
	var hit: Vector3 = Plane(Vector3.UP,0).intersects_ray(ray,camera.project_ray_normal(mouse))
	var offset := Vector2(hit.x,hit.z)-point
	if swing <= 0:
		if offset.length() > .05:
			aim = offset.normalized()
		if Input.is_action_pressed("left_mouse"):
			swing = .56
	var old := swing
	swing = maxf(0,swing-delta)
	if old > .29 and swing <= .29:
		strike()
	update_pose(delta, before != point)


func strike() -> void:
	for i in targets.size():
		var offset: Vector2 = SPAWNS[i]-point
		if offset.length() > 1.95 or aim.dot(offset.normalized()) < .45:
			continue
		var enemy := targets[i]
		var tween := create_tween()
		tween.tween_property(enemy,"position",ground(SPAWNS[i]+aim*.22),.08)
		tween.tween_property(enemy,"position",ground(SPAWNS[i]),.2)


func update_pose(delta: float, moving: bool) -> void:
	hero.position = ground(point)
	camera.position = hero.position+camera.basis.z*18
	hero.rotation.y = atan2(-aim.x,-aim.y)
	phase += delta
	stride = move_toward(stride,1.0 if moving else 0.0,delta*8)
	var step := sin(phase*14)*stride
	for i in [1,2]:
		var boot := hero.get_child(i) as Node3D
		var travel := step if i==1 else -step
		boot.position.z = travel*.17
		boot.position.y = .16+maxf(0,travel)*.12
	var torso := hero.get_child(0) as Node3D
	var blade := torso.get_node("Sword") as Node3D
	var t := .56-swing
	var load_up := smoothstep(0,.18,t)
	var cut := smoothstep(.18,.35,t)
	var settle := smoothstep(.35,.56,t)
	var turn := load_up-2*cut+settle
	torso.position.y = .52+.025*sin(phase*3)+absf(step)*.07-.075*(load_up-cut)
	torso.rotation.y = turn*.62
	blade.rotation.y = .42+turn*.95
	blade.rotation.x = .14+.5*(load_up-cut)
	for i in targets.size():
		targets[i].look_at(ground(point+Vector2(.001,0)),Vector3.UP)
