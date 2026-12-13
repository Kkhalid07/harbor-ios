import json
import os
import re
import sys
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit


SIGNED_QUERY = "token=a%2Fb%3D&mode=x%26y"
MEDIA = {"mp4": "/direct.mp4", "mkv": "/redirect", "hls": "/hls/index.m3u8", "dash": "/dash/index.mpd"}
TOKEN_PATTERN = re.compile(r"(token|auth|key|sig)=[^&\s]+", re.IGNORECASE)


class FixtureHandler(SimpleHTTPRequestHandler):
    extensions_map = {
        **SimpleHTTPRequestHandler.extensions_map,
        ".mpd": "application/dash+xml",
        ".m3u8": "application/vnd.apple.mpegurl",
        ".m4s": "video/iso.segment",
        ".ts": "video/mp2t",
        ".mkv": "video/x-matroska",
    }

    def log_message(self, format, *args):
        message = TOKEN_PATTERN.sub(r"\1=[REDACTED]", format % args)
        sys.stderr.write("%s - - [%s] %s\n" % (self.address_string(), self.log_date_time_string(), message))
        sys.stderr.flush()

    def do_HEAD(self):
        self._serve(send_body=False)

    def do_GET(self):
        self._serve(send_body=True)

    def _serve(self, send_body: bool):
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
            if send_body:
                self.wfile.write(data)
        elif request.path == "/redirect":
            if request.query != SIGNED_QUERY:
                self.send_error(403)
                return
            self.send_response(302)
            self.send_header("Location", "/signed.mkv?" + SIGNED_QUERY)
            self.send_header("Content-Length", "0")
            self.end_headers()
        elif request.path == "/signed.mkv" and request.query != SIGNED_QUERY:
            self.send_error(403)
        else:
            self._serve_file(send_body=send_body)

    def _serve_file(self, send_body: bool):
        path = self.translate_path(self.path)
        if os.path.isdir(path) or not os.path.isfile(path):
            if send_body:
                super().do_GET()
            else:
                super().do_HEAD()
            return

        file_size = os.path.getsize(path)
        content_type = self.guess_type(path)
        range_header = self.headers.get("Range")
        if not range_header:
            self.send_response(200)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(file_size))
            self.send_header("Accept-Ranges", "bytes")
            self.end_headers()
            if send_body:
                with open(path, "rb") as handle:
                    self.copyfile(handle, self.wfile)
            return

        byte_range = self._parse_range(range_header, file_size)
        if byte_range is None:
            self.send_response(416)
            self.send_header("Content-Range", f"bytes */{file_size}")
            self.end_headers()
            return

        start, end = byte_range
        length = end - start + 1
        self.send_response(206)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Range", f"bytes {start}-{end}/{file_size}")
        self.send_header("Content-Length", str(length))
        self.send_header("Accept-Ranges", "bytes")
        self.end_headers()
        if send_body:
            with open(path, "rb") as handle:
                handle.seek(start)
                remaining = length
                while remaining > 0:
                    chunk = handle.read(min(65536, remaining))
                    if not chunk:
                        break
                    self.wfile.write(chunk)
                    remaining -= len(chunk)

    @staticmethod
    def _parse_range(header: str, file_size: int):
        if file_size <= 0 or not header.startswith("bytes="):
            return None
        spec = header[6:].split(",", 1)[0].strip()
        if "-" not in spec:
            return None
        start_text, end_text = spec.split("-", 1)
        if not start_text:
            try:
                suffix = int(end_text)
            except ValueError:
                return None
            if suffix <= 0:
                return None
            start = max(file_size - suffix, 0)
            return start, file_size - 1
        try:
            start = int(start_text)
            end = int(end_text) if end_text else file_size - 1
        except ValueError:
            return None
        if start < 0 or start >= file_size or end < start:
            return None
        return start, min(end, file_size - 1)


if __name__ == "__main__":
    server = ThreadingHTTPServer(("127.0.0.1", 18765), partial(FixtureHandler, directory=sys.argv[1]))
    server.serve_forever()