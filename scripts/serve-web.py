#!/usr/bin/env python3
"""Serve app/build/web with the COOP/COEP headers Flutter Wasm threads need.

Usage (after `cd app && flutter build web --wasm --release`):

    python3 scripts/serve-web.py
    python3 scripts/serve-web.py --dir app/build/web --port 4173

This is a local preview helper. Production should set the same headers on
Nginx, Caddy, or another static host. The SyncNotes server process does not
embed this site.
"""
from __future__ import annotations

import argparse
import functools
import http.server
import os
import sys
from pathlib import Path

HEADERS = {
    "Cross-Origin-Opener-Policy": "same-origin",
    "Cross-Origin-Embedder-Policy": "credentialless",
    "Cross-Origin-Resource-Policy": "same-origin",
}

EXTRA_TYPES = {
    ".wasm": "application/wasm",
    ".mjs": "text/javascript",
}


class Handler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self) -> None:
        for key, value in HEADERS.items():
            self.send_header(key, value)
        super().end_headers()

    def guess_type(self, path):
        ext = os.path.splitext(path)[1].lower()
        if ext in EXTRA_TYPES:
            return EXTRA_TYPES[ext]
        return super().guess_type(path)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dir", default="app/build/web", help="directory to serve")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=4173)
    args = parser.parse_args()
    root = Path(args.dir).resolve()
    if not root.is_dir():
        print(f"directory not found: {root}\nBuild first: cd app && flutter build web --wasm --release", file=sys.stderr)
        return 1
    handler = functools.partial(Handler, directory=str(root))
    with http.server.ThreadingHTTPServer((args.host, args.port), handler) as httpd:
        print(f"Serving {root} at http://{args.host}:{args.port}/")
        print("COOP: same-origin; COEP: credentialless (Wasm threads / SharedArrayBuffer)")
        print("This target is a solid 60fps. Do not claim 120fps on the web.")
        try:
            httpd.serve_forever()
        except KeyboardInterrupt:
            print("\nstopped")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
