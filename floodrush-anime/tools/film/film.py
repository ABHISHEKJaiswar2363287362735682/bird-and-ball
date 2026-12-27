#!/usr/bin/env python3
"""Films one raw, uncut ride of the game: a new place, rider and route every day.

  film.py OUT_DIR [--day N] [--seconds 90] [--parts 4] [--quality 3] [--zone N]

The game's own autopilot plays, without any protection. A ride that crashes is not used.
The project is never changed: a copy is patched so that a ride repeats exactly, and each process films one piece of it.
Writes video.mp4, sheet.jpg and info.json (title, description, tags) and stops with an error when a check fails.
Needs godot, ffmpeg, xvfb-run and a Vulkan driver (lavapipe is enough)."""
import argparse, concurrent.futures as cf, datetime, json, os, re, shutil, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
GAME = os.path.dirname(os.path.dirname(HERE))
W, H, FPS, LAP = 1080, 1920, 60, 90  # LAP: frames each piece starts early, so spray and foam are there at the seam
RIDERS = ["the otter", "the frog", "the red panda", "the seal", "the raccoon", "Kai", "Suzu"]
ENV = dict(os.environ, LP_NUM_THREADS="1", GALLIVM_PERF="no_aos_sampling,no_lod_ellipse")

def die(t):
    sys.exit("FAILED: " + t)

def patch(path, *subs):
    s = open(path).read()
    for a, b in subs:
        if a not in s:
            die("%s has changed, film.py no longer finds: %s" % (path, a.strip()))
        s = s.replace(a, b)
    open(path, "w").write(s)

def copy(dst):
    shutil.copytree(GAME, dst, ignore=lambda d, n: [x for x in n if d == GAME and x in ("build", "android", ".godot", "tests")])
    p = lambda f: os.path.join(dst, f)
    shutil.copy(os.path.join(HERE, "part.gd"), p("scripts/part.gd"))
    patch(p("project.godot"), ("[autoload]\n", '[autoload]\n\nPart="*res://scripts/part.gd"\n'))
    s = open(p("project.godot")).read()
    s = re.sub(r"window_width_override=\d+", "window_width_override=%d" % W, s)
    s = re.sub(r"window_height_override=\d+", "window_height_override=%d" % H, s)
    s += "\n[editor]\n\nmovie_writer/video_quality=0.95\n"
    open(p("project.godot"), "w").write(s)
    # the wall clock differs from run to run, the frame counter does not
    for f in ("audio_manager", "game_ui", "world_gen", "ads"):
        q = p("scripts/%s.gd" % f)
        s = open(q).read()
        s = s.replace("Time.get_ticks_msec()", "int(Engine.get_process_frames() * 1000. / 60.)").replace("Time.get_ticks_usec()", "int(Engine.get_process_frames() * 1000000. / 60.)")
        open(q, "w").write(s)
    line = '	seed(int(qa.get("seed", str(randi()))))\n'
    patch(p("scripts/game_manager.gd"), (line, "	WorkerThreadPool.wait_for_task_completion(pre)\n	pre = -1\n" + line + "	E.rng.seed = 77\n	B.rng.seed = 78\n"))
    subprocess.run(["godot", "--headless", "--path", dst, "--import"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=900)

def args(c, seed):
    return ["--qa", "--bot", "--log", "--seed=%d" % seed, "--q=%d" % c.quality, "--char=%d" % c.rider, "--zone=%d" % c.zone]

def steps(t):
    return re.findall(r"^t s=.*$", t, re.M)

def scout(c, seed):
    r = subprocess.run(["godot", "--headless", "--fixed-fps", str(FPS), "--path", c.dir, "--quit-after", str(c.frames), "--"] + args(c, seed), capture_output=True, text=True, timeout=1200)
    t = r.stdout
    bad = bool(re.search(r"^(CRASH|DEAD)", t, re.M)) or "SCRIPT ERROR" in t + r.stderr or len(steps(t)) < c.seconds - 4
    evs = set(re.findall(r"^t s=.* (\w+):\d+$", t, re.M))
    kinds = set(re.findall(r"^t s=.*? v=\S+ (\w+)", t, re.M))
    return dict(seed=seed, ok=not bad, score=3 * len(evs) + len(kinds), events=sorted(evs), log=steps(t))

def shoot(c, seed, k, a, b):
    f = os.path.join(c.out, "part%d.avi" % k)
    cmd = ["xvfb-run", "-a", "-s", "-screen 0 1280x2000x24", "godot", "--path", c.dir, "--rendering-method", "mobile", "--resolution", "%dx%d" % (W, H), "--write-movie", f, "--fixed-fps", str(FPS), "--quit-after", str(b), "--"]
    r = subprocess.run(cmd + args(c, seed) + ["--from=%d" % max(0, a - LAP)], capture_output=True, text=True, env=ENV, timeout=18000)
    open(f + ".log", "w").write(r.stdout + r.stderr)
    return f, steps(r.stdout), r.stdout

def main():
    A = argparse.ArgumentParser()
    A.add_argument("out")
    A.add_argument("--day", type=int, default=(datetime.datetime.now(datetime.timezone.utc).date() - datetime.date(2026, 12, 27)).days)
    A.add_argument("--seconds", type=int, default=90)
    A.add_argument("--parts", type=int, default=4)
    A.add_argument("--quality", type=int, default=3)
    A.add_argument("--zone", type=int, default=-1)
    c = A.parse_args()
    c.out = os.path.abspath(c.out)
    os.makedirs(c.out, exist_ok=True)
    c.dir = os.path.join(c.out, "game")
    if os.path.exists(c.dir):
        die("%s exists already, give a fresh folder" % c.dir)
    names = re.findall(r'"([^"]+)"', re.search(r"const ZONES\b.*?\[(.*?)\]", open(os.path.join(GAME, "scripts/planner.gd")).read(), re.S).group(1))
    c.frames, c.rider = c.seconds * FPS, c.day % len(RIDERS)
    if c.zone < 0:
        c.zone = [2, 5, 0, 4, 8, 6, 9, 11, 7, 10, 3, 1][c.day % 12]
    copy(c.dir)
    print("day %d: %s with %s" % (c.day, names[c.zone], RIDERS[c.rider]), flush=True)
    with cf.ThreadPoolExecutor(4) as X:
        found = []
        for lap in range(3):
            found = [r for r in X.map(lambda i: scout(c, 1000 + c.day * 100 + lap * 8 + i), range(8)) if r["ok"]]
            if found:
                break
        if not found:
            die("no ride without a crash in 24 tries")
        R = max(found, key=lambda r: r["score"])
        print("route %d, events: %s" % (R["seed"], ", ".join(R["events"]) or "none"), flush=True)
        cut = [c.frames * k // c.parts for k in range(c.parts + 1)]
        P = list(X.map(lambda k: shoot(c, R["seed"], k, cut[k], cut[k + 1]), range(c.parts)))
    for k, (f, log, out) in enumerate(P):
        if not re.search(r"Vulkan", out):
            die("part %d was not drawn with Vulkan" % k)
        if not log or log != P[-1][1][:len(log)]:
            die("part %d shows a different ride" % k)
    vid = os.path.join(c.out, "video.mp4")
    inp = sum((["-i", p[0]] for p in P), [])
    flt = "".join("[%d:v]trim=start_frame=%d:end_frame=%d,setpts=PTS-STARTPTS[v%d];" % (k, cut[k], cut[k + 1], k) for k in range(c.parts))
    flt += "".join("[v%d]" % k for k in range(c.parts)) + "concat=n=%d:v=1,scale=in_color_matrix=bt601:in_range=pc:out_color_matrix=bt709:out_range=tv:flags=lanczos+accurate_rnd,format=yuv420p[v]" % c.parts
    subprocess.run(["ffmpeg", "-v", "error", "-y"] + inp + ["-filter_complex", flt, "-map", "[v]", "-map", "%d:a" % (c.parts - 1), "-r", str(FPS), "-c:v", "libx264", "-preset", "slow", "-crf", "17", "-maxrate", "30M", "-bufsize", "60M", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-c:a", "aac", "-b:a", "320k", "-t", str(c.seconds), "-movflags", "+faststart", vid], check=True)
    check(c, vid, cut)
    place = names[c.zone].title()
    who = RIDERS[c.rider]
    info = dict(day=c.day, route=R["seed"], place=place, rider=who, events=R["events"], seconds=c.seconds,
        title="%s: raw gameplay with %s 🌊 Flood Rush Anime" % (place, who),
        description="One uncut ride through %s. No edits, no added music: only the game and its own sound.\n\nFlood Rush Anime is a small indie game still in development. This ride is played by the game's own autopilot, and the route is new every day.\n\nWhich place should we ride through next?\n\n#gameplay #indiegame #anime" % place,
        tags=["gameplay", "indie game", "anime game", "endless runner", "mobile game", "flood rush", "raw gameplay", place.lower()])
    if len(info["title"]) > 100:
        die("title too long")
    json.dump(info, open(os.path.join(c.out, "info.json"), "w"), indent=1, ensure_ascii=False)
    print("ready: " + info["title"])

def check(c, vid, cut):
    j = json.loads(subprocess.run(["ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", vid], capture_output=True, text=True, check=True).stdout)
    v = [s for s in j["streams"] if s["codec_type"] == "video"][0]
    if (v["width"], v["height"]) != (W, H) or abs(float(j["format"]["duration"]) - c.seconds) > .5 or int(v["nb_frames"]) != c.frames:
        die("wrong size or length: %sx%s, %s s, %s frames" % (v["width"], v["height"], j["format"]["duration"], v["nb_frames"]))
    t = subprocess.run(["ffmpeg", "-i", vid, "-vf", "blackdetect=d=0.3:pix_th=0.06,freezedetect=n=0.0005:d=1", "-af", "volumedetect", "-f", "null", "-"], capture_output=True, text=True).stderr
    m = re.search(r"mean_volume: (-?[\d.]+)", t)
    if "black_start" in t or "freeze_start" in t:
        die("a black or frozen stretch: " + "; ".join(re.findall(r"(?:black|freeze)_start\S*\s*\S*", t)[:4]))
    if not m or float(m.group(1)) < -45:
        die("no sound")
    # the step across a seam must not be larger than the steps beside it
    s = subprocess.run(["ffmpeg", "-v", "error", "-i", vid, "-vf", "scale=180:320,tblend=all_mode=difference,signalstats,metadata=print:key=lavfi.signalstats.YAVG:file=-", "-f", "null", "-"], capture_output=True, text=True).stdout
    y = [float(q) for q in re.findall(r"YAVG=([\d.]+)", s)]
    off = c.frames - len(y)
    for k in cut[1:-1]:
        i = k - off
        near = max(y[i - 6:i] + y[i + 1:i + 7])
        print("seam at %.1f s: step %.2f, beside it up to %.2f" % (k / FPS, y[i], near))
        if y[i] > near * 1.6 + 1.5:
            die("visible jump at %.1f s" % (k / FPS))
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", vid, "-vf", "fps=12/%d,scale=240:-1,tile=6x2" % c.seconds, "-frames:v", "1", os.path.join(c.out, "sheet.jpg")], check=True)
    print("video ok: %d s, sound %s dB, %.1f MB" % (c.seconds, m.group(1), os.path.getsize(vid) / 1e6))

main()
