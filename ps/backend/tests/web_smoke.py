#!/usr/bin/env python3
"""HTTP smoke test of the web interface (/ui) against a freshly started service with demo data. It changes the demo
data: run it once per start, and not on the same instance as smoke.sh.

  PS_STORAGE=memory PS_ADMIN_PASSWORD=Admin-Pass-2026 PS_DEMO_PASSWORD=Demo-Pass-2026 ./build/uim-ps-platform-service &
  BASE=http://localhost:8121 ADMIN_PW=Admin-Pass-2026 DEMO_PW=Demo-Pass-2026 tests/web_smoke.py
"""
import html
import http.cookiejar
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

BASE = os.environ.get("BASE", "http://localhost:8121")
ADMIN_PW = os.environ["ADMIN_PW"]
DEMO_PW = os.environ["DEMO_PW"]
failed = 0


def check(name, ok, detail=""):
    global failed
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else f"  {detail}"))
    failed += not ok


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


class Page:
    def __init__(self, response):
        self.status = response.status if hasattr(response, "status") else response.code
        self.headers = response.headers
        self.text = response.read().decode()
        self.location = response.headers.get("Location", "")

    def has(self, text):
        return text in html.unescape(self.text)

    def input(self, name):
        """Value of an input, select or textarea; None when the page has no such control."""
        for tag in re.findall(r"<input\b[^>]*>", self.text):
            if f'name="{name}"' in tag and 'type="radio"' not in tag:
                if 'type="checkbox"' in tag:
                    return "true" if re.search(r"\bchecked\b", tag) else ""
                m = re.search(r'value="([^"]*)"', tag)
                return html.unescape(m.group(1)) if m else ""
        m = re.search(rf'<select\b[^>]*name="{re.escape(name)}".*?</select>', self.text, re.S)
        if m:
            s = re.search(r'<option\b(?=[^>]*\bselected\b)[^>]*value="([^"]*)"', m.group(0))
            return html.unescape(s.group(1)) if s else ""
        m = re.search(rf'<textarea\b[^>]*name="{re.escape(name)}"[^>]*>(.*?)</textarea>', self.text, re.S)
        return html.unescape(m.group(1)) if m else None

    def options(self, name):
        m = re.search(rf'<select\b[^>]*name="{re.escape(name)}".*?</select>', self.text, re.S)
        return re.findall(r'<option\b[^>]*value="([^"]*)"', m.group(0)) if m else []

    def form(self):
        """What a browser would send for the object form."""
        names = set(re.findall(r'name="([^"]+)"', self.text)) - {"next", "language", "q"}
        values = {n: self.input(n) for n in names}
        return {n: v for n, v in values.items() if v is not None and not (v == "" and self.checkbox(n))}

    def checkbox(self, name):
        return any(f'name="{name}"' in t and 'type="checkbox"' in t for t in re.findall(r"<input\b[^>]*>", self.text))


class Browser:
    def __init__(self, language="en"):
        self.jar = http.cookiejar.CookieJar()
        self.opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(self.jar), NoRedirect)
        self.language = language

    def request(self, path, data=None, headers=None):
        body = urllib.parse.urlencode(data).encode() if data is not None else None
        r = urllib.request.Request(BASE + path, body, {"Accept-Language": self.language, **(headers or {})})
        try:
            return Page(self.opener.open(r, timeout=20))
        except urllib.error.HTTPError as e:
            return Page(e)

    get = request

    def post(self, path, data=None, page=None, headers=None):
        """Posts with the CSRF token of the session."""
        token = (page or self.get("/ui/settings")).input("_csrf")
        return self.request(path, {"_csrf": token, **(data or {})}, headers)

    def login(self, user, password=DEMO_PW, tenant="", path="/ui/login"):
        page = self.get(path)
        return self.request("/ui/login", {"_csrf": page.input("_csrf"), "next": page.input("next"), "tenant": tenant,
                                          "username": user, "password": password})

    def cookie(self):
        return next((c for c in self.jar if c.name == "ps.session"), None)


def signed_in(user, password=DEMO_PW, tenant=""):
    b = Browser()
    r = b.login(user, password, tenant)
    assert r.status == 302, (user, r.status)
    return b


def api(method, path, token=None, body=None):
    r = urllib.request.Request(BASE + "/api/v1/" + path, json.dumps(body).encode() if body is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + token} if token else {})},
                               method=method)
    with urllib.request.urlopen(r, timeout=20) as f:
        text = f.read()
        return json.loads(text) if text else None


def token(user, password=DEMO_PW):
    return api("POST", "auth/login", body={"username": user, "password": password})["access_token"]


# --- Sign-in and session ----------------------------------------------------------------------------------------
b = Browser()
r = b.get("/ui/projects?status=released")
check("sign-in needed", r.status == 302 and r.location == "/ui/login?next=%2Fui%2Fprojects%3Fstatus%3Dreleased", r.location)
r = b.get("/ui/projects", headers={"HX-Request": "true"})
check("htmx is sent to the sign-in page", r.headers.get("HX-Redirect") == "/ui/login" and not r.location)
page = b.get("/ui/login")
check("security headers", "script-src 'self'" in page.headers["Content-Security-Policy"] and page.headers["Cache-Control"] == "no-store")
check("no inline scripts", not re.search(r"<script(?![^>]*\bsrc=)|\son\w+=", page.text))
anonymous = b.cookie().value
check("sign-in without CSRF token", b.request("/ui/login", {"username": "planner", "password": DEMO_PW}).status == 403)
check("wrong password", b.login("planner", "wrong").status == 401)
r = b.login("planner", path="/ui/login?next=%2Fui%2Fcosts")
check("sign-in opens the page asked for", r.status == 302 and r.location == "/ui/costs", r.location)
check("new session id at sign-in", b.cookie().value != anonymous)
check("cookie attributes", b.cookie().has_nonstandard_attr("HttpOnly") and b.cookie().get_nonstandard_attr("SameSite") == "Strict")
check("token stays on the server", "eyJ" not in b.get("/ui/").text)
r = Browser().login("planner", path="/ui/login?next=%2F%2Fevil.example%2Fui%2F")
check("no open redirect", r.location == "/ui/", r.location)
r = Browser().get("/ui/projects", headers={"Sec-Fetch-Site": "cross-site"})
check("link from another site keeps the session", r.status == 200 and "Set-Cookie" not in r.headers and 'url=/ui/projects"' in r.text, r.text)
check("POST without CSRF token", b.request("/ui/settings", {"theme": "dark"}).status == 403)
check("CSRF token in a header", b.request("/ui/settings", {"theme": "dark"}, {"X-CSRF-Token": b.get("/ui/").input("_csrf")}).status == 302)
check("theme", 'data-bs-theme="dark"' in b.get("/ui/").text)

# --- Pages for every role ---------------------------------------------------------------------------------------
users = {u: signed_in(u) for u in ("viewer", "member", "planner", "manager")}
users["admin"] = signed_in("admin", ADMIN_PW)
SETS = ("projects", "wbs-elements", "network-activities", "milestones", "costs", "budgets")
PAGES = ["/ui/", "/ui/help", "/ui/search?q=hall", "/ui/notifications", "/ui/profile", "/ui/settings",
         "/ui/projects/PRJ-1001/structure", "/ui/projects/PRJ-1001/costs"] + ["/ui/" + s for s in SETS]
for user, browser in users.items():
    bad = [p for p in PAGES if browser.get(p).status != 200]
    check(f"pages for {user}", not bad, bad)
    may = user not in ("viewer", "member")
    got = {s: browser.get(f"/ui/{s}/new").status for s in SETS}
    check(f"create forms for {user}", all(v == (200 if may else 403) for v in got.values()), got)
    check(f"create button for {user}", ('href="/ui/projects/new"' in browser.get("/ui/projects").text) == may)
viewer, member, planner, manager = (users[u] for u in ("viewer", "member", "planner", "manager"))
check("unknown page", viewer.get("/ui/nowhere").status == 404 and viewer.get("/ui/nowhere/x").has("Not found"))
check("unknown object", viewer.get("/ui/projects/PRJ-0").status == 404)
check("static files", viewer.get("/ui/static/ps.css").status == 200 and viewer.get("/ui/static/ps.js").status == 200
      and viewer.get("/ui/static/x").status == 404)
help_of = lambda p: re.findall(r"<summary[^>]*>([^<]+)", viewer.get(p).text)
check("help for the page", help_of("/ui/costs") == ["Costs", "Working with lists"] and help_of("/ui/projects/PRJ-1001")[-1] == "Working with object pages", help_of("/ui/costs"))
raw = [p for p in PAGES for t in re.findall(r">\s*((?:ui|enum|field|entity|kpi|alerts|launchpad|roleName)\.[\w.-]+)", planner.get(p).text)]
check("no untranslated keys", not raw, raw)
check("viewer cannot post", viewer.post("/ui/projects/new", {"projectDefinition": "X", "name": "X"}).status == 403
      and viewer.post("/ui/projects/PRJ-1001", {"_was.name": "", "name": "X"}).status == 403
      and viewer.post("/ui/projects/PRJ-1001/delete").status == 403)
check("viewer sees text only", viewer.get("/ui/projects/PRJ-1001").input("name") is None)

# --- Lists --------------------------------------------------------------------------------------------------------
rows = viewer.get("/ui/projects?search=hall", headers={"HX-Request": "true"})
check("htmx gets the rows only", "<table" in rows.text and "<html" not in rows.text)
r = viewer.get("/ui/projects?budgetHealth=exceeded")
check("filter of a deep link", r.has("Budget Situation: Exceeded") and r.input("budgetHealth") == "exceeded")
r = viewer.get("/ui/costs?projectId=PRJ-1001&sort=actualCost&dir=desc")
check("filter shows the object", bool(re.search(r"Project: \S+ · ", html.unescape(r.text))) and 'aria-sort="descending"' in r.text)
check("odd parameters", viewer.get("/ui/projects?skip=x&sort=nope").status == 200 and viewer.get("/ui/projects?skip=9999").has("Showing 1–"))
check("markup in parameters is escaped", "<script>x" not in viewer.get("/ui/projects?search=%3Cscript%3Ex&name=%3Cscript%3Ex").text)

# --- Create, change, delete ---------------------------------------------------------------------------------------
r = planner.post("/ui/projects/new", {"projectDefinition": "", "name": "Web"})
check("invalid form keeps the entries", r.status == 400 and r.input("name") == "Web" and r.has("Enter a value."), r.status)
r = planner.post("/ui/projects/new", {"projectDefinition": "W-1", "name": "<b>Web</b>", "currency": "EUR", "budgetControlActive": "true"})
check("create", r.status == 302 and r.location.startswith("/ui/projects/PRJ-"), r.location)
project = r.location
page = planner.get(project)
check("message once, names escaped", page.has("Project created: W-1") and "<b>Web" not in page.text and not planner.get(project).has("Project created"))
check("planner may not release", page.input("status") is None)
check("manager may release or lock", manager.get(project).options("status") == ["created", "released", "locked"], manager.get(project).options("status"))
check("statuses are translated", '>Released</option>' in manager.get(project).text and '>released</option>' not in manager.get(project).text)
check("only decisions with the scope", planner.post(project, {"_was.status": "created", "status": "released"}).status == 403)
check("duplicate number", planner.post("/ui/projects/new", {"projectDefinition": "W-1", "name": "Again"}).status == 409)

mine, theirs = planner.get(project).form(), manager.get(project).form()
check("form of an unchanged object", planner.post(project, mine).location == project and planner.get(project).input("budgetControlActive") == "true")
planner.post(project, {**mine, "name": "Renamed"})
manager.post(project, {**theirs, "status": "released"})
page = planner.get(project)
check("parallel changes are both kept", page.input("name") == "Renamed" and page.has("Released") and page.input("budgetControlActive") == "true")
form = page.form()
del form["budgetControlActive"]
planner.post(project, form)
check("checkbox switched off", planner.get(project).input("budgetControlActive") == "")
r = planner.get(f"/ui/wbs-elements/new?projectId={project.rsplit('/', 1)[1]}")
check("prefilled form with defaults", r.input("projectId") == project.rsplit("/", 1)[1] and r.input("isPlanningElement") == "true")
r = planner.post("/ui/wbs-elements/new", {**r.form(), "wbsCode": "W-1.1", "name": "Part"})
check("create an element", r.status == 302, r.status)
check("used project is kept", planner.post(project + "/delete").location == project and planner.get(project).has("cannot be deleted"))
check("delete", planner.post(r.location + "/delete").location == "/ui/wbs-elements" and planner.get(r.location).status == 404)

# --- Project team, frozen projects, budgets -----------------------------------------------------------------------
page = member.get("/ui/network-activities/ACT-1004")
check("team member changes work only", page.input("actualWork") is not None and page.input("plannedWork") is None and page.input("projectId") is None)
r = member.post("/ui/network-activities/ACT-1004", {**page.form(), "actualWork": "541"})
check("team member confirms work", r.status == 302 and member.get("/ui/network-activities/ACT-1004").input("actualWork") == "541", r.status)
check("team member cannot plan", member.post("/ui/network-activities/ACT-1004", {"_was.plannedWork": "1", "plannedWork": "2"}).status == 403)
page = planner.get("/ui/wbs-elements/WBS-6001")
check("frozen project", page.input("name") is None and page.has("cannot be changed") and "delete-modal" not in page.text)
check("frozen project refuses changes", planner.post("/ui/wbs-elements/WBS-6001", {"_was.name": "", "name": "X"}).status == 409)
locked = api("GET", "ps/projects?status=locked", token("viewer"))["resources"][0]
expected = ["released" if locked["releasedAt"] else "created", "locked"]
check("unlock only", manager.get("/ui/projects/" + locked["id"]).options("status") == expected and planner.get("/ui/projects/" + locked["id"]).input("status") is None)
check("decided budget", planner.get("/ui/budgets/BDG-1001").input("originalBudget") is None and manager.get("/ui/budgets/BDG-1001").input("originalBudget") is not None)
check("project of another tenant", signed_in("planner", tenant="acme").get("/ui/projects/PRJ-1002").status == 404)

# --- Languages ----------------------------------------------------------------------------------------------------
de = Browser("de-DE,de;q=0.9")
check("language of the browser", de.get("/ui/login").has("Mandant") and 'lang="de"' in de.get("/ui/login").text)
b = Browser("de")
b.get("/ui/login?lang=en")
b.login("viewer")
check("choice before sign-in is kept", 'lang="en"' in b.get("/ui/projects").text)
r = viewer.post("/ui/settings", {"language": "de", "next": "/ui/projects?status=released"})
check("switch returns to the page", r.location == "/ui/projects?status=released", r.location)
page = viewer.get("/ui/projects/PRJ-1001/costs")
check("German page and numbers", 'lang="de"' in page.text and bool(re.search(r"\d\.\d{3},\d\d EUR", page.text)))
check("German dates", bool(re.search(r"\d\d\.\d\d\.20\d\d", viewer.get("/ui/projects").text)))
check("language is stored in the profile", api("GET", "auth/profile", token("viewer"))["language"] == "de")
page = signed_in("viewer").get("/ui/")
check("profile language at sign-in", 'lang="de"' in page.text)
check("lang parameter wins", 'lang="en"' in viewer.get("/ui/projects?lang=en").text and 'lang="de"' in viewer.get("/ui/projects?sap-language=DE").text)

# --- Notifications, profile, sign-out -----------------------------------------------------------------------------
page = member.get("/ui/notifications")
opened = re.search(r'action="(/ui/notifications/[^"]+/open)"', page.text)
r = member.post(opened.group(1)) if opened else None
check("open a notification", r is not None and r.status == 302 and r.location.startswith("/ui/projects/"), r and r.location)
member.post("/ui/notifications/dismiss-all")
check("dismiss all", member.get("/ui/notifications").has("No notifications"))
r = member.post("/ui/profile", {"displayName": "", "email": "nope", "language": ""})
check("invalid profile", r.status == 400 and r.input("email") == "nope" and r.text.count("invalid-feedback") == 2)
check("save profile", member.post("/ui/profile", {"displayName": "Örsted Team", "email": "t@example.com", "language": "en"}).status == 302
      and member.get("/ui/").has("Örsted Team"))
change = {"currentPassword": DEMO_PW, "newPassword": "Other-Pass-2026", "confirmPassword": "Other"}
check("password repeated wrongly", member.post("/ui/profile/password", change).status == 400)
r = member.post("/ui/profile/password", {**change, "newPassword": "short", "confirmPassword": "short"})
check("password policy", r.status == 400 and r.has("at least"))
check("wrong current password", member.post("/ui/profile/password", {**change, "currentPassword": "x", "confirmPassword": "Other-Pass-2026"}).status == 400)
check("change password", member.post("/ui/profile/password", {**change, "confirmPassword": "Other-Pass-2026"}).status == 302
      and Browser().login("member", "Other-Pass-2026").status == 302)
admin_token = token("admin", ADMIN_PW)
uid = next(u["id"] for u in api("GET", "iam/users", admin_token)["resources"] if u["username"] == "member")
api("PATCH", f"iam/users/{uid}", admin_token, {"active": False})
check("deactivated user loses access", member.get("/ui/projects").location.startswith("/ui/login"))
stale = planner.cookie().value
page = planner.get("/ui/")
check("sign out", planner.post("/ui/logout", page=page).location == "/ui/login" and planner.get("/ui/").status == 302)
r = Browser().get("/ui/", headers={"Cookie": "ps.session=" + stale})
check("old session is gone", r.status == 302)
check("REST API and Fiori app unchanged", Browser().get("/index.html").status == 200 and Browser().get("/api/v1/health").status == 200
      and Browser().get("/api/v1/ps/projects").status == 401)

print("WEB SMOKE TEST FAILED" if failed else "all web smoke checks passed")
sys.exit(1 if failed else 0)
