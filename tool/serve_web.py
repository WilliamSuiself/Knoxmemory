#!/usr/bin/env python3
"""Serve build/web and proxy /api/* and /v1/* to api.knox.chat (browsers are blocked by CORS otherwise).

Usage: python3 tool/serve_web.py [port]   (default 8080, listens on all interfaces)
"""
import os
import sys
import urllib.error
import urllib.request
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

UPSTREAM = "https://api.knox.chat"
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build", "web")
FORWARD = ("authorization", "content-type", "accept")


class Handler(SimpleHTTPRequestHandler):
    def _proxy(self):
        n = int(self.headers.get("content-length") or 0)
        body = self.rfile.read(n) if n else None
        req = urllib.request.Request(UPSTREAM + self.path, data=body, method=self.command)
        for h in FORWARD:
            if self.headers.get(h):
                req.add_header(h, self.headers[h])
        try:
            r = urllib.request.urlopen(req, timeout=120)
            status, ctype, data = r.status, r.headers.get("content-type", "application/json"), r.read()
        except urllib.error.HTTPError as e:
            status, ctype, data = e.code, e.headers.get("content-type", "application/json"), e.read()
        except Exception as e:
            status, ctype = 502, "application/json"
            data = ('{"error":{"message":"Proxy could not reach api.knox.chat: %s"}}' % str(e).replace('"', "'")).encode()
        self.send_response(status)
        self.send_header("content-type", ctype)
        self.send_header("content-length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def _route(self):
        return self.path.startswith(("/api/", "/v1/"))

    def do_GET(self):
        self._proxy() if self._route() else super().do_GET()

    def do_POST(self):
        self._proxy()

    do_PUT = do_DELETE = do_PATCH = do_POST


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8080
    print(f"Bern web: http://localhost:{port}  (also reachable on your LAN)")
    srv = ThreadingHTTPServer(("0.0.0.0", port), partial(Handler, directory=ROOT))
    srv.daemon_threads = True
    srv.serve_forever()
