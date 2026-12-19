#!/usr/bin/env python3
"""Serves build/bench (or build/web with --game) on port 8061 and saves the benchmark JSON the page POSTs to /result.

    python3 tools/serve_bench.py          # this computer only
    python3 tools/serve_bench.py --game   # the normal Web export instead of the benchmark
    python3 tools/serve_bench.py --lan IP # for other devices on the local network: https://IP:8061
Godot only starts in a secure context, and plain http counts only for localhost. So --lan serves https with a
self-signed certificate (made by openssl in build/bench_cert, not committed); the browser warns about it once.
Results go to build/bench_results/<time>.json. A separate port keeps browser saves apart from serve_web.py.
"""
import functools
import http.server
import json
import os
import ssl
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WEB_DIR = os.path.join(ROOT, "build", "web" if "--game" in sys.argv[1:] else "bench")
OUT_DIR = os.path.join(ROOT, "build", "bench_results")
PORT = 8061
MAX_BODY = 200_000


class Handler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {**http.server.SimpleHTTPRequestHandler.extensions_map,
                      ".wasm": "application/wasm", ".pck": "application/octet-stream"}

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def do_POST(self):
        size = int(self.headers.get("Content-Length") or 0)
        if self.path.rstrip("/").split("/")[-1] != "result" or not 0 < size <= MAX_BODY:
            self.send_error(400)
            return
        try:
            data = json.loads(self.rfile.read(size))
        except ValueError:
            self.send_error(400)
            return
        os.makedirs(OUT_DIR, exist_ok=True)
        path = os.path.join(OUT_DIR, time.strftime("%Y%m%d-%H%M%S") + ".json")
        with open(path, "w") as fh:
            json.dump(data, fh, indent=2)
        print("RESULT SAVED", path, flush=True)
        self.send_response(204)
        self.end_headers()


def certificate(ip):
    folder = os.path.join(ROOT, "build", "bench_cert")
    cert, key = os.path.join(folder, ip + ".crt"), os.path.join(folder, ip + ".key")
    if not (os.path.exists(cert) and os.path.exists(key)):
        os.makedirs(folder, mode=0o700, exist_ok=True)
        subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "14", "-subj",
                        "/CN=world-bench", "-addext", "subjectAltName=IP:" + ip, "-addext",
                        "extendedKeyUsage=serverAuth", "-keyout", key, "-out", cert], check=True, capture_output=True)
    return cert, key


class Server(http.server.ThreadingHTTPServer):
    """TLS handshake in each request's own thread, so one stalled client can't block the rest."""
    tls = None

    def finish_request(self, request, client_address):
        if self.tls:
            request.settimeout(60)
            request = self.tls.wrap_socket(request, server_side=True)
        super().finish_request(request, client_address)

    def handle_error(self, request, client_address):
        if not isinstance(sys.exc_info()[1], OSError):  # dropped connections and refused certificates are normal
            super().handle_error(request, client_address)


if __name__ == "__main__":
    lan = sys.argv[sys.argv.index("--lan") + 1] if "--lan" in sys.argv[1:] else ""
    host = lan or "127.0.0.1"
    with Server((host, PORT), functools.partial(Handler, directory=WEB_DIR)) as server:
        if lan:
            server.tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            server.tls.load_cert_chain(*certificate(lan))
        print("Serving %s at %s://%s:%d" % (WEB_DIR, "https" if lan else "http", host, PORT), flush=True)
        server.serve_forever()
