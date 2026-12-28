extends Node
## Graphics presets plus a governor that keeps the frame rate up. Gameplay is identical at every level.
## "Auto" picks a level from the graphics chip, then follows what the phone really does: too slow lowers the resolution and, if that is not enough, the level;
## steady full speed tries the next level when the next ride is built, and goes straight back if the phone cannot hold it.
## Clear spare time per picture (measured in the menu too) allows that step after a few seconds. Heat and memory running out lower the level as well.
## A level the player picked is left alone: the game only says so when it is too much (`strain`, `suits`).
const NAMES := ["Low", "Medium", "High", "Ultra"]
const PIX := [.72e6, 1.05e6, 1.9e6, 3.7e6] ## pixels of the 3D picture each level starts with; the interface is always drawn at full size
const FULL := [.77, .92, 1., 1.] ## never more than this share of the screen
var level := 1
var auto := true
var particles := 1.
var scale3d := 1.
var top := 1. ## highest scale worth trying: lowered when going up made the game slow
var floor3d := .5
var start3d := 1. ## what this level began with
var acc := 0.
var frames := 0
var low := 0
var good := 0
var rose := false
var rest := 4. ## seconds to ignore after a start or a change, while things load
const STEADY := 25 ## seconds of full speed before a higher level is tried
const EASY := 6 ## seconds that are enough when a picture takes less than SPARE
const SPARE := [8., 4., 11., 0.] ## ms per level, of the 16.7 there are at 60 a second. Measured without a graphics card, a level up costs 1.7, 4.3 and 1.25 times as much
const COOL := 45. ## seconds a phone has to stay cool before the level heat took away comes back
const AGAIN := 10 ## rides before a level that was too much is tried once more
var half := false ## an even 30 pictures a second, where even the lightest picture is too much for 60
var hard := 0 ## seconds in a row in which nothing was left to lower
var fresh := false ## the first picture after a start begins as sharp as the last one ended
var gpu_ms := 0. ## graphics chip and game, ms per picture; 0 where it cannot be measured
var cpu_ms := 0.
var began := 0
var script_ms := 0. ## what the game itself computes for one picture
var worst := 0. ## the longest picture of this ride in ms
var steady := 0
var trial := 0 ## seconds left in which a level just raised has to prove itself
var easy := 0
var work := 0. ## ms the graphics chip or the game needed for a picture, the longer of the two; 0 where it cannot be measured
var rate_now := 0. ## pictures in the last second
var strain := 0 ## seconds a level picked by hand has been too slow
var before_heat := -1 ## the level to go back to once the phone has cooled down
var heat := 0 ## Android's own scale: 0 none, 1 light, 2 moderate, 3 severe, up to 6
var cool := 0.
var heat_wait := 0.
var tight := 0 ## checks in a row with hardly any memory left
var look := 0.
var power: Object ## Android's PowerManager
var tasks: Object ## Android's ActivityManager
var room_info: Object
var fake := {} ## tests: heat, free, work
var force := false ## tests: run the governor off the phone too
var world: WorldGen
var sky: SkyLight
var sized := Vector2i.ZERO

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	process_priority = -1000
	var last := Last.new()
	last.process_priority = 1000
	last.process_mode = PROCESS_MODE_ALWAYS
	add_child(last)
	if OS.has_feature("android") and Engine.has_singleton("AndroidRuntime"):
		var app: Object = Engine.get_singleton("AndroidRuntime").getApplicationContext()
		if app:
			tasks = app.getSystemService("activity")
			if tasks:
				room_info = JavaClassWrapper.wrap("android.app.ActivityManager$MemoryInfo").call("ActivityManager$MemoryInfo")
			if JavaClassWrapper.wrap("android.os.Build$VERSION").SDK_INT >= 29:
				power = app.getSystemService("power")
	pick(int(Save.d.quality))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--q="):
			level = clampi(int(a.substr(4)), 0, 3)
			auto = false
	particles = [.4, .75, 1., 1.3][level]

## -1 is automatic; what an earlier run learned about this phone is kept
func pick(q: int) -> void:
	auto = q < 0
	level = clampi(q, 0, 3)
	steady = 0
	easy = 0
	trial = 0
	strain = 0
	before_heat = -1
	hard = 0
	fresh = auto
	half = auto and int(Save.d.runs) < int(Save.d.half_run) + AGAIN
	if auto:
		level = detect() if int(Save.d.learned) < 0 else mini(int(Save.d.learned), most())

func _old() -> bool:
	return RenderingServer.get_current_rendering_method() == "gl_compatibility"

## memory in MB: all of it, what is free, and whether the system itself says that it runs short. The engine knows none of this on Android (-1).
func memory() -> Array:
	if room_info:
		tasks.getMemoryInfo(room_info)
		var c: Object = room_info.getClass()
		return [int(c.getField("totalMem").getLong(room_info)) / 1048576, int(c.getField("availMem").getLong(room_info)) / 1048576, bool(c.getField("lowMemory").getBoolean(room_info))]
	var m := OS.get_memory_info()
	return [maxi(int(m.get("physical", 0)), 0) / 1048576, maxi(int(m.get("available", 0)), 0) / 1048576, false]

func _ram() -> int:
	return memory()[0]

## the highest level Auto may ever try here: speed can be measured, running out of memory cannot
func most() -> int:
	if not (OS.has_feature("mobile") or force):
		return 3
	return 1 if _old() else mini(room(_ram()), 1 if OS.has_feature("32") else 3)

## phones report less than what the box says: 8 GB are 6900 to 7500 here, 6 GB about 5500
static func room(ram: int) -> int:
	return 3 if ram <= 0 or ram >= 6600 else (2 if ram >= 5000 else (1 if ram >= 3300 else 0))

## between two rides: the moment to try more, because the world is built anew anyway
func calm() -> void:
	if world == null or not auto or heat >= 2:
		return
	if before_heat > level:
		if cool >= COOL:
			level = mini(before_heat, most())
			before_heat = -1
			apply(world, sky)
			trial = 40
			rest = 4.
		return
	before_heat = -1
	if (steady < STEADY and easy < EASY) or level >= most():
		return
	if int(Save.d.cap) >= 0 and level + 1 >= int(Save.d.cap) and int(Save.d.runs) < int(Save.d.cap_run) + AGAIN:
		return
	level += 1
	apply(world, sky)
	trial = 40
	rest = 4.

func _lower() -> void:
	Save.d.cap = level
	Save.d.cap_run = int(Save.d.runs)
	level -= 1
	Save.d.learned = level
	Save.save()
	trial = 0
	before_heat = -1
	apply(world, sky)
	rest = 2.

## the highest level this phone is likely to hold, from its chip, its memory and what Auto measured
func suits() -> int:
	var q := detect() if int(Save.d.learned) < 0 else int(Save.d.learned)
	return mini(maxi(q, detect()) if int(Save.d.cap) < 0 else q, most())

## a level picked by hand that is too much: guessed when it is picked, measured while riding
func too_much() -> bool:
	return not auto and (strain >= 8 or (level > suits() and (force or OS.has_feature("mobile"))))

## every few seconds. Heat is for a while only, so nothing is remembered; too little memory is remembered like a level that was too slow.
func _phone(dt: float) -> void:
	heat = int(fake.get("heat", power.getCurrentThermalStatus() if power else 0))
	cool = cool + dt if heat < 2 else 0.
	heat_wait = maxf(heat_wait - dt, 0.)
	if auto and heat >= 3 and heat_wait <= 0.:
		heat_wait = 25.
		if level > 0:
			if before_heat < 0:
				before_heat = level
			level -= 1
			trial = 0
			apply(world, sky)
			rest = 2.
		else:
			top = floor3d
			_scale(floor3d)
	var m := memory()
	var left := float(fake.get("free", float(m[1]) / m[0] if m[0] > 0 and m[1] > 0 else 1.))
	tight = tight + 1 if left < .06 or m[2] else 0
	if auto and tight >= 3 and level > 0:
		tight = 0
		_lower()

func detect() -> int:
	if not OS.has_feature("mobile"):
		return 2
	if _old():
		return 0
	return rate(RenderingServer.get_video_adapter_name(), _ram(), OS.get_processor_count())

## how much a graphics chip can take. Memory says little: many phones with 8 GB have a small one.
static func rate(gpu: String, ram: int, cores: int) -> int:
	var g := gpu.to_lower()
	var num := 0
	for part in g.replace("-", " ").split(" "):
		var d := part.lstrip("gt")
		if d.left(1).is_valid_int():
			num = d.to_int()
			break
	var r := 1
	if "adreno" in g:
		r = 3 if (num >= 740 and num < 800) or num >= 830 else 2 if (num >= 730 and num < 800) or num >= 825 else (1 if num >= 642 else 0)
	elif "immortalis" in g:
		r = 3
	elif "mali" in g:
		r = 0 if "mali-t" in g or num < 76 or num == 310 else (2 if num >= 715 else 1)
	elif "xclipse" in g:
		r = 3 if num >= 940 else (2 if num >= 920 else 1)
	elif "powervr" in g or "img" in g:
		r = 0
	elif cores < 6:
		r = 0
	return mini(r, room(ram))

func _start(win: Vector2i) -> void:
	sized = win
	var s := minf(FULL[level], sqrt(PIX[level] / maxf(float(win.x) * win.y, 1.))) if OS.has_feature("mobile") or force else [.77, .92, 1., 1.][level] as float
	start3d = s
	top = minf(FULL[level], s * 1.25)
	floor3d = maxf(.36, s * .72)
	var f: Array = Save.d.fit
	_scale(clampf(float(f[1]), floor3d, s) if fresh and auto and f.size() == 2 and int(f[0]) == level else s)
	fresh = false

func apply(W: WorldGen, A: SkyLight) -> void:
	world = W
	sky = A
	var v := get_viewport()
	steady = 0
	easy = 0
	RenderingServer.viewport_set_measure_render_time(v.get_viewport_rid(), auto and (force or OS.has_feature("mobile")))
	particles = [.4, .75, 1., 1.3][level]
	_start(get_window().size)
	v.msaa_3d = Viewport.MSAA_2X if level < 2 else Viewport.MSAA_4X
	v.anisotropic_filtering_level = [Viewport.ANISOTROPY_2X, Viewport.ANISOTROPY_4X, Viewport.ANISOTROPY_8X, Viewport.ANISOTROPY_16X][level]
	v.texture_mipmap_bias = [-.2, -.35, -.5, -.5][level]
	W.lod = mini(level, 2)
	W.rich = level > 2
	W.ahead = [170., 220., 300., 300.][level]
	Mats.warm(level)
	W.get_tree().call_group("fits", "fit")
	# without Vulkan, light with a shadow is drawn in a second pass and added as screen colours, which comes out far too bright and costs every draw call again
	var old := _old()
	A.sun.shadow_enabled = level > 0 and not old
	A.sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if level < 2 else (DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if level < 3 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)
	A.sun.directional_shadow_max_distance = [30., 36., 90., 150.][level]
	RenderingServer.directional_shadow_atlas_set_size([512, 2048, 4096, 4096][level], true)
	RenderingServer.directional_soft_shadow_filter_set_quality([RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW, RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM][level])
	A.env.glow_enabled = level > 0 and not old
	W.get_tree().call_group("lens", "set_visible", level > 1)
	fps()
	if not v.size_changed.is_connected(_resized):
		v.size_changed.connect(_resized)

## a phone was unfolded, or its window changed size: a different number of pixels to fill
func _resized() -> void:
	var win := get_window().size
	if is_instance_valid(world) and OS.has_feature("mobile") and win != sized:
		_start(win)
		rest = 2.

func _scale(s: float) -> void:
	scale3d = s
	if auto:
		Save.d.fit = [level, s]
	get_viewport().scaling_3d_scale = s

## 60 by default; phones with a faster panel can follow it
func fps() -> void:
	Engine.max_fps = 0 if Save.d.fast else (30 if half and auto else 60)

func _process(_dt: float) -> void:
	began = Time.get_ticks_usec()
	if not (OS.has_feature("mobile") or force) or world == null or get_tree().paused:
		return
	var dt := _dt / maxf(Engine.time_scale, .01)
	if rest > 0.:
		rest -= minf(dt, .1)
		return
	look += dt
	if look >= 5.:
		_phone(look)
		look = 0.
	acc += dt
	frames += 1
	worst = maxf(worst, dt * 1000.)
	if auto:
		var v := get_viewport().get_viewport_rid()
		var gpu := RenderingServer.viewport_get_measured_render_time_gpu(v)
		var cpu := RenderingServer.viewport_get_measured_render_time_cpu(v) + RenderingServer.get_frame_setup_time_cpu() + script_ms # not TIME_PROCESS: that one is the worst of a second and counts the waiting
		gpu_ms = lerpf(gpu_ms, gpu, .1) if gpu > .01 else 0.
		cpu_ms = lerpf(cpu_ms, cpu, .1) if gpu > .01 else 0.
		work = maxf(gpu_ms, cpu_ms)
	if acc >= 1.:
		judge(frames / acc)
		acc = 0.
		frames = 0

## once a second: `f` frames were drawn
func judge(f: float) -> void:
	rate_now = f
	if not auto:
		strain = clampi(strain + (1 if f < 48. else -1), 0, 20)
		return
	var aim := 30. if half else 60.
	if f < aim * .9:
		low += 1
		good = 0
	else:
		low = 0
		good = good + 1 if f > aim * .95 else 0
	trial = maxi(trial - 1, 0)
	# full speed at the full picture of this level: there may be room for more
	if f <= 57. or scale3d < start3d - .005:
		steady = 0
		easy = 0
	else:
		steady += 1
		var w: float = fake.get("work", work)
		easy = easy + 1 if w > 0. and w < SPARE[level] else 0
		if trial == 0 and auto and level > int(Save.d.learned) and steady >= 10:
			Save.d.learned = level # held: the next start begins here
			Save.save()
	# far too slow counts at once, a little slow has to last
	if low >= (1 if f < aim * .73 else 2):
		low = 0
		var g: float = fake.get("gpu", gpu_ms)
		var c: float = fake.get("cpu", cpu_ms)
		if level > 0 and g > 0. and c > 15. and c > g * 1.2: # the chip that draws is not what is slow: fewer pixels would not help, fewer things do
			_lower()
			return
		if rose:
			top = maxf(floor3d, scale3d - .04)
			rose = false
		if auto and trial > 0 and level > 0:
			_lower()
		elif scale3d > floor3d + .005:
			_scale(maxf(floor3d, scale3d * clampf(sqrt(f / aim), .78, .95)))
			rest = 1. # new picture buffers cost a moment of their own
		elif auto and level > 0:
			_lower()
		elif not half and not Save.d.fast: # nothing left to lower: an even 30 looks smoother than anything uneven above it
			hard += 1
			if hard >= 4 and f < 50.:
				half = true
				hard = 0
				Save.d.half_run = int(Save.d.runs)
				fps()
				_scale(start3d)
				rest = 1.
	elif good >= 10 and scale3d < top - .005 and heat < 2:
		_scale(minf(top, scale3d + .04))
		rose = true
		good = 0
	elif good >= 5:
		rose = false
		hard = 0

## what somebody looking for the reason of a slow picture needs to know, in one line
func report() -> String:
	var t := "%s, %d%% sharp, %d fps" % [RenderingServer.get_video_adapter_name(), roundi(scale3d * 100.), roundi(rate_now)]
	if work > 0.:
		t += ", graphics %.0f ms, game %.0f ms" % [gpu_ms, cpu_ms]
	return t + ", longest %d ms" % roundi(worst)

## runs after everything else in a frame, as this node runs before
class Last extends Node:
	func _process(_dt: float) -> void:
		Perf.script_ms = lerpf(Perf.script_ms, (Time.get_ticks_usec() - Perf.began) / 1000., .1)
