import os
from pathlib import Path
import secrets
import sqlite3
import ssl
import subprocess
import sys
import tempfile
import threading

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'Relay'))
from server import server

with tempfile.TemporaryDirectory() as temp:
    password = secrets.token_hex(24)
    database = temp + '/relay.db'
    http = server(('127.0.0.1', 0), database, password)
    cert, key = temp + '/cert.pem', temp + '/key.private'
    subprocess.run(['openssl', 'req', '-x509', '-newkey', 'rsa:2048', '-nodes',
                    '-subj', '/CN=127.0.0.1', '-addext', 'subjectAltName=IP:127.0.0.1',
                    '-days', '1', '-out', cert, '-keyout', key], check=True, stderr=subprocess.DEVNULL)
    subprocess.run(["openssl", "rehash", temp], check=True)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(cert, key)
    http.socket = ctx.wrap_socket(http.socket, server_side=True)
    threading.Thread(target=http.serve_forever, daemon=True).start()
    url = f'https://127.0.0.1:{http.server_port}/v1/workspace'
    subprocess.run(["bwrap", "--ro-bind", "/", "/", "--dev", "/dev", "--bind", temp, temp, "--setenv", "TMPDIR", temp, "--ro-bind", cert, "/etc/ssl/certs/ca-certificates.crt", sys.argv[1], url], check=True, timeout=45,
                   env=dict(os.environ, RELAY_PASSWORD=password, SSL_CERT_FILE=cert, SSL_CERT_DIR=temp))
    data = sqlite3.connect(database).execute('SELECT content FROM workspace').fetchone()[0]
    assert b'private test payload' not in data
