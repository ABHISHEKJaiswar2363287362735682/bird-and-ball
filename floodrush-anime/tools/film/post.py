#!/usr/bin/env python3
"""Uploads a film to YouTube through Composio.  post.py INFO_JSON VIDEO_LINK [--check]

COMPOSIO_API_KEY   the consumer API key (Composio dashboard, AI Clients)
YOUTUBE_ACCOUNT    id of the connected YouTube account in Composio
UPLOAD_POST_KEY    optional: API key of upload-post.com, the second way when Composio has clearly not posted the film
CHANNEL            name of the channel the second way must be connected to
PRIVACY            public (default), unlisted or private
--check only tests the key and the connection: nothing is posted.
CHANNEL_ID         id of that channel: its public list of new videos shows whether the film is online
A refusal that names the daily YouTube limit is tried again. When Composio loses its own answer ("payload is too large"), the film is tried again
only after the channel's public list has not shown it for 25 minutes. After any other unclear answer it stops, so nothing is posted twice."""
import calendar, html, json, os, re, sys, time, urllib.error, urllib.request
URL = "https://connect.composio.dev/mcp"
KEY = os.environ.get("COMPOSIO_API_KEY", "").strip()
ACC = os.environ.get("YOUTUBE_ACCOUNT", "")
sid = None
sent = False # from here on an unclear answer could mean that the film is online

class NotPosted(Exception):
    """certain: nothing went to YouTube"""

def stop(why):
    """gives up on Composio: for good when the film may be online, else the second way gets its turn"""
    if sent:
        sys.exit("FAILED: " + why)
    raise NotPosted(why)

def online(title):
    """link of a public film with this title from the last 20 hours, "" when the channel has none, None when the list cannot be read"""
    try:
        u = "https://www.youtube.com/feeds/videos.xml?channel_id=%s&t=%d" % (os.environ["CHANNEL_ID"], time.time())
        t = urllib.request.urlopen(urllib.request.Request(u, headers={"user-agent": "daily-film/1.0"}), timeout=60).read().decode()
    except (OSError, KeyError, ValueError):
        return None
    if "<feed" not in t:
        return None
    for e in t.split("<entry>")[1:]:
        q = [re.search(x, e, re.S) for x in (r"<yt:videoId>(.*?)<", r"<title>(.*?)</title>", r"<published>([\dT:-]{19})")]
        if all(q) and html.unescape(q[1].group(1)).strip() == title.strip() and time.time() - calendar.timegm(time.strptime(q[2].group(1), "%Y-%m-%dT%H:%M:%S")) < 72000:
            return "https://youtu.be/" + q[0].group(1)
    return ""

def appeared(title):
    """after a lost answer: looks for the film for 25 minutes; the last clear look counts"""
    see = None
    for turn in range(26):
        see = online(title)
        if see:
            break
        time.sleep(60)
    return see

def rpc(method, params=None, note=False):
    global sid
    b = {"jsonrpc": "2.0", "method": method, "params": params or {}}
    if not note:
        b["id"] = 1
    h = {"content-type": "application/json", "accept": "application/json, text/event-stream", "x-consumer-api-key": KEY, "user-agent": "daily-film/1.0"}
    if sid:
        h["mcp-session-id"] = sid
    try:
        r = urllib.request.urlopen(urllib.request.Request(URL, json.dumps(b).encode(), h), timeout=300)
    except urllib.error.HTTPError as e:
        if e.code in (401, 403):
            stop("Composio did not accept the key (%d). It must be the consumer API key from AI Clients in the Composio dashboard." % e.code)
        stop("Composio answered %d" % e.code)
    except OSError as e:
        stop("no connection to Composio: %s" % e)
    sid = r.headers.get("mcp-session-id") or sid
    t = r.read().decode()
    if note or not t.strip():
        return None
    if "text/event-stream" in r.headers.get("content-type", ""):
        t = [l[5:] for l in t.splitlines() if l.startswith("data:")][-1]
    d = json.loads(t)
    if "error" in d:
        stop(json.dumps(d["error"])[:400])
    return d["result"]

def run(code, safe=False):
    """runs Python in the user's Composio workbench and gives back what it reported; safe: None instead of stopping when the answer is unclear"""
    r = rpc("tools/call", {"name": "COMPOSIO_REMOTE_WORKBENCH", "arguments": {"code_to_execute": code}})
    t = "".join(c.get("text", "") for c in r.get("content", []))
    try:
        t = json.loads(t)["data"]["stdout"]
    except (ValueError, KeyError, TypeError):
        pass
    m = re.search(r"@@(.*?)@@", t, re.S)
    if not m and safe:
        print("unclear answer from Composio: %r" % t[-600:], flush=True)
        return None
    if not m:
        stop("unclear answer from Composio, check the channel before trying again: " + t[-600:])
    return json.loads(bytes.fromhex(m.group(1)).decode())

TELL = "\nimport json\nprint('@@'+json.dumps(out,default=str).encode().hex()+'@@')"

# ---- the second way: upload-post.com
UP = "https://api.upload-post.com/api/"

def up_call(path, body=None, key=""):
    h = {"authorization": "Apikey " + os.environ["UPLOAD_POST_KEY"].strip(), "content-type": "application/json", "user-agent": "daily-film/1.0"}
    if key:
        h["idempotency-key"] = key
    try:
        r = urllib.request.urlopen(urllib.request.Request(UP + path, json.dumps(body).encode() if body else None, h), timeout=120)
        return r.status, json.loads(r.read().decode() or "{}")
    except urllib.error.HTTPError as e:
        t = e.read().decode(errors="replace")
        try:
            return e.code, json.loads(t)
        except ValueError:
            return e.code, {"message": t[:300]}
    except (OSError, ValueError) as e:
        return 0, {"message": str(e)}

def up_profile():
    """the profile that holds the right channel, never another one"""
    c, d = up_call("uploadposts/users")
    if c != 200:
        raise NotPosted("Upload-Post did not accept the key or did not answer (%d)" % c)
    want = re.sub(r"\W", "", os.environ.get("CHANNEL", "")).lower()
    for p in d.get("profiles", []):
        y = (p.get("social_accounts") or {}).get("youtube")
        if isinstance(y, dict) and want and want in [re.sub(r"\W", "", str(y.get(k) or "")).lower() for k in ("display_name", "handle")]:
            if y.get("reauth_required"):
                raise NotPosted("Upload-Post lost its access to the channel: connect YouTube there again")
            return p["username"]
    raise NotPosted("no profile at Upload-Post is connected to the YouTube channel %s" % os.environ.get("CHANNEL"))

def up_post(info, link):
    who = up_profile()
    me = "flood-rush-day-%d-%s-%s" % (info["day"], os.environ.get("GITHUB_RUN_ID", "0"), os.environ.get("GITHUB_RUN_ATTEMPT", "1"))
    c, d = up_call("upload", {"user": who, "platform": ["youtube"], "video": link, "title": info["title"], "description": info["description"], "tags": info["tags"], "categoryId": "20",
        "privacyStatus": os.environ.get("PRIVACY") or "public", "async_upload": True, "request_id": me}, me)
    if 400 <= c < 500 and c not in (408, 409):
        raise NotPosted("Upload-Post refused (%d): %s" % (c, json.dumps(d)[:400]))
    me = d.get("request_id") or me
    print("film handed to Upload-Post (%d)" % c, flush=True)
    for turn in range(80):
        time.sleep(30)
        c, d = up_call("uploadposts/status?request_id=" + me)
        L = [q for q in d.get("results") or [] if isinstance(q, dict) and q.get("platform") == "youtube"] if c == 200 else []
        if not L:
            continue
        q = L[0]
        if q.get("retry_at"):
            print("POSTED later: Upload-Post sends it to YouTube at %s" % q["retry_at"])
            return
        link_ = q.get("post_url") or q.get("url")
        if q.get("success") and link_:
            print("POSTED %s on %s, through Upload-Post" % (link_, os.environ.get("CHANNEL")))
            return
        if q.get("skipped") or q.get("error_code") in ("youtube_free_plan_limit", "youtube_project_daily_upload_limit", "youtube_channel_daily_limit", "youtube_api_quota_exceeded"):
            raise NotPosted("Upload-Post: " + json.dumps(q)[:500])
        if d.get("status") in ("completed", "failed"):
            sys.exit("FAILED: unclear end at Upload-Post, check the channel before trying again: " + json.dumps(q)[:600])
    sys.exit("FAILED: no result from Upload-Post after 40 minutes, check the channel before trying again")

def second(info, link, why):
    """True when Upload-Post took the film"""
    print("Composio has not posted: %s" % why, flush=True)
    if not os.environ.get("UPLOAD_POST_KEY", "").strip():
        return False
    try:
        up_post(info, link)
        return True
    except NotPosted as e:
        print("second way: %s" % e, flush=True)
        return False

def main():
    if "--check" in sys.argv and os.environ.get("UPLOAD_POST_KEY", "").strip():
        try:
            u = up_call("uploadposts/me")[1]
            print("Upload-Post: plan %s, uploads left %s, profile with the channel: %s" % (u.get("plan"), (u.get("api_usage") or {}).get("remaining"), bool(up_profile())))
        except NotPosted as e:
            print("Upload-Post:", e)
    try:
        composio()
    except NotPosted as e:
        if "--check" in sys.argv or not second(json.load(open(sys.argv[1])), sys.argv[2], e):
            sys.exit("FAILED: nothing was posted: %s" % e)

def composio():
    global sent
    if not KEY:
        stop("the secret COMPOSIO_API_KEY is missing")
    rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "daily-film", "version": "1.0"}})
    rpc("notifications/initialized", note=True)
    if "--check" in sys.argv:
        print("connection:", json.dumps(run("r,e=run_composio_tool('YOUTUBE_LIST_CHANNELS',{'mine':True,'part':'snippet'},account=%r)\nout=[r,e]" % ACC + TELL))[:900])
        return
    info, link = json.load(open(sys.argv[1])), sys.argv[2]
    public = (os.environ.get("PRIVACY") or "public") == "public"
    see = online(info["title"]) if public else ""
    if see:
        print("POSTED %s on %s, found online already" % (see, os.environ.get("CHANNEL")))
        return
    for turn in range(4): # only copies the film to Composio, nothing is posted yet: safe to repeat
        up = run("import subprocess,os\nsubprocess.run(['curl','-fsSL','-o','/tmp/film.mp4',%r],check=True)\nr,e=upload_local_file('/tmp/film.mp4')\nout=[os.path.getsize('/tmp/film.mp4'),(r or {}).get('s3key'),e]" % link + TELL, safe=True)
        if up and up[1]:
            break
        time.sleep(45)
    if not up or not up[1]:
        stop("the film did not reach Composio: %s" % (up and up[2]))
    print("film at Composio, %.1f MB" % (up[0] / 1e6), flush=True)
    a = dict(title=info["title"], description=info["description"], tags=info["tags"], categoryId="20", privacyStatus=os.environ.get("PRIVACY") or "public")
    film = dict(name="flood-rush-day-%d.mp4" % info["day"], mimetype="video/mp4", s3key=up[1])
    ways = [("YOUTUBE_MULTIPART_UPLOAD_VIDEO", "videoFile"), ("YOUTUBE_UPLOAD_VIDEO", "videoFilePath")] # two uploads Composio has, a lost answer changes to the other one
    full = lost = 0
    while True:
        tool, field = ways[lost % 2]
        sent = True
        r, e = run("import json\nr,e=run_composio_tool(%r,json.loads(%r),account=%r)\nout=[r,e]" % (tool, json.dumps(dict(a, **{field: film})), ACC) + TELL)
        t = json.dumps([r, e])
        m = re.search(r'"(?:id|videoId|video_id)": "([\w-]{11})"', t)
        if m and not e:
            c = re.search(r'"channelTitle": "([^"]*)"', t)
            print("POSTED https://youtu.be/%s on %s" % (m.group(1), c.group(1) if c else "the connected channel"))
            return
        if "PayloadTooLarge" in t and public:
            print("Composio lost its answer (%s), looking for the film on the channel" % tool, flush=True)
            see = appeared(info["title"])
            if see:
                print("POSTED %s on %s, found online" % (see, os.environ.get("CHANNEL")))
                return
            if see is None:
                sys.exit("FAILED: Composio lost its answer and the channel's list cannot be read, check the channel before trying again")
            sent = False
            lost += 1
            if lost == 4:
                stop("Composio lost its answer four times and the film never appeared on the channel")
            print("not on the channel after 25 minutes: next try", flush=True)
            continue
        if not re.search(r"quotaExceeded|uploadLimitExceeded|exceeded your|Quota exceeded for|RESOURCE_EXHAUSTED", t):
            sys.exit("FAILED: " + t[:1200])
        sent = False # refused for certain
        full += 1
        if full == 2 and second(info, link, "YouTube's daily limit there is used up"):
            return
        if full == 7:
            sys.exit("FAILED: YouTube's daily limit stayed used up for three hours; nothing was posted")
        print("YouTube's daily limit at Composio is used up, next try in 30 minutes", flush=True)
        time.sleep(1800)

main()
