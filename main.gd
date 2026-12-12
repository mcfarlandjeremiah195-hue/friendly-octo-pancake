extends Node3D
# GORILLA TAG (Godot 4.3+) - everything is built in code, no other assets needed.
# VR: Quest (APK) or PC VR via OpenXR.  No headset: runs in desktop test mode (WASD + mouse).

# ---------- TUNING (change these to taste) ----------
const JUMP_MULT := 1.15      # launch strength when you let go
const MAX_SPEED := 7.0       # max launch speed (m/s)
const GRAVITY := 9.8
const HAND_R := 0.09         # hand collider size
const BODY_R := 0.18         # head/torso collider size
const BOT_COUNT := 5         # AI monkeys
const ARENA := 28.0          # half size of the map
const MONKE_MODEL := "res://monke.glb"  # optional: put your model here, bots will use it
const MODEL_SCALE := 1.0
const MODEL_YAW := 180.0     # flip to 0 if your model walks backwards

class Bot:
	var node: Node3D
	var mats: Array = []
	var marker: MeshInstance3D
	var marker_mat: StandardMaterial3D
	var color: Color
	var freeze := 0.0
	var wander := Vector3.ZERO
	var wander_t := 0.0

var origin: XROrigin3D
var camera: Camera3D
var hands: Array[Node3D] = []
var vr := false
var world: Node3D
var space_query := PhysicsShapeQueryParameters3D.new()
var hand_shape := SphereShape3D.new()
var body_shape := SphereShape3D.new()
var body_offsets: Array = [0.0, -0.25]
var vel := Vector3.ZERO
var hand_prev: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var was_touching := false
var vel_hist: Array[Vector3] = []
var on_floor := false
var obstacles: Array = []   # [Vector2 center, radius, top_y]
var bots: Array[Bot] = []
var it_id := 0              # -1 = you, 0.. = bot index
var tag_cd := 3.0
var hud: Label3D
var msg := ""
var msg_t := 0.0
var survive := 0.0
var tags_made := 0
var hand_mat := StandardMaterial3D.new()
var yaw := 0.0
var pitch := 0.0
var rng := RandomNumberGenerator.new()
var floor_checked := false
var floor_wait := 0.0
var ref_offset := 0.0


func _ready() -> void:
	rng.seed = 7
	hand_shape.radius = HAND_R
	body_shape.radius = BODY_R
	space_query.collision_mask = 1
	build_environment()
	build_map()
	setup_player()
	spawn_bots()
	reset_player()
	refresh_colors()


# ======================= WORLD =======================
func build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.53, 0.78, 0.95)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.8, 0.85)
	env.ambient_light_energy = 0.9
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.shadow_enabled = false
	add_child(sun)


func mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 1.0
	return m


func add_static(mesh: PrimitiveMesh, shape: Shape3D, pos: Vector3, color: Color, rot: Vector3 = Vector3.ZERO) -> void:
	mesh.material = mat(color)
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation_degrees = rot
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(mi)
	body.add_child(cs)
	world.add_child(body)


func add_box(pos: Vector3, size: Vector3, color: Color, rot: Vector3 = Vector3.ZERO) -> void:
	var m := BoxMesh.new()
	m.size = size
	var s := BoxShape3D.new()
	s.size = size
	add_static(m, s, pos, color, rot)


func add_cyl(pos: Vector3, radius: float, height: float, color: Color) -> void:
	var m := CylinderMesh.new()
	m.top_radius = radius
	m.bottom_radius = radius
	m.height = height
	var s := CylinderShape3D.new()
	s.radius = radius
	s.height = height
	add_static(m, s, pos, color)


func add_ball(pos: Vector3, radius: float, color: Color) -> void:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	var s := SphereShape3D.new()
	s.radius = radius
	add_static(m, s, pos, color)


func add_tree(pos: Vector3, h: float) -> void:
	add_cyl(pos + Vector3(0, h * 0.5, 0), 0.4, h, Color(0.4, 0.26, 0.13))
	add_ball(pos + Vector3(0, h + 0.4, 0), 2.3, Color(0.15, 0.5, 0.18))
	for k in 2:
		var a := rng.randf() * TAU
		var bh := h * (0.4 + 0.25 * k)
		add_box(pos + Vector3(cos(a) * 1.5, bh, sin(a) * 1.5), Vector3(2.8, 0.2, 0.5),
			Color(0.45, 0.3, 0.15), Vector3(0, -rad_to_deg(a), 0))
	obstacles.append([Vector2(pos.x, pos.z), 0.4, h])


func build_map() -> void:
	world = Node3D.new()
	add_child(world)
	# ground + outer walls (so nobody falls out)
	add_box(Vector3(0, -1, 0), Vector3(64, 2, 64), Color(0.27, 0.58, 0.27))
	var wc := Color(0.4, 0.36, 0.34)
	add_box(Vector3(0, 7, -31), Vector3(64, 14, 2), wc)
	add_box(Vector3(0, 7, 31), Vector3(64, 14, 2), wc)
	add_box(Vector3(-31, 7, 0), Vector3(2, 14, 64), wc)
	add_box(Vector3(31, 7, 0), Vector3(2, 14, 64), wc)
	# forest
	var placed := 0
	while placed < 22:
		var a := rng.randf() * TAU
		var r := rng.randf_range(7.0, 26.0)
		var p := Vector3(cos(a) * r, 0, sin(a) * r)
		if p.distance_to(Vector3(0, 0, 9)) < 5.0:
			continue
		add_tree(p, rng.randf_range(5.0, 8.0))
		placed += 1
	# rocks
	for i in 10:
		var a := rng.randf() * TAU
		var r := rng.randf_range(5.0, 25.0)
		var sz := Vector3(rng.randf_range(1.0, 2.5), rng.randf_range(0.8, 2.6), rng.randf_range(1.0, 2.5))
		var p := Vector3(cos(a) * r, sz.y * 0.5, sin(a) * r)
		if p.distance_to(Vector3(0, 0, 9)) < 4.0:
			continue
		add_box(p, sz, Color(0.5, 0.5, 0.52), Vector3(0, rng.randf() * 90.0, 0))
		obstacles.append([Vector2(p.x, p.z), maxf(sz.x, sz.z) * 0.75, sz.y])
	# center spiral parkour tower
	add_cyl(Vector3(0, 5, -6), 0.8, 10.0, Color(0.55, 0.4, 0.25))
	obstacles.append([Vector2(0, -6), 0.8, 10.0])
	for k in 8:
		var ang := deg_to_rad(k * 50.0)
		add_box(Vector3(cos(ang) * 5.0, 1.2 + k * 1.0, -6 + sin(ang) * 5.0), Vector3(2.5, 0.3, 2.5), Color(0.95, 0.55, 0.15))
	# start sign
	var sign_label := Label3D.new()
	sign_label.text = "GORILLA TAG\nPush your hands against the ground, trees\nand walls to move. Let go to launch!\nTouch a monkey with your hand to tag it.\nY / B button = respawn"
	sign_label.font_size = 32
	sign_label.pixel_size = 0.005
	sign_label.outline_size = 12
	sign_label.position = Vector3(0, 2.6, 3)
	add_child(sign_label)


# ======================= PLAYER =======================
func setup_player() -> void:
	origin = XROrigin3D.new()
	add_child(origin)
	var xr := XRServer.find_interface("OpenXR")
	if xr != null and not xr.is_initialized():
		xr.initialize()
	if xr != null and xr.is_initialized():
		vr = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		get_viewport().use_xr = true
	if vr:
		var cam := XRCamera3D.new()
		origin.add_child(cam)
		camera = cam
		for t in [&"left_hand", &"right_hand"]:
			var c := XRController3D.new()
			c.tracker = t
			c.button_pressed.connect(_on_button)
			origin.add_child(c)
			hands.append(c)
		body_offsets = [0.0, -0.25]
	else:
		var cam := Camera3D.new()
		cam.position = Vector3(0, 1.6, 0)
		cam.current = true
		origin.add_child(cam)
		camera = cam
		for x in [-0.35, 0.35]:
			var n := Node3D.new()
			n.position = Vector3(x, -0.3, -0.6)
			cam.add_child(n)
			hands.append(n)
		body_offsets = [-0.4, -1.4]
	hand_mat.albedo_color = Color(0.9, 0.7, 0.45)
	for h in hands:
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.05
		sm.height = 0.1
		sm.material = hand_mat
		mi.mesh = sm
		h.add_child(mi)
	hud = Label3D.new()
	hud.pixel_size = 0.0009
	hud.font_size = 32
	hud.outline_size = 10
	hud.no_depth_test = true
	hud.render_priority = 10
	hud.position = Vector3(0, -0.22, -0.9)
	camera.add_child(hud)


func _on_button(btn: String) -> void:
	if btn == "by_button":
		reset_player()


func reset_player() -> void:
	origin.global_position = Vector3(0, 0.05 if not vr else ref_offset, 9)
	vel = Vector3.ZERO
	vel_hist.clear()
	was_touching = false


func touching(pos: Vector3) -> bool:
	space_query.shape = hand_shape
	space_query.transform = Transform3D(Basis(), pos)
	return not get_world_3d().direct_space_state.intersect_shape(space_query, 1).is_empty()


func resolve_body() -> void:
	var space := get_world_3d().direct_space_state
	on_floor = false
	space_query.shape = body_shape
	for _i in 4:
		var pushed := false
		for off in body_offsets:
			space_query.transform = Transform3D(Basis(), camera.global_position + Vector3(0.0, off, 0.0))
			var c: Array = space.collide_shape(space_query, 8)
			var best := Vector3.ZERO
			var j := 0
			while j + 1 < c.size():
				var p: Vector3 = c[j + 1] - c[j]
				if p.length() > best.length():
					best = p
				j += 2
			if best.length() > 0.0005:
				if best.length() > 0.4:
					best = best.normalized() * 0.4
				var n := best.normalized()
				origin.global_position += best + n * 0.002
				if vel.dot(n) < 0.0:
					vel -= n * vel.dot(n)
				if n.y > 0.6:
					on_floor = true
				pushed = true
		if not pushed:
			break


# Gorilla Tag movement: a hand touching a surface "holds" it, so moving the hand
# one way moves your whole body the other way. Letting go launches you.
func update_vr(delta: float) -> void:
	# Wait ~1.5s for tracking, then make sure the floor is at the real floor.
	# (If the headset uses an eye-level origin, lift the player so hands are not "inside" the ground.)
	if not floor_checked:
		floor_wait += delta
		if floor_wait < 1.5:
			return
		floor_checked = true
		var hy := camera.position.y
		if hy < 0.8:
			ref_offset = 1.6 - hy
			origin.global_position.y += ref_offset
		for i in 2:
			hand_prev[i] = hands[i].position
		return
	var disp := Vector3.ZERO
	var touched := 0
	for i in 2:
		var h := hands[i]
		var xc := h as XRController3D
		if xc == null or not xc.get_has_tracking_data():
			continue
		var lp := h.position
		if touching(h.global_position):
			touched += 1
			var d := -(origin.global_transform.basis * (lp - hand_prev[i]))
			if d.length() < 0.5:
				disp += d
		hand_prev[i] = lp
	if touched > 0:
		disp /= float(touched)
		origin.global_position += disp
		vel = Vector3.ZERO
		vel_hist.append(disp / delta)
		if vel_hist.size() > 5:
			vel_hist.pop_front()
		was_touching = true
	else:
		if was_touching:
			var v := Vector3.ZERO
			for s in vel_hist:
				v += s
			if vel_hist.size() > 0:
				v /= float(vel_hist.size())
			v *= JUMP_MULT
			if v.length() > MAX_SPEED:
				v = v.normalized() * MAX_SPEED
			vel = v
			vel_hist.clear()
			was_touching = false
		vel.y -= GRAVITY * delta
		origin.global_position += vel * delta
	resolve_body()


# Desktop test mode (no headset): WASD, Shift, Space, mouse.
func update_desktop(delta: float) -> void:
	var mv := Vector2.ZERO
	if Input.is_key_pressed(KEY_W): mv.y -= 1.0
	if Input.is_key_pressed(KEY_S): mv.y += 1.0
	if Input.is_key_pressed(KEY_A): mv.x -= 1.0
	if Input.is_key_pressed(KEY_D): mv.x += 1.0
	var spd := 8.0 if Input.is_key_pressed(KEY_SHIFT) else 5.0
	var dir := origin.global_transform.basis * Vector3(mv.x, 0.0, mv.y)
	if mv != Vector2.ZERO:
		dir = dir.normalized()
	origin.global_position += dir * spd * delta
	if on_floor and Input.is_key_pressed(KEY_SPACE):
		vel.y = 5.5
	vel.y -= GRAVITY * delta
	origin.global_position += Vector3(0.0, vel.y * delta, 0.0)
	resolve_body()


func _unhandled_input(e: InputEvent) -> void:
	if vr or OS.has_feature("android"):
		return
	if e is InputEventMouseButton and e.is_pressed():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif e is InputEventKey and e.is_pressed():
		var k := (e as InputEventKey).keycode
		if k == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif k == KEY_R:
			reset_player()
	elif e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var rel := (e as InputEventMouseMotion).relative
		yaw -= rel.x * 0.003
		pitch = clampf(pitch - rel.y * 0.003, -1.4, 1.4)
		origin.rotation.y = yaw
		camera.rotation.x = pitch


# ======================= MONKEYS (AI) =======================
func sph(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	return s


func part(parent: Node3D, mesh: PrimitiveMesh, m: Material, pos: Vector3) -> void:
	mesh.material = m
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	parent.add_child(mi)


func make_monkey(color: Color) -> Bot:
	var b := Bot.new()
	b.color = color
	b.node = Node3D.new()
	var body_mat := mat(color)
	var skin := mat(Color(0.93, 0.78, 0.58))
	var dark := mat(Color(0.05, 0.05, 0.05))
	if ResourceLoader.exists(MONKE_MODEL):
		var scn := load(MONKE_MODEL) as PackedScene
		if scn != null:
			var inst := scn.instantiate() as Node3D
			if inst != null:
				inst.scale = Vector3.ONE * MODEL_SCALE
				inst.position = Vector3(0, -0.9, 0)
				inst.rotation_degrees.y = MODEL_YAW
				b.node.add_child(inst)
	if b.node.get_child_count() == 0:
		b.mats.append(body_mat)
		part(b.node, sph(0.3), body_mat, Vector3.ZERO)                    # torso
		part(b.node, sph(0.2), body_mat, Vector3(0, 0.45, -0.05))         # head
		part(b.node, sph(0.12), skin, Vector3(0, 0.43, -0.17))            # face
		part(b.node, sph(0.035), dark, Vector3(-0.06, 0.5, -0.27))        # eyes
		part(b.node, sph(0.035), dark, Vector3(0.06, 0.5, -0.27))
		for sx in [-1.0, 1.0]:
			var arm := CylinderMesh.new()
			arm.top_radius = 0.06
			arm.bottom_radius = 0.06
			arm.height = 0.8
			part(b.node, arm, body_mat, Vector3(0.42 * sx, -0.3, -0.1))   # long gorilla arms
			part(b.node, sph(0.1), skin, Vector3(0.42 * sx, -0.8, -0.1))  # hands
	b.marker_mat = StandardMaterial3D.new()
	b.marker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	b.marker_mat.albedo_color = color
	b.marker = MeshInstance3D.new()
	var mk := sph(0.1)
	mk.material = b.marker_mat
	b.marker.mesh = mk
	b.marker.position = Vector3(0, 0.95, 0)
	b.node.add_child(b.marker)
	return b


func spawn_bots() -> void:
	var cols := [Color.ROYAL_BLUE, Color.SEA_GREEN, Color.ORANGE, Color.MEDIUM_PURPLE, Color.HOT_PINK, Color.GOLD, Color.TEAL]
	for i in BOT_COUNT:
		var b := make_monkey(cols[i % cols.size()])
		add_child(b.node)
		var a := rng.randf() * TAU
		b.node.global_position = Vector3(cos(a) * 12.0, 0.9, sin(a) * 12.0 - 2.0)
		bots.append(b)
	bots[0].freeze = 3.0


func pos_of(id: int) -> Vector3:
	if id == -1:
		return camera.global_position
	return bots[id].node.global_position


func update_bots(delta: float) -> void:
	for i in bots.size():
		var b := bots[i]
		if b.freeze > 0.0:
			b.freeze -= delta
			continue
		var p := b.node.global_position
		var dir := Vector3.ZERO
		var speed := 5.0
		var ty := 0.9
		if i == it_id:
			var best := 1e9
			var tp := p
			for j in range(-1, bots.size()):
				if j == i:
					continue
				var q := pos_of(j)
				var d := p.distance_to(q)
				if d < best:
					best = d
					tp = q
			dir = tp - p
			ty = tp.y - 0.4
			speed = 5.4
		else:
			b.wander_t -= delta
			if b.wander_t <= 0.0:
				b.wander_t = rng.randf_range(0.8, 2.0)
				b.wander = Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1))
			var away := p - pos_of(it_id)
			away.y = 0.0
			if away.length() > 18.0:
				dir = b.wander
				speed = 2.5
			else:
				var to_c := -Vector3(p.x, 0.0, p.z) / ARENA
				dir = away.normalized() + to_c * 1.4 + b.wander * 0.5
				speed = 5.3
		dir.y = 0.0
		if dir.length() > 0.01:
			dir = dir.normalized()
			p += dir * speed * delta
		p.x = clampf(p.x, -ARENA + 1.0, ARENA - 1.0)
		p.z = clampf(p.z, -ARENA + 1.0, ARENA - 1.0)
		p.y = move_toward(p.y, clampf(ty, 0.9, 9.0), 4.0 * delta)
		for o in obstacles:
			var c2: Vector2 = o[0]
			var rr: float = float(o[1]) + 0.5
			var off := Vector2(p.x, p.z) - c2
			if p.y - 0.9 < float(o[2]) and off.length() < rr:
				var push := Vector2(rr, 0.0)
				if off.length() > 0.001:
					push = off.normalized() * rr
				p.x = c2.x + push.x
				p.z = c2.y + push.y
		b.node.global_position = p
		if dir.length() > 0.01:
			b.node.look_at(p + dir, Vector3.UP)


# ======================= TAG RULES =======================
func update_tag(delta: float) -> void:
	tag_cd -= delta
	if tag_cd > 0.0:
		return
	if it_id == -1:
		for i in bots.size():
			var bp := bots[i].node.global_position
			if camera.global_position.distance_to(bp) < 0.9 \
					or hands[0].global_position.distance_to(bp) < 0.7 \
					or hands[1].global_position.distance_to(bp) < 0.7:
				do_tag(i)
				return
	else:
		var it_bot := bots[it_id]
		if it_bot.freeze > 0.0:
			return
		var bp := it_bot.node.global_position
		if camera.global_position.distance_to(bp) < 1.0:
			do_tag(-1)
			return
		for j in bots.size():
			if j != it_id and bots[j].node.global_position.distance_to(bp) < 0.9:
				do_tag(j)
				return


func do_tag(new_id: int) -> void:
	var was_me := it_id == -1
	if was_me:
		tags_made += 1
	it_id = new_id
	tag_cd = 2.0
	if new_id >= 0:
		bots[new_id].freeze = 2.0
	if new_id == -1:
		msg = "You got tagged! You are IT!"
	elif was_me:
		msg = "Nice! Monkey %d is IT - run!" % (new_id + 1)
	else:
		msg = "Monkey %d is now IT" % (new_id + 1)
	msg_t = 3.0
	refresh_colors()


func refresh_colors() -> void:
	for i in bots.size():
		var b := bots[i]
		var c: Color = b.color
		if i == it_id:
			c = Color(1.0, 0.1, 0.1)
		for m in b.mats:
			m.albedo_color = c
		b.marker_mat.albedo_color = c
		b.marker.scale = Vector3.ONE * (1.8 if i == it_id else 1.0)
	hand_mat.albedo_color = Color(1.0, 0.1, 0.1) if it_id == -1 else Color(0.9, 0.7, 0.45)


func update_hud() -> void:
	var s := ""
	if it_id == -1:
		s = "YOU ARE IT!  Tag a monkey!"
	else:
		s = "RUN!  Monkey %d is IT" % (it_id + 1)
	s += "\nSurvived: %ds    Tags: %d" % [int(survive), tags_made]
	if msg_t > 0.0:
		s += "\n" + msg
	if not vr and OS.has_feature("android"):
		s = "VR DID NOT START\nThis APK is a flat 2D build.\nBuild it with the GitHub workflow (see README)."
	hud.text = s


# ======================= MAIN LOOP =======================
func _process(delta: float) -> void:
	delta = minf(delta, 0.05)
	if vr:
		update_vr(delta)
	else:
		update_desktop(delta)
	if origin.global_position.y < -15.0:
		reset_player()
	update_bots(delta)
	update_tag(delta)
	msg_t -= delta
	if it_id != -1:
		survive += delta
	update_hud()
