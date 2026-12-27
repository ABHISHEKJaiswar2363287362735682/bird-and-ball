class_name Zones
## Builds each section: solids, scenery and collectibles in one place so what you see is what you hit.
const S := WorldGen.SOLID
const YEL := Color(.80, .42, .02)

static func build(c: WorldGen.Ctx) -> void:
	match c.sec.zone:
		0, 1:
			ZoneCity.build(c)
		9, 10, 11:
			ZoneStorm.build(c)
		_:
			ZoneWild.build(c)
	if c.sec.zone > 0:
		Scenery.dress(c)
	extras(c)

## now and then an open stretch gets one more thing to read: a gate that swings from side to side, or a footbridge that gives way.
## Own random numbers, so every route that was there before stays as it was; both ask Guard for room and give up without it.
static func extras(c: WorldGen.Ctx) -> void:
	var q := c.sec
	if q.zone not in [0, 2, 4, 5, 6, 8, 11] or q.shape not in ["flat", "river"] or q.ceil < 50. or q.dark > .1 or q.g0 < INF or q.opt.get("sea", false) or q.s1 - q.s0 < 40 or q.s0 < 150.:
		return
	var r := Scenery.rng(q, 5150)
	if r.randf() > lerpf(.34, .60, q.dif):
		return
	var bridge := r.randf() < .5
	for i in 6:
		var s := lerpf(q.s0 + 14., q.s1 - 8., r.randf())
		if (falling_bridge(c, s, r) if bridge else swing_gate(c, s, r)):
			return

## two lattice doors with an opening between them that drifts to and fro; the middle of it is open at any moment
static func swing_gate(c: WorldGen.Ctx, s: float, r: RandomNumberGenerator) -> bool:
	var hw := c.sec.hw(s)
	const W := 3.
	const GAP := 5.4
	const AMP := 1.45
	if hw < W + GAP * .5 + .4:
		return false
	for o: Array in c.sec.over:
		if s > o[0] - 5. and s < o[1] + 5.:
			return false
	var room := maxf(0., hw - GAP * .5 - AMP - .3)
	var x := clampf(r.randf_range(-1., 1.) * 3.4, -room, room)
	var spots := []
	for e in [-1., 1.]:
		var xx: float = x + e * (GAP + W) * .5
		if is_nan(Guard.fit(c, s, xx, .35, W * .5, WorldGen.SOLID, 1.9, 0., AMP).x):
			return false
		spots.append(xx)
	var f := r.randf_range(.8, 1.15)
	for i in 2:
		var e := -1. if i == 0 else 1.
		var b := c.solid(s - .35, s + .35, spots[i] - W * .5, spots[i] + W * .5, 1.9, 1.9)
		b.amp = AMP
		b.frq = f
		var g := Geo.new()
		for y in [.12, 1.02, 1.78]:
			g.box("verm", Kit.O(0, y, 0), Vector3(W, .16, .16), Color.WHITE, .9, "", 63)
		for k in 7:
			g.box("dark" if k % 6 else "verm", Kit.O((k / 6. - .5) * (W - .16), -.7, 0), Vector3(.16 if k % 6 == 0 else .09, 2.7, .12), Color.WHITE if k % 6 == 0 else Japan.lin(Japan.INK), .9, "", 63)
		g.box("paint", Kit.O(-e * (W * .5 - .10), .2, .02), Vector3(.24, 1.66, .24), Kit.YEL, 1., "", 63) # bright edge toward the way through
		Japan.lantern(g, Kit.O(-e * (W * .5 - .10), 2.42, 0), .24, false)
		c.dyn.append([b, g, c.at(s, spots[i])])
	ducks(c, s - 5., x, 4)
	return true

## footbridge with a rotten middle: it drops into the current well ahead of the rider and leaves a way round on both sides
static func falling_bridge(c: WorldGen.Ctx, s: float, r: RandomNumberGenerator) -> bool:
	var hw := c.sec.hw(s)
	const H := 7.
	const W := 3.8
	if hw < W * .5 + 3.2 or not c.sec.over.all(func(o: Array) -> bool: return s < o[0] - 7. or s > o[1] + 7.):
		return false
	var at := Guard.fit(c, s, r.randf_range(-.3, .3) * hw, 1.4, W * .5, WorldGen.SOLID, .95, 2.)
	if is_nan(at.x):
		return false
	s = at.x
	var x := at.y
	var end := hw + .6
	for e in [-1., 1.]:
		var a: float = x + e * (W * .5 + .1)
		var L := absf(e * end - a)
		_deck(c.o, c.at(s, (a + e * end) * .5, H), L, e)
		c.o.box("stone", c.at(s, e * (end + .7), -6.), Vector3(1.6, H + 6.3, 3.6), Color.WHITE)
	var g := Geo.new()
	_deck(g, Kit.O(0, .35, 0), W, 0.)
	faller(c, g, s, x, 1.4, W * .5, .95, H - .35)
	c.sec.over.append([s - 1.8, s + 1.8, H - .6])
	ducks(c, s - 4., x + (W * .5 + 1.5) * (1. if x < 0. else -1.), 4)
	return true

## a straight length of red footbridge; `torn` names the side where the boards end in splinters (0: both)
static func _deck(g: Geo, T: Transform3D, w: float, torn: float) -> void:
	var n := maxi(3, int(w / .42))
	for i in n:
		var u := (i + .5) / n - .5
		var rag := (absf(sin(i * 7.3)) * .5) if (torn == 0. and (i < 2 or i > n - 3)) or (torn > 0. and i < 2) or (torn < 0. and i > n - 3) else 0.
		g.box("planks", T * Kit.O(u * w, 0, rag * .6), Vector3(w / n - .04, .14, 2.9 - rag * 1.6), Color.WHITE, .7, "", 63)
	for z in [1.4, -1.4]:
		g.box("verm", T * Kit.O(0, -.34, z), Vector3(w, .34, .2), Color.WHITE, .9, "", 63)
		for y in [.55, .95]:
			g.box("verm", T * Kit.O(0, y, z), Vector3(w, .09, .09), Color.WHITE, .9, "", 63)
		for i in maxi(2, int(w / 1.3)) + 1:
			g.box("verm", T * Kit.O((float(i) / maxi(2, int(w / 1.3)) - .5) * (w - .14), .1, z), Vector3(.13, .98, .13), Color.WHITE, .9, "", 63)

## the running surface itself
static func surface(c: WorldGen.Ctx) -> void:
	var q := c.sec
	var ds: float = ([1.4, 1., .75][c.lod] if q.depth > .3 else 1.) if q.depth > .3 or q.shape != "flat" else 2.
	if c.lod == 0 and q.depth <= .3:
		ds *= 2. if q.shape == "flat" else 1.
	var spans := [[float(q.s0), minf(q.g0, q.s1)], [q.g1, float(q.s1)]] if q.g0 < INF else [[float(q.s0), float(q.s1)]]
	for sp in spans:
		if sp[1] - sp[0] < .1:
			continue
		var n := maxi(1, int(ceilf((sp[1] - sp[0]) / ds)))
		var m: int = 16 if q.shape != "flat" else (12 if q.depth < .3 else [12, 16, 22][c.lod])
		var XS := []
		if q.opt.get("sea", false):
			for o: float in [130., 90., 62., 42., 28., 18., 11., 6., 2.5]:
				XS.append(-q.hw0 - o)
		for j in m + 1:
			XS.append(NAN if j < 0 else float(j) / m * 2. - 1.)
		if q.opt.get("sea", false):
			for o: float in [2.5, 6., 11., 18., 28., 42., 62., 90., 130.]:
				XS.append(q.hw0 + o)
		var ins := 9 if q.opt.get("sea", false) else 0
		var m0 := m
		m = XS.size() - 1
		var B := c.f.buf("~" + q.flow)
		var base := B.v.size()
		for i in n + 1:
			var s := lerpf(sp[0], sp[1], float(i) / n)
			var es := clampf(s, q.s0 + .001, q.s1 - .001)
			if q.g0 < INF:
				es = minf(es, q.g0 - .001) if sp[1] <= q.g0 else maxf(es, q.g1 + .001)
			var y := c.tr.y(s)
			var hw := q.hw(s)
			var F := c.tr.frame(s, 0., 0.)
			var sl := (c.tr.y(s + .5) - c.tr.y(s - .5))
			var v := (q.v - sl * 16.) / 24.
			var u := s - q.s0
			var e := q.s1 - s
			var dep: float = q.depth if q.pre.is_empty() else lerpf(q.pre.depth, q.depth, smoothstep(0., 9., u)) # waves and colour carry on from the water before
			var sk := 1.
			if q.dark > 0.:
				sk = maxf(lerpf(q.sky0, q.sky1, u / (q.s1 - q.s0)), .9 * exp(-minf(u, e) / 6.)) if not q.zone == 1 else q.sky0
			for j in m + 1:
				var out: bool = j < ins or j > ins + m0
				var x: float = XS[j] if out else XS[j] * hw
				var o := 0. if out else q.off(es, x)
				if out and c.tr.curv(s) * x > .0:
					x = signf(x) * minf(absf(x), .85 / maxf(absf(c.tr.curv(s)), .0001))
				var ox := (q.off(es, minf(x + .2, hw)) - q.off(es, maxf(x - .2, -hw))) / .4 if not out else 0.
				var oz := (q.off(minf(es + .3, q.s1 - .001) if q.g0 == INF else es, x) - q.off(maxf(es - .3, q.s0 + .001) if q.g0 == INF else es, x)) / .6 + sl
				var nn := (F.basis.x * -ox + Vector3.UP + F.basis.z * oz).normalized()
				var foam := .0
				if q.g0 < INF:
					foam = .75 * exp(-absf(s - q.g0) / 2.) if s <= q.g0 else .95 * exp(-(s - q.g1) / 7.)
				foam = maxf(foam, clampf(-sl * 1.1 - .10, 0., .40))
				if q.depth > .3:
					foam = maxf(foam, .35 * smoothstep(hw - 1.2, hw, absf(x))) if ins == 0 else foam
				var vv := v
				for l in q.lanes:
					var k := smoothstep(l[0] - 2., l[0] + 2., s) * smoothstep(l[1] + 2., l[1] - 2., s) * smoothstep(l[2] - .6, l[2] + .6, x) * smoothstep(l[3] + .6, l[3] - .6, x)
					vv += l[4] / 24. * k
					foam = maxf(foam, .42 * k)
				c.f.vert(B, c.tr.pos(s, x, y + o), nn, F.basis.x, Color(dep * (smoothstep(hw + .5, hw * .7, absf(x)) if q.shape == "river" else 1.), clampf(vv, 0., 1.), foam, sk), Vector2(x, fmod(s, 4096.) if s < 4096. else s - 4096. * floorf(q.s0 / 4096.)))
		for i in n:
			for j in m:
				var a := base + i * (m + 1) + j
				var b := a + m + 1
				B.ix.append_array([a, b, a + 1, a + 1, b, b + 1])
	if not q.pre.is_empty():
		_lead(c)
	if q.g0 < INF:
		curtain(c, q.g0, q.hw(q.g0), 14. if q.zone == 0 else (c.tr.y(q.g0) - c.tr.y(q.g1)) + 1.)

## the new water creeps in over the last metres of the old one, so there is no line where two stretches meet
static func _lead(c: WorldGen.Ctx) -> void:
	var q := c.sec
	const L := 7.
	const N := 9
	const M := 12
	var B := c.f.buf("~" + q.flow + "+")
	var base := B.v.size()
	for i in N + 1:
		var k := float(i) / N
		var s := q.s0 - L * (1. - k)
		var F := c.tr.frame(s, 0., 0.)
		var sl := c.tr.y(s + .5) - c.tr.y(s - .5)
		for j in M + 1:
			var x: float = (float(j) / M * 2. - 1.) * q.pre.hw
			var o := .015
			if q.pre.river:
				o += .10 * sin((s - q.pre.ps0) * .13 + x * .2) + maxf(0., absf(x) - q.pre.phw * .86) * .10
			c.f.vert(B, c.tr.pos(s, x, c.tr.y(s) + o), (Vector3.UP + F.basis.z * sl).normalized(), F.basis.x, Color(q.pre.depth, clampf((lerpf(q.pre.v, q.v, k) - sl * 16.) / 24., 0., 1.), k, q.sky0 if q.dark > 0. else 1.), Vector2(x, fmod(s, 4096.) if s < 4096. else s - 4096. * floorf(q.s0 / 4096.)))
	for i in N:
		for j in M:
			var a := base + i * (M + 1) + j
			var b := a + M + 1
			B.ix.append_array([a, b, a + 1, a + 1, b, b + 1])

## water pouring over an edge, thrown forward by its own speed
static func curtain(c: WorldGen.Ctx, s: float, hw: float, drop: float, v := 5.) -> void:
	var B := c.fall.buf("fall")
	var base := B.v.size()
	var n := 9
	var m := 14
	for i in n + 1:
		var t := sqrt(2. * drop / 9.8) * i / n
		for j in m + 1:
			var x := lerpf(-hw, hw, float(j) / m)
			var F := c.at(s, x, -.5 * 9.8 * t * t + .015)
			var d := .75 + .25 * sin(j * 2.3 + c.sec.sd % 7)
			c.fall.vert(B, F.origin - F.basis.z * (v * t * (1. + .12 * sin(j * 1.7))), F.basis.z, F.basis.x, Color(clampf(d * (.55 + .5 * i / n), 0., 1.), 1. if i > 0 else .35, 0., maxf(c.sec.sky0, .1)), Vector2(x, 4.9 * t * t))
	for i in n:
		for j in m:
			var a := base + i * (m + 1) + j
			B.ix.append_array([a, a + 1, a + m + 1, a + 1, a + m + 2, a + m + 1])

## straight falling jet from an outlet
static func jet(c: WorldGen.Ctx, T: Transform3D, w: float, drop: float, v := 2., mt := "fall") -> void:
	var B := c.fall.buf(mt)
	var base := B.v.size()
	const NJ := 11
	const MJ := 9
	for i in NJ:
		var t := sqrt(2. * drop / 9.8) * i / (NJ - 1.)
		for j in MJ:
			var u := j / (MJ - 1.) * 2. - 1.
			var a := PI * j / (MJ - 1.)
			var ww := w * (1. + i * .045) * (1. + .10 * sin(i * 1.3 + j * 2.1))
			var e := 1. if mt == "lava" else smoothstep(1., .55, absf(u))
			c.fall.vert(B, T * Vector3(-cos(a) * ww * .5, -4.9 * t * t, sin(a) * ww * (.26 + .05 * sin(j * 2.7 + i)) + v * t), T.basis * Vector3(-cos(a), .1, sin(a)), T.basis.x, Color(.8 + .15 * sin(j * 1.9), e, 0, maxf(c.sec.sky0, .12)), Vector2(u * w * .7, 4.9 * t * t))
	for i in NJ - 1:
		for j in MJ - 1:
			var a := base + i * MJ + j
			B.ix.append_array([a, a + MJ, a + 1, a + 1, a + MJ, a + MJ + 1])

# ---- shared placement helpers
## metres between obstacle rows: reaction time at this section's speed, shrinking with difficulty
static func step(q: WorldGen.Sec) -> float:
	return clampf(q.v * lerpf(.98, .72, q.dif), 13., 20.)

static func ducks(c: WorldGen.Ctx, s: float, x: float, n := 5, dx := 0., gap := 3.2, h := .30) -> void:
	if is_nan(x):
		return
	for i in n:
		c.sec.loot.append([s + i * gap, x + dx * i, h, 0, null])

static func arc(c: WorldGen.Ctx, s: float, x: float, n: int, top: float, L: float, gold := false) -> void:
	if is_nan(x):
		return
	for i in n:
		var t := (i + .5) / n
		c.sec.loot.append([s + L * t, x, .5 + top * 4. * t * (1. - t), 2 if gold and i == n / 2 else 0, null])

## returns where the ramp really stands (NAN if there was no room), so whatever belongs to the jump can follow it
static func kick(c: WorldGen.Ctx, s: float, x: float, w := 3.2, h := 1.15, dy := 0.) -> float:
	var at := Guard.fit(c, s, x, 1.7, w * .5, WorldGen.KICK, h, 3.)
	if is_nan(at.x):
		return NAN
	s = at.x
	x = at.y
	Kit.kicker(c.o if c.sec.dark < .5 else c.i, c.at(s, x, dy), w, 3.4, h)
	var b := c.solid(s - 1.7, s + 1.7, x - w * .5, x + w * .5, .03 + dy, h + dy, WorldGen.KICK)
	b.tag = "ramp"
	return x

static func soft(c: WorldGen.Ctx, key: String, s: float, x: float, hs: float, h: float, turn := 0., dy := 0.) -> void:
	var at := Guard.fit(c, s, x, hs, hs, WorldGen.SOFT, h, 5.)
	if is_nan(at.x):
		return
	s = at.x
	x = at.y
	var b := c.solid(s - hs, s + hs, x - hs, x + hs, h, h, WorldGen.SOFT)
	b.tag = key
	b.pha = turn
	c.dyn.append([b, key, c.at(s, x, dy, turn)])

static func pebbles(c: WorldGen.Ctx, s: float, x: float, R := 1.7, n := 70) -> void:
	var at := Guard.fit(c, s, x, R, R, WorldGen.GRIT, .4, 5.)
	if is_nan(at.x):
		return
	s = at.x
	x = at.y
	if c.lod == 0:
		n = n / 2
	for i in n:
		var a := c.r.randf() * TAU
		var d := sqrt(c.r.randf()) * R * (1. if i % 6 else 1.55)
		var h := maxf(0., (1. - d / R)) * R * .42 * c.r.randf_range(.5, 1.)
		var k := c.r.randf_range(2.2, 4.4)
		var B := Basis.from_euler(Vector3(c.r.randf() * 6., c.r.randf() * 6., c.r.randf() * 6.)).scaled(Vector3.ONE * k)
		var T := c.at(s + sin(a) * d, x + cos(a) * d, h + .06)
		var g := c.r.randf_range(.8, 1.25)
		c.inst("stones" + ["", "1", "2", "3", "4"][i % 5], Transform3D(B, T.origin), Color(g, g * .96, g * .92))
	c.solid(s - R * .8, s + R * .8, x - R * .8, x + R * .8, .25, .6, WorldGen.GRIT)

static func tube_lamp(c: WorldGen.Ctx, T: Transform3D, col: Color, e: float, rng := 10.) -> void:
	c.sec.lamps.append([T.origin - T.basis.y * .35, col, e, rng])

## something heavy that comes down as the player approaches
static func faller(c: WorldGen.Ctx, g: Variant, s: float, x: float, hs: float, hx: float, h: float, from: float, turn := 0.) -> void:
	var at := Guard.fit(c, s, x, hs, hx, WorldGen.SOLID, h, 6.)
	if is_nan(at.x):
		return
	s = at.x
	x = at.y
	var b := c.solid(s - hs, s + hs, x - hx, x + hx, h, h)
	b.fall = from
	c.dyn.append([b, g, c.at(s, x, 0., turn)])

static func rotor(c: WorldGen.Ctx, s: float, x: float, arm: float, sp: float) -> void:
	var at := Guard.fit(c, s, x, arm, arm, WorldGen.ROT, .95, 3.)
	if is_nan(at.x):
		return
	s = at.x
	x = at.y
	var b := c.solid(s - .4, s + .4, x - arm, x + arm, .95, .95, WorldGen.ROT)
	b.arm = arm
	b.frq = sp
	b.ang = c.r.randf() * 3.
	var g := Geo.new()
	g.box("rustp", Kit.O(0, .30, 0), Vector3(arm * 2., .42, .34), Color(.9, .75, .3), .7, "", 63)
	for i in int(arm * 2.):
		g.box("paint", Kit.O(-arm + .5 + i, .295, 0), Vector3(.42, .43, .36), Color(.02, .02, .02), 1., "", 63)
	g.lathe("rust", Kit.O(0, -1.), [Vector2(.45, 0), Vector2(.45, 2.), Vector2(.3, 2.15), Vector2(.3, 2.3), Vector2(0, 2.32)], 14, Color(1, 1, 1))
	c.dyn.append([b, g, c.at(s, x)])
