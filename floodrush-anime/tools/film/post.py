#!/usr/bin/env python3
"""Uploads a film to YouTube through Composio.  post.py INFO_JSON VIDEO_LINK [--check]

COMPOSIO_API_KEY   the consumer API key (Composio dashboard, AI Clients)
YOUTUBE_ACCOUNT    id of the connected YouTube account in Composio
PRIVACY            public (default), unlisted or private
--check only tests the key and the connection: nothing is posted.
Only a refusal that names the daily YouTube limit is tried again. After any unclear answer it stops, so nothing is posted twice."""
import json, os, re, sys, time, urllib.error, urllib.request
URL = "https://connect.composio.dev/mcp"
KEY = os.environ.get("COMPOSIO_API_KEY", "").strip()
ACC = os.environ.get("YOUTUBE_ACCOUNT", "")
sid = None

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
            sys.exit("FAILED: Composio did not accept the key (%d). It must be the consumer API key from AI Clients in the Composio dashboard." % e.code)
        sys.exit("FAILED: Composio answered %d" % e.code)
    sid = r.headers.get("mcp-session-id") or sid
    t = r.read().decode()
    if note or not t.strip():
        return None
    if "text/event-stream" in r.headers.get("content-type", ""):
        t = [l[5:] for l in t.splitlines() if l.startswith("data:")][-1]
    d = json.loads(t)
    if "error" in d:
        sys.exit("FAILED: " + json.dumps(d["error"])[:400])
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
        sys.exit("FAILED: unclear answer from Composio, check the channel before trying again: " + t[-600:])
    return json.loads(bytes.fromhex(m.group(1)).decode())

TELL = "\nimport json\nprint('@@'+json.dumps(out,default=str).encode().hex()+'@@')"

def main():
    if not KEY:
        sys.exit("FAILED: the secret COMPOSIO_API_KEY is missing")
    rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "daily-film", "version": "1.0"}})
    rpc("notifications/initialized", note=True)
    if "--check" in sys.argv:
        print("connection:", json.dumps(run("r,e=run_composio_tool('YOUTUBE_LIST_CHANNELS',{'mine':True,'part':'snippet'},account=%r)\nout=[r,e]" % ACC + TELL))[:900])
        return
    info, link = json.load(open(sys.argv[1])), sys.argv[2]
    for turn in range(4): # only copies the film to Composio, nothing is posted yet: safe to repeat
        up = run("import subprocess,os\nsubprocess.run(['curl','-fsSL','-o','/tmp/film.mp4',%r],check=True)\nr,e=upload_local_file('/tmp/film.mp4')\nout=[os.path.getsize('/tmp/film.mp4'),(r or {}).get('s3key'),e]" % link + TELL, safe=True)
        if up and up[1]:
            break
        time.sleep(45)
    if not up or not up[1]:
        sys.exit("FAILED: the film did not reach Composio, nothing was posted: %s" % (up and up[2]))
    print("film at Composio, %.1f MB" % (up[0] / 1e6), flush=True)
    a = dict(title=info["title"], description=info["description"], tags=info["tags"], categoryId="20", privacyStatus=os.environ.get("PRIVACY") or "public",
        videoFile=dict(name="flood-rush-day-%d.mp4" % info["day"], mimetype="video/mp4", s3key=up[1]))
    for turn in range(7):
        r, e = run("import json\nr,e=run_composio_tool('YOUTUBE_MULTIPART_UPLOAD_VIDEO',json.loads(%r),account=%r)\nout=[r,e]" % (json.dumps(a), ACC) + TELL)
        t = json.dumps([r, e])
        m = re.search(r'"(?:id|videoId|video_id)": "([\w-]{11})"', t)
        if m and not e:
            c = re.search(r'"channelTitle": "([^"]*)"', t)
            print("POSTED https://youtu.be/%s on %s" % (m.group(1), c.group(1) if c else "the connected channel"))
            return
        if not re.search(r"quotaExceeded|uploadLimitExceeded|exceeded your|Quota exceeded for|RESOURCE_EXHAUSTED", t):
            sys.exit("FAILED: " + t[:1200])
        print("YouTube's daily limit at Composio is used up, next try in 30 minutes", flush=True)
        if turn < 6:
            time.sleep(1800)
    sys.exit("FAILED: YouTube's daily limit stayed used up for three hours; nothing was posted")

main()
