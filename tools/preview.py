"""Serve only the exported Web build on a fixed port."""
from argparse import ArgumentParser
import errno
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import webbrowser


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--bind", default="127.0.0.1", help="Listen address (default: 127.0.0.1).")
    parser.add_argument("--port", type=int, default=3000, help="Listen port (default: 3000).")
    parser.add_argument("--no-open", action="store_true", help="Skip opening a local browser.")
    args = parser.parse_args()
    if not 1 <= args.port <= 65535:
        parser.error("--port must be between 1 and 65535")

    root = Path(__file__).resolve().parents[1] / "build" / "web"
    if not (root / "index.html").is_file():
        raise SystemExit("Export the Web preset first.")
    handler = partial(SimpleHTTPRequestHandler, directory=str(root))
    try:
        server = ThreadingHTTPServer((args.bind, args.port), handler)
    except OSError as error:
        if error.errno == errno.EADDRINUSE:
            raise SystemExit(f"Port {args.port} is already in use. Close the previous preview or specify --port.") from error
        raise

    with server:
        browser_host = "127.0.0.1" if args.bind == "0.0.0.0" else args.bind
        url = f"http://{browser_host}:{args.port}/"
        print(f"Preview: {url}  (Ctrl+C to stop)", flush=True)
        if not args.no_open:
            webbrowser.open(url)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
