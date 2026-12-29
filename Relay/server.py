"""Single-workspace opaque storage. Run behind a TLS reverse proxy."""
import base64
import hmac
import os
import secrets
import sqlite3
from contextlib import closing
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

LIMIT = 64 * 1024 * 1024


class Handler(BaseHTTPRequestHandler):
    def setup(self):
        super().setup()
        self.connection.settimeout(60)

    def reply(self, status, tag=None, data=b""):
        self.send_response(status)
        self.send_header("Cache-Control", "private, no-store")
        if tag:
            self.send_header("ETag", tag)
        if status != 304:
            self.send_header("Content-Length", str(len(data)))
        self.send_header("Content-Type", "application/octet-stream")
        self.end_headers()
        if data:
            self.wfile.write(data)

    def authorized(self):
        if self.path != "/v1/workspace":
            self.reply(404)
            return False
        if not hmac.compare_digest(self.headers.get("Authorization", "").encode(), self.server.auth):
            self.reply(401)
            return False
        return True

    def do_GET(self):
        if not self.authorized():
            return
        with closing(sqlite3.connect(self.server.db)) as conn:
            conn.execute("BEGIN")
            row = conn.execute("SELECT tag FROM workspace WHERE id=1").fetchone()
            if not row:
                return self.reply(404)
            tag = row[0]
            if self.headers.get("If-None-Match") == tag:
                return self.reply(304, tag)
            data = conn.execute("SELECT content FROM workspace WHERE id=1").fetchone()[0]
        self.reply(200, tag, data)

    def do_PUT(self):
        if not self.authorized():
            return
        try:
            size = int(self.headers.get("Content-Length", ""))
        except ValueError:
            return self.reply(411)
        if not 28 <= size <= LIMIT or self.headers.get("Transfer-Encoding"):
            return self.reply(413)
        previous = self.headers.get("If-Match")
        create = self.headers.get("If-None-Match")
        if not ((previous and create is None) or (previous is None and create == "*")):
            return self.reply(428)
        data = self.rfile.read(size)
        if len(data) != size:
            return self.reply(400)
        tag = '"' + secrets.token_hex(16) + '"'
        with closing(sqlite3.connect(self.server.db, timeout=20)) as conn, conn:
            if previous is None:
                result = conn.execute("INSERT OR IGNORE INTO workspace VALUES (1,?,?)", (tag, data))
            else:
                result = conn.execute(
                    "UPDATE workspace SET tag=?, content=? WHERE id=1 AND tag=?",
                    (tag, data, previous),
                )
            changed = result.rowcount == 1
        if not changed:
            return self.reply(412)
        self.reply(204 if previous else 201, tag)


def server(address, db, password):
    if len(password) < 24:
        raise ValueError("Set RELAY_PASSWORD to a random secret of at least 24 characters")
    with closing(sqlite3.connect(db)) as conn:
        conn.execute("CREATE TABLE IF NOT EXISTS workspace "
                     "(id INTEGER PRIMARY KEY CHECK(id=1), tag TEXT NOT NULL, content BLOB NOT NULL)")
    http = ThreadingHTTPServer(address, Handler)
    http.db = db
    http.auth = b"Basic " + base64.b64encode(("sequel:" + password).encode())
    return http


if __name__ == "__main__":
    server((os.getenv("BIND", "127.0.0.1"), 8080),
           os.getenv("DB", "workspace.db"), os.environ["RELAY_PASSWORD"]).serve_forever()
