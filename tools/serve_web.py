"""Serve a Godot Web export with the MIME types browsers expect."""
from argparse import ArgumentParser
import errno
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


class GodotHandler(SimpleHTTPRequestHandler):
    extensions_map = {
        **SimpleHTTPRequestHandler.extensions_map,
        ".wasm": "application/wasm",
        ".pck": "application/octet-stream",
        ".js": "text/javascript",
        ".json": "application/json",
    }

    def end_headers(self):
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    def log_message(self, format, *args):
        print("[%s] %s" % (self.log_date_time_string(), format % args), flush=True)


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--root", required=True, help="Directory that contains index.html.")
    parser.add_argument("--bind", default="0.0.0.0", help="Listen address (default: 0.0.0.0).")
    parser.add_argument("--port", type=int, default=3000, help="Listen port (default: 3000).")
    args = parser.parse_args()
    if not 1 <= args.port <= 65535:
        parser.error("--port must be between 1 and 65535")

    root = Path(args.root).resolve()
    if not (root / "index.html").is_file():
        raise SystemExit(f"Missing {root / 'index.html'}")

    handler = partial(GodotHandler, directory=str(root))
    try:
        server = ThreadingHTTPServer((args.bind, args.port), handler)
    except OSError as error:
        if error.errno == errno.EADDRINUSE:
            raise SystemExit(f"Port {args.port} is already in use.") from error
        raise

    with server:
        print(f"Serving {root} on http://{args.bind}:{args.port}/", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
