import json
import sys
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit


SIGNED_QUERY = "token=a%2Fb%3D&mode=x%26y"
MEDIA = {"mp4": "/direct.mp4", "mkv": "/redirect", "hls": "/hls/index.m3u8", "dash": "/dash/index.mpd"}


class FixtureHandler(SimpleHTTPRequestHandler):
    extensions_map = {
        **SimpleHTTPRequestHandler.extensions_map,
        ".mpd": "application/dash+xml",
        ".m3u8": "application/vnd.apple.mpegurl",
        ".m4s": "video/iso.segment",
    }

    def do_GET(self):
        request = urlsplit(self.path)
        if request.path.startswith("/test-addon/stream/movie/"):
            name = request.path.rsplit("/", 1)[-1].removesuffix(".json")
            if name not in MEDIA or request.query != SIGNED_QUERY:
                self.send_error(403)
                return
            location = MEDIA[name] + ("?" + SIGNED_QUERY if name == "mkv" else "")
            data = json.dumps({"streams": [{"url": "http://127.0.0.1:18765" + location}]}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
        elif request.path == "/redirect":
            if request.query != SIGNED_QUERY:
                self.send_error(403)
                return
            self.send_response(302)
            self.send_header("Location", "/signed.mkv?" + SIGNED_QUERY)
            self.end_headers()
        elif request.path == "/signed.mkv" and request.query != SIGNED_QUERY:
            self.send_error(403)
        else:
            super().do_GET()


if __name__ == "__main__":
    server = ThreadingHTTPServer(("127.0.0.1", 18765), partial(FixtureHandler, directory=sys.argv[1]))
    server.serve_forever()