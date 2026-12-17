#!/usr/bin/env python3
"""Serves build/web on http://localhost:8060 with caching disabled, so a browser refresh
always loads your latest export.

Usage:
    python3 tools/serve_web.py            # serve
    python3 tools/serve_web.py --export   # export first (needs `godot` on PATH or GODOT env var)
"""
import functools
import http.server
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WEB_DIR = os.path.join(ROOT, "build", "web")
PORT = 8060


class NoCacheHandler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {
        **http.server.SimpleHTTPRequestHandler.extensions_map,
        ".wasm": "application/wasm",
        ".pck": "application/octet-stream",
    }

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()


def export():
    godot = os.environ.get("GODOT", "godot")
    os.makedirs(WEB_DIR, exist_ok=True)
    cmd = [godot, "--headless", "--path", ROOT, "--export-release", "Web",
           os.path.join(WEB_DIR, "index.html")]
    print("Exporting:", " ".join(cmd))
    subprocess.run(cmd, check=True)


def main():
    if "--export" in sys.argv:
        export()
    if not os.path.exists(os.path.join(WEB_DIR, "index.html")):
        sys.exit("No build found. Run with --export or use Godot's Project > Export.")
    handler = functools.partial(NoCacheHandler, directory=WEB_DIR)
    with http.server.ThreadingHTTPServer(("", PORT), handler) as server:
        print("Serving %s at http://localhost:%d  (Ctrl+C to stop)" % (WEB_DIR, PORT))
        server.serve_forever()


if __name__ == "__main__":
    main()
