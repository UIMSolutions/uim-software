#!/usr/bin/env python3
"""End-to-end test of the REST API against the built service (dub build first). Uses a temporary store."""
import base64, http.client, json, os, pathlib, shutil, socket, subprocess, sys, tempfile, time

backend = pathlib.Path(__file__).resolve().parent.parent
binary = backend / "build" / "uim-cve-platform-service"
store = tempfile.mkdtemp(prefix="cve-smoke-")
PASSWORD = "initial smoke password"
NEW = "a much better password"
with socket.socket() as s:
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
env = dict(os.environ, CVE_SERVER_PORT=str(port), CVE_STORAGE_PATH=store, CVE_AUTH_ADMINPASSWORD=PASSWORD,
           CVE_SEED_DEMODATA="true", CVE_LIMITS_LOGINSPERMINUTE="12")
count = 0


def call(method, path, body=None, token=None, cookie=None, raw=None, headers=None):
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=20)
    h = {"Content-Type": "application/json"} if method != "GET" else {}
    if token: h["Authorization"] = "Bearer " + token
    if cookie: h["Cookie"] = cookie
    h.update(headers or {})
    c.request(method, path if path.startswith("/") and not path.startswith("/~") else "/api/v1/" + path[2:],
              raw if raw is not None else json.dumps(body or {}) if method != "GET" else None, h)
    r = c.getresponse()
    data = r.read()
    try: data = json.loads(data)
    except ValueError: pass
    return r.status, data, r


def expect(what, actual, wanted):
    global count
    count += 1
    if actual != wanted:
        sys.exit(f"FAILED {what}: {actual!r}, expected {wanted!r}")


def cookie_of(response): return (response.getheader("Set-Cookie") or "").split(";")[0]


process = subprocess.Popen([binary], cwd=backend, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
try:
    for _ in range(100):
        try:
            if call("GET", "/~health")[0] == 200: break
        except OSError: time.sleep(0.1)

    # nothing without a valid token
    for path in ("vulnerabilities", "assets", "findings", "users", "audit", "overview", "auth/me"):
        expect("no token " + path, call("GET", "/~" + path)[0], 401)
    b64 = lambda o: base64.urlsafe_b64encode(json.dumps(o).encode()).decode().rstrip("=")
    forged = b64({"alg": "none"}) + "." + b64({"sub": "x", "exp": 9999999999}) + ".x"
    expect("alg none", call("GET", "/~users", token=forged)[0], 401)
    expect("garbage token", call("GET", "/~users", token="a.b.c")[0], 401)

    # sign-in: cookie flags, forced password change, localized errors
    s, d, r = call("POST", "/~auth/login", {"username": "admin", "password": "wrong"}, headers={"Accept-Language": "ja-JP"})
    expect("wrong password", (s, d["error"]["messageKey"]), (401, "errorCredentials"))
    expect("japanese message", "パスワード" in d["error"]["message"], True)
    s, d, r = call("POST", "/~auth/login", {"username": "admin", "password": PASSWORD})
    expect("login", s, 200)
    flags = r.getheader("Set-Cookie").lower()
    expect("cookie flags", all(f in flags for f in ("httponly", "samesite=strict", "path=/api/v1/auth")), True)
    expect("no hash or refresh token in body", sorted(d), ["accessToken", "expiresIn", "tokenType"])
    s, e, _ = call("GET", "/~users", token=d["accessToken"])
    expect("password change first", (s, e["error"]["messageKey"]), (403, "errorChangePassword"))
    s, d, r = call("POST", "/~auth/password", {"currentPassword": PASSWORD, "newPassword": NEW}, token=d["accessToken"])
    expect("change password", s, 200)
    admin, cookie = d["accessToken"], cookie_of(r)

    # refresh needs the cookie and a JSON content type (cross-site forms cannot send it)
    expect("refresh without cookie", call("POST", "/~auth/refresh")[0], 401)
    expect("refresh as form", call("POST", "/~auth/refresh", cookie=cookie, raw="a=b",
                                   headers={"Content-Type": "application/x-www-form-urlencoded"})[0], 400)
    s, d, r = call("POST", "/~auth/refresh", cookie=cookie)
    expect("refresh", s, 200)
    expect("rotated", cookie_of(r) not in ("", cookie), True)
    admin, cookie = d["accessToken"], cookie_of(r)

    # users and roles
    s, d, _ = call("POST", "/~users", {"username": "vic", "displayName": "Vic", "role": "Viewer", "language": "ja",
                                       "passwordHash": "x", "active": False}, token=admin)
    expect("create user", (s, d["user"]["active"], "passwordHash" in d["user"]), (201, True, False))
    s, l, _ = call("POST", "/~auth/login", {"username": "vic", "password": d["password"]})
    s, l, _ = call("POST", "/~auth/password", {"currentPassword": d["password"], "newPassword": NEW}, token=l["accessToken"])
    viewer = l["accessToken"]
    expect("viewer reads", call("GET", "/~vulnerabilities", token=viewer)[1]["count"], 3)
    for method, path in (("POST", "vulnerabilities"), ("POST", "assets"), ("GET", "users"), ("POST", "users"), ("GET", "audit")):
        expect(f"viewer {method} {path}", call(method, "/~" + path, token=viewer)[0], 403)

    # input: validation, mass assignment, malformed bodies, size
    s, d, _ = call("POST", "/~vulnerabilities", {"cveId": "x", "title": "", "reference": "javascript:1"}, token=admin)
    expect("field errors", (s, sorted(f["field"] for f in d["error"]["details"])), (400, ["cveId", "reference", "title"]))
    s, d, _ = call("POST", "/~vulnerabilities", {"cveId": "CVE-2025-12345", "title": "T", "severity": "critical",
                                                 "cvssVector": "CVSS:3.1/AV:N/AC:L/PR:N/UI:R/S:C/C:L/I:L/A:N"}, token=admin)
    expect("derived severity", (s, d["severity"], d["cvssScore"]), (201, "medium", 6.1))
    path = "/~vulnerabilities/" + d["id"]
    expect("stale version", call("PATCH", path, {"title": "U", "version": 0}, token=admin)[0], 409)
    expect("missing version", call("PATCH", path, {"title": "U"}, token=admin)[0], 400)
    expect("patch", call("PATCH", path, {"title": "U", "version": 1}, token=admin)[1]["title"], "U")
    expect("delete", call("DELETE", path, token=admin)[0], 204)
    expect("gone", call("GET", path, token=admin)[0], 404)
    expect("malformed json", call("POST", "/~assets", raw="{", token=admin)[0], 400)
    expect("wrong type", call("POST", "/~assets", {"name": 5}, token=admin)[0], 400)
    expect("json array", call("POST", "/~assets", raw="[]", token=admin)[0], 400)
    expect("bad paging", call("GET", "/~assets?top=-1", token=admin)[0], 400)
    try: status = call("POST", "/~assets", {"name": "x" * 400_000}, token=admin)[0]
    except OSError: status = 413
    expect("too large", status in (400, 413), True)

    # deactivation and sign-out work at once
    vic = [u for u in call("GET", "/~users", token=admin)[1]["items"] if u["username"] == "vic"][0]
    expect("deactivate", call("PATCH", "/~users/" + vic["id"], {"active": False, "version": vic["version"]}, token=admin)[0], 200)
    expect("deactivated", call("GET", "/~vulnerabilities", token=viewer)[0], 401)
    expect("audit", call("GET", "/~audit", token=admin)[1]["items"][0]["action"], "users.update")
    expect("logout", call("POST", "/~auth/logout", cookie=cookie)[0], 204)
    expect("signed out", call("GET", "/~users", token=admin)[0], 401)

    # headers, static files, API description
    s, d, r = call("GET", "/index.html")
    expect("frontend", (s, r.getheader("X-Content-Type-Options"), "frame-ancestors 'none'" in r.getheader("Content-Security-Policy")),
           (200, "nosniff", True))
    expect("app is revalidated", r.getheader("Cache-Control"), "no-cache")
    for path in ("/package.json", "/../backend/config/default.json", "/i18n/../../backend/config/default.json",
                 "/i18n/%2e%2e/%2e%2e/backend/config/default.json"):
        expect("hidden " + path, call("GET", path)[0] in (400, 404), True)
    expect("unknown route", call("GET", "/~nope")[0], 404)
    expect("openapi", call("GET", "/~openapi.json")[1]["openapi"], "3.1.0")

    # stored files are private; brute force is limited
    for f in pathlib.Path(store).iterdir(): expect("mode " + f.name, oct(f.stat().st_mode & 0o777), "0o600")
    statuses = [call("POST", "/~auth/login", {"username": "nobody", "password": "x"})[0] for _ in range(13)]
    expect("rate limit", statuses[-1], 429)
    print(f"{count} checks passed")
finally:
    process.terminate()
    process.wait()
    shutil.rmtree(store)
