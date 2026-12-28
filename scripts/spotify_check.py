#!/usr/bin/env python3
"""One-off check: sign in to Spotify with PKCE and read the playback state once.

Tokens stay in memory and are never printed or saved.
Usage: spotify_check.py CLIENT_ID
"""
import base64, hashlib, json, secrets, sys, threading, urllib.error, urllib.parse, urllib.request, webbrowser
from http.server import BaseHTTPRequestHandler, HTTPServer

PORT = 8765
REDIRECT = f"http://127.0.0.1:{PORT}/callback"
SCOPE = "user-read-playback-state user-read-currently-playing"

client_id = sys.argv[1]
verifier = secrets.token_urlsafe(64)
challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
state = secrets.token_urlsafe(16)
result = {}
done = threading.Event()


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        query = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
        if query.get("state", [""])[0] == state:
            result["code"] = query.get("code", [None])[0]
            result["error"] = query.get("error", [None])[0]
            done.set()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.end_headers()
        self.wfile.write("<h2>可以关闭这个页面，回到终端。</h2>".encode())

    def log_message(self, *args):
        pass


server = HTTPServer(("127.0.0.1", PORT), Handler)
threading.Thread(target=server.serve_forever, daemon=True).start()

auth_url = "https://accounts.spotify.com/authorize?" + urllib.parse.urlencode({
    "client_id": client_id, "response_type": "code", "redirect_uri": REDIRECT,
    "state": state, "scope": SCOPE, "code_challenge_method": "S256", "code_challenge": challenge,
})
print("  正在打开浏览器，请登录 Spotify 并点「同意」……")
webbrowser.open(auth_url)

if not done.wait(180):
    print("  ✗ 等了 3 分钟没有收到登录结果。")
    sys.exit(2)
if not result.get("code"):
    print(f"  ✗ 登录没有完成：{result.get('error')}")
    sys.exit(2)

try:
    body = urllib.parse.urlencode({
        "client_id": client_id, "grant_type": "authorization_code", "code": result["code"],
        "redirect_uri": REDIRECT, "code_verifier": verifier,
    }).encode()
    with urllib.request.urlopen(urllib.request.Request("https://accounts.spotify.com/api/token", data=body)) as resp:
        token = json.load(resp)["access_token"]
except urllib.error.HTTPError as err:
    print(f"  ✗ 换取令牌失败：HTTP {err.code} {err.read().decode(errors='replace')[:300]}")
    sys.exit(3)
print("  ✓ 登录成功。")

try:
    request = urllib.request.Request("https://api.spotify.com/v1/me/player", headers={"Authorization": f"Bearer {token}"})
    with urllib.request.urlopen(request) as resp:
        if resp.status == 204:
            print("  ✓ 播放状态接口可用。此刻没有设备在播放（这也算通过）。")
            sys.exit(0)
        data = json.load(resp)
        item = data.get("item") or {}
        artists = ", ".join(a.get("name", "") for a in item.get("artists", []))
        print("  ✓ 播放状态接口可用。")
        print(f"    曲目：{item.get('name')} – {artists}")
        print(f"    进度：{(data.get('progress_ms') or 0) / 1000:.1f} 秒 / {(item.get('duration_ms') or 0) / 1000:.1f} 秒")
        print(f"    正在播放：{'是' if data.get('is_playing') else '否'}")
except urllib.error.HTTPError as err:
    print(f"  ✗ 播放状态接口返回 HTTP {err.code}：{err.read().decode(errors='replace')[:300]}")
    sys.exit(4)
