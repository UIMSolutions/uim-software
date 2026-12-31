"""Check shared package references and tracked DUB outputs without registry access."""
from pathlib import Path
import re
import subprocess

paths = subprocess.check_output(["git", "ls-files", "-z"]).decode().split("\0")
errors = []
for name in paths:
    if re.fullmatch(r"(?:(?:core|service)/)?libuim-[^/]+\.a|(?:[^/]+/)?[^/]+-test-(?:library|defaultTest|default)|[^/]+/uim-[^/]+-service", name):
        errors.append(f"{name}: tracked build output")
    if Path(name).name != "dub.sdl":
        continue
    manifest = Path(name)
    seen = set()
    for line in manifest.read_text(encoding="utf-8").splitlines():
        # Only top-level dependencies. Configurations can have their own sets.
        match = re.match(r'^dependency\s+"([^"]+)"', line)
        if not match:
            continue
        package = match[1]
        if package in seen:
            errors.append(f"{name}: duplicate dependency {package}")
        seen.add(package)
        if package == "uim-platform:core":
            errors.append(f"{name}: core is a standalone package")
        if package in ("core", "uim-platform:service"):
            target = "core" if package == "core" else "."
            path = re.search(r'\bpath\s*=\s*"([^"]+)"', line)
            if not path or (manifest.parent / path[1]).resolve() != Path(target).resolve():
                errors.append(f"{name}: incorrect path for {package}")

for name, declaration in [("core/dub.sdl", 'name "core"'),
                          ("dub.sdl", 'subPackage "service"'),
                          ("service/dub.sdl", 'name "service"')]:
    if declaration not in Path(name).read_text(encoding="utf-8").splitlines():
        errors.append(f"{name}: missing {declaration}")

if errors:
    raise SystemExit("\n".join(errors))
print("Shared package and build output checks passed.")
