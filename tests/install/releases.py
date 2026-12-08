"""A stand-in for the releases page on GitHub, for testing install.sh and
install.ps1 against archives packaged as a release packages them.

    python3 tests/install/releases.py <folder> <port> <latest tag>
    python3 tests/install/releases.py --background <log> <folder> <port> <latest tag>

<folder> holds a folder for each tag, with its archives and their sums.
As on GitHub, /latest redirects to the latest release's page, /tag/<tag>
is that page, and /download/<tag>/<file> is one of its files.

With --background, it serves from a process of its own, which outlives the
step that starts it, on Windows too, and writes to <log>. It returns once
the stand-in serves, or fails with the log if it does not.
"""

import http.server
import os
import subprocess
import sys
import time

# What the stand-in writes to its log once it has its port.
SERVING = "Serving."


def background(log, args):
    """Starts the stand-in in a process of its own and waits until it serves."""
    if os.name == "nt":
        # Without a console, in a group of its own, and out of the job the
        # step runs in where the runner allows it, so that the step's end
        # does not end it.
        flags = subprocess.DETACHED_PROCESS | subprocess.CREATE_NEW_PROCESS_GROUP
        tries = [dict(creationflags=flags | subprocess.CREATE_BREAKAWAY_FROM_JOB), dict(creationflags=flags)]
    else:
        tries = [dict(start_new_session=True)]
    command = [sys.executable, os.path.abspath(__file__), *args]
    with open(log, "wb") as out:
        for i, options in enumerate(tries):
            try:
                child = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=out, stderr=out, **options)
                break
            except OSError:
                if i == len(tries) - 1:
                    raise
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        if child.poll() is not None:
            sys.exit(f"The stand-in stopped, with exit code {child.returncode}:\n" + read(log))
        if SERVING in read(log):
            print(f"The stand-in serves {args[0]} on port {args[1]}, as process {child.pid}.")
            return
        time.sleep(0.2)
    sys.exit("The stand-in did not start within 30 seconds:\n" + read(log))


def read(log):
    with open(log, encoding="utf-8", errors="replace") as f:
        return f.read()


if sys.argv[1:2] == ["--background"]:
    background(sys.argv[2], sys.argv[3:])
    sys.exit(0)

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


server = http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Releases)
print(SERVING, file=sys.stderr, flush=True)
server.serve_forever()
