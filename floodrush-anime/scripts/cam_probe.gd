class_name CamProbe extends CanvasLayer
## Finds out what stands in front of the camera by shooting rays through the real scenery (every drawn triangle, not only the collision boxes).
## Used by the tests (part "cam"), and on the screen with `-- --qa --camdebug`: red dots are rays stopped close to the lens.
const NEAR := 3. ## metres: anything closer fills the picture
var G: Node3D
var tris := {} ## mesh -> TriangleMesh
var list: Array = [] ## [node, mesh, transform, box] of the sections near the rider
var last_p := Vector3.INF
var last_o := Vector3.ZERO
var label: Label
var dots: Control
var res := {}
var tick_ := 0
var at_ := "" ## where the last ray ended, in route coordinates

func setup(g: Node3D, show := false) -> void:
	G = g
	layer = 90
	if not show:
		return
	dots = Control.new()
	dots.set_anchors_preset(Control.PRESET_FULL_RECT)
	dots.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dots.draw.connect(_draw_dots)
	add_child(dots)
	label = Label.new()
	label.position = Vector2(30, 260)
	label.add_theme_font_size_override("font_size", 30)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 10)
	add_child(label)

func _process(_dt: float) -> void:
	if label == null:
		return
	tick_ += 1
	var through := crossed()
	if tick_ % 3 == 0:
		res = look()
	label.text = "%d m  %s\nclose to the lens: %d%%  %s\nrider in sight: %s   way ahead: %d%%\n%s" % [G.P.s, G.W.sec_at(G.P.s).kind, res.get("near", 0.) * 100., res.get("what", ""), "yes" if res.get("rider", true) else "NO", res.get("way", 1.) * 100., "THROUGH " + through if through != "" else ""]
	if res.get("near", 0.) > .25 or not res.get("rider", true) or through != "":
		print("CAM s=%d %s near %.2f %s rider %s way %.2f %s" % [G.P.s, G.W.sec_at(G.P.s).kind, res.near, res.what, res.rider, res.way, through])
	dots.queue_redraw()

func _draw_dots() -> void:
	for q in res.get("hits", []):
		dots.draw_circle(q, 9., Color(1, .1, .1, .8))

func gather() -> void:
	list.clear()
	for q: WorldGen.Sec in G.W.secs:
		if q.root == null or q.s1 < G.P.s - 25. or q.s0 > G.P.s + 40.:
			continue
		var skip := {} # things to be collected, burst through or knocked aside are no walls
		for l in q.loot:
			if l[4]:
				skip[l[4]] = 1
		for b in q.boxes:
			if b.node and (not b.live or b.kind in [WorldGen.SOFT, WorldGen.GLASS]):
				skip[b.node] = 1
		_walk(q.root, q.kind, skip)

func _walk(n: Node, kind: String, skip: Dictionary) -> void:
	for c in n.get_children():
		if skip.has(c) or c.is_queued_for_deletion() or c.has_meta("h"):
			continue
		if c is MeshInstance3D and c.is_visible_in_tree() and c.mesh:
			_put(c.mesh, c.global_transform, kind, "mesh%d" % c.get_index())
		elif c is MultiMeshInstance3D and c.is_visible_in_tree() and c.multimesh and c.visibility_range_begin < 20.:
			for i in c.multimesh.instance_count:
				_put(c.multimesh.mesh, c.global_transform * _inst(c.multimesh, i), kind, String(c.get_meta("key", "multi")))
		_walk(c, kind, skip)

## the opaque surfaces only: beams of light, spray and glass do not count
func _solid(m: Mesh) -> TriangleMesh:
	var F := PackedVector3Array()
	for i in m.get_surface_count():
		var mat := m.surface_get_material(i)
		if mat is ShaderMaterial and (mat.shader.resource_path.get_file().get_basename() in ["beam", "fx", "petal", "wake", "fall", "lines", "speed"] or "blend_" in mat.shader.code):
			continue
		var A := m.surface_get_arrays(i)
		var V: PackedVector3Array = A[Mesh.ARRAY_VERTEX]
		var X = A[Mesh.ARRAY_INDEX]
		if X == null or X.is_empty():
			F.append_array(V)
		else:
			for j in X:
				F.append(V[j])
	if F.is_empty():
		return null
	var t := TriangleMesh.new()
	t.create_from_faces(F)
	return t

func _inst(M: MultiMesh, i: int) -> Transform3D:
	if not M.has_meta("buf"):
		return M.get_instance_transform(i)
	var b: PackedFloat32Array = M.get_meta("buf")
	var o := i * (b.size() / M.instance_count)
	return Transform3D(Vector3(b[o], b[o + 4], b[o + 8]), Vector3(b[o + 1], b[o + 5], b[o + 9]), Vector3(b[o + 2], b[o + 6], b[o + 10]), Vector3(b[o + 3], b[o + 7], b[o + 11]))

func _put(m: Mesh, T: Transform3D, kind: String, name_: String) -> void:
	list.append([m, T, T * m.get_aabb(), kind, name_])

## nearest thing between two points: [distance, what] or an empty list
func hit(a: Vector3, b: Vector3) -> Array:
	var best := INF
	var what := ""
	for e in list:
		if not (e[2] as AABB).grow(.01).intersects_segment(a, b):
			continue
		if not tris.has(e[0]):
			tris[e[0]] = _solid(e[0])
		var t: TriangleMesh = tris[e[0]]
		if t == null:
			continue
		var I := (e[1] as Transform3D).affine_inverse()
		var h := t.intersect_segment(I * a, I * b)
		if not h.is_empty():
			var d := a.distance_to((e[1] as Transform3D) * (h.position as Vector3))
			if d < best:
				best = d
				var mat := (e[0] as Mesh).surface_get_material(0)
				var at: Vector2 = G.E.track((e[1] as Transform3D) * (h.position as Vector3))
				at_ = "%s s%.1f x%.1f y%.1f box %s" % [mat.resource_path.get_file() if mat else "", at.x, at.y, ((e[1] as Transform3D) * (h.position as Vector3)).y + G.W.T.oy - G.W.T.y(at.x), e[2]]
				what = "%s/%s" % [e[3], e[4]]
	return [] if best == INF else [best, what]

## what the camera sees now: near = share of the picture filled by something right in front of it, rider = in sight, way = share of the water ahead in sight
func look() -> Dictionary:
	gather()
	var C: Camera3D = G.C
	var z := C.get_viewport().get_visible_rect().size
	var o := C.global_position
	var near := 0
	var what := ""
	var hits := []
	for i in 5:
		for j in 8: # the lowest rows only show the water beside the tube
			var p := Vector2((i + .5) / 5. * z.x, (j + .5) / 10. * z.y)
			var h := hit(o, o + C.project_ray_normal(p) * NEAR)
			if not h.is_empty():
				near += 1
				what = h[1]
				hits.append(p)
	var P: PlayerTube = G.P
	var me := P.global_position + Vector3(0, .75, 0)
	var rider := hit(o, me - (me - o).normalized() * .4)
	var way := 0
	for d in [9., 14., 20.]:
		for x in [-1.6, 1.6]:
			var t: Vector3 = G.W.T.pos(P.s + d, clampf(P.x + x, -G.W.sec_at(P.s + d).hw(P.s + d) + .5, G.W.sec_at(P.s + d).hw(P.s + d) - .5), G.W.T.y(P.s + d) + G.W.sec_at(P.s + d).off(P.s + d, 0.) + 1.1) if G.W.sec_at(P.s + d).g0 == INF else Vector3.INF
			if t == Vector3.INF or hit(o, t).is_empty():
				way += 1
	return {near = near / 40., what = what if near else "", rider = rider.is_empty(), by = "" if rider.is_empty() else rider[1], way = way / 6., hits = hits}

## did the rider move through a wall since the last call?
func crossed() -> String:
	var P: PlayerTube = G.P
	var o := Vector3(G.W.T.ox, G.W.T.oy, G.W.T.oz)
	var p := P.global_position + Vector3(0, .7, 0)
	var a := last_p
	var same := o == last_o
	last_p = p
	last_o = o
	if a == Vector3.INF or not same or a.distance_to(p) > 3. or a.distance_to(p) < .01:
		return ""
	gather()
	var h := hit(a, p)
	return "" if h.is_empty() else h[1]
