#!/usr/bin/env python3
"""Check that the server-rendered UIs ship all pinned assets, with no CDN references."""
import hashlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROJECTS = ["mm","eam","ewm","mes","siem","asset-performance","defense"]
BLOBS = {
  "tabler.min.css": "1f832077e09b6ed962624c20743a2d867605577f",
  "tabler.min.js": "b9831124dd7f305e586768be966b1e7fb76c0c6c",
  "htmx.min.js": "59937d712d905c314d0bbcd3c49cc8a15d0b6cdd",
  "tabler-icons.min.css": "360c679c329dcdcf409fa0a70cae0336ae4562d7",
  "tabler-icons.woff2": "a0dbff5aef071818ac733d8beb19d7ccad5e9c94",
  "LICENSE.tabler": "dd5cf8a5c0fa5305ba2b5b0e8da833e1cb6ebd26",
  "LICENSE.htmx": "d3061a372fda562b5a1d0a85bc56c67fc0d7d3fb",
  "LICENSE.tabler-icons": "974db1ac4bf441b79b9d7004206ce934f934d5e0"
}
for app in PROJECTS:
    backend = ROOT / app / "backend"
    for name, expected in BLOBS.items():
        data = (backend / "public" / "vendor" / name).read_bytes()
        assert hashlib.sha1(b"blob " + str(len(data)).encode() + b"\0" + data).hexdigest() == expected, (app, name)
    for template in (backend / "views").rglob("*.dt"):
        body = template.read_text(encoding="utf-8")
        assert not any(cdn in body for cdn in ("cdn.jsdelivr.net/npm/@tabler/", "cdn.jsdelivr.net/npm/htmx.org", "unpkg.com/htmx.org")), template
    assert (backend / "public/vendor/tabler-icons.woff2").read_bytes().startswith(b"wOF2")
    assert 'url("tabler-icons.woff2?' in (backend / "public/vendor/tabler-icons.min.css").read_text()
print(f"Verified offline assets in {len(PROJECTS)} applications")

# Both container recipe variants must copy the compile-time asset directory.
for app in PROJECTS:
    for recipe in ("Containerfile", "Dockerfile"):
        path = ROOT / app / recipe
        if path.exists():
            assert "COPY backend/public/ public/" in path.read_text(), path
            assert "COPY backend/public/vendor/LICENSE.*" in path.read_text(), path
    assert '"public"' in (ROOT / app / "backend/dub.sdl").read_text(), app
