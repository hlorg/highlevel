"""A stand-in for the releases page on GitHub, for testing install.sh and
install.ps1 against archives packaged as a release packages them.

    python3 tests/install/releases.py <folder> <port> <latest tag>

<folder> holds a folder for each tag, with its archives and their sums.
As on GitHub, /latest redirects to the latest release's page, /tag/<tag>
is that page, and /download/<tag>/<file> is one of its files.
"""

import http.server
import os
import sys

FOLDER, PORT, LATEST = sys.argv[1], int(sys.argv[2]), sys.argv[3]


class Releases(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.answer(body=True)

    def do_HEAD(self):
        self.answer(body=False)

    def answer(self, body):
        path = self.path.split("?")[0].strip("/").split("/")
        if path == ["latest"]:
            self.send_response(302)
            self.send_header("Location", f"http://{self.headers['Host']}/tag/{LATEST}")
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        if len(path) == 2 and path[0] == "tag" and os.path.isdir(os.path.join(FOLDER, path[1])):
            return self.send(b"The release " + path[1].encode() + b".\n", "text/plain", body)
        if len(path) == 3 and path[0] == "download" and ".." not in path:
            file = os.path.join(FOLDER, path[1], path[2])
            if os.path.isfile(file):
                with open(file, "rb") as f:
                    return self.send(f.read(), "application/octet-stream", body)
        self.send(b"Not Found\n", "text/plain", body, status=404)

    def send(self, content, kind, body, status=200):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        if body:
            self.wfile.write(content)


http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Releases).serve_forever()
