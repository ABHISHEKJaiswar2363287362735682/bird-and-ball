extends SceneTree
## The riders for the lowest graphics level: the same shapes with about a fifth of the triangles.
## godot --headless --path . --script tools/light_riders.gd   (after each change of assets/rider/rider*.res)
func _init() -> void:
	for ch in 7:
		var R: RiderMesh = load("res://assets/rider/rider%d.res" % ch)
		var out: RiderMesh = RiderMesh.new()
		var P := {}
		var a := 0
		var b := 0
		for nm: String in R.parts:
			var src: ArrayMesh = R.parts[nm][1]
			var m := ArrayMesh.new()
			for i in src.get_surface_count():
				var A := src.surface_get_arrays(i)
				var name := src.surface_get_name(i)
				var im := ImporterMesh.new()
				im.add_surface(Mesh.PRIMITIVE_TRIANGLES, A, [], {}, null, name)
				im.generate_lods(60., 25., [])
				var n: int = A[Mesh.ARRAY_INDEX].size()
				a += n / 3
				var best: PackedInt32Array = A[Mesh.ARRAY_INDEX]
				var want := maxi(int(n * (.34 if name in ["face", "eye"] else .17)), 240)
				for l in im.get_surface_lod_count(0):
					var ix := im.get_surface_lod_indices(0, l)
					if ix.size() >= want * .7 and ix.size() < best.size():
						best = ix
				b += best.size() / 3
				m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _pack(A, best))
				m.surface_set_name(i, name)
			P[nm] = [R.parts[nm][0], m]
		out.parts = P
		ResourceSaver.save(out, "res://assets/rider/light%d.res" % ch, ResourceSaver.FLAG_COMPRESS)
		print("rider %d: %d -> %d triangles" % [ch, a, b])
	quit()

## only the corners that are still used
func _pack(A: Array, ix: PackedInt32Array) -> Array:
	var to := {}
	var keep := PackedInt32Array()
	var ni := PackedInt32Array()
	for i in ix:
		if not to.has(i):
			to[i] = keep.size()
			keep.append(i)
		ni.append(to[i])
	var total: int = A[Mesh.ARRAY_VERTEX].size()
	var B := []
	B.resize(Mesh.ARRAY_MAX)
	for k in Mesh.ARRAY_MAX:
		if A[k] == null or k == Mesh.ARRAY_INDEX:
			continue
		var w: int = A[k].size() / total
		var o = A[k].duplicate()
		o.resize(keep.size() * w)
		for i in keep.size():
			for j in w:
				o[i * w + j] = A[k][keep[i] * w + j]
		B[k] = o
	B[Mesh.ARRAY_INDEX] = ni
	return B
