#!/usr/bin/env python3
"""Consistency of all languages: python3 backend/tests/check_i18n.py (exit code 1 on findings).

- languages.d, frontend/languages.js, manifest.json and the bundle files list the same languages
- every bundle has the keys of the English one; help bodies may exist in English and German only
- placeholders match; no ASCII apostrophe in texts with placeholders (MessageFormat would swallow it)
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FRONTEND = ROOT / "frontend"
MESSAGES = ROOT / "backend/data/i18n"
findings = []


def read(path):
    texts = {}
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip() or line[0] in "#!":
            continue
        key, separator, value = line.partition("=")
        if not separator:
            findings.append(f"{path.name}:{number}: no key=value")
            continue
        key = key.strip()
        if key in texts:
            findings.append(f"{path.name}:{number}: duplicate key {key}")
        texts[key] = re.sub(r"\\u([0-9a-fA-F]{4})", lambda m: chr(int(m[1], 16)), value.strip())
    return texts


def placeholders(text):
    return set(re.findall(r"\{(\d+)\}", text))


def compare(folder, stem, languages, optional):
    reference = read(folder / f"{stem}.properties")
    files = {p.stem[len(stem) + 1:] for p in folder.glob(f"{stem}_*.properties")}
    for code in sorted(files - set(languages)):
        findings.append(f"{stem}_{code}.properties: language is not declared")
    for code in languages:
        path = folder / f"{stem}_{code}.properties"
        if not path.exists():
            if not (code == "en" and stem == "messages"):
                findings.append(f"{path.name}: missing")
            continue
        texts = read(path)
        for key in reference.keys() - texts.keys():
            if not optional(code, key):
                findings.append(f"{path.name}: key {key} is missing")
        for key, text in texts.items():
            if key not in reference:
                findings.append(f"{path.name}: unknown key {key}")
            elif not text:
                findings.append(f"{path.name}: {key} is empty")
            elif placeholders(text) != placeholders(reference[key]):
                findings.append(f"{path.name}: placeholders of {key} differ")
            if placeholders(text) and "'" in text:
                findings.append(f"{path.name}: ASCII apostrophe in {key}")
    return len(reference)


backend = re.findall(r'Language\("(\w+)", "([^"]+)"\)',
    (ROOT / "backend/source/uim/platform/ewm/domain/types/languages.d").read_text(encoding="utf-8"))
frontend = re.findall(r'key: "(\w+)", name: "([^"]+)"', (FRONTEND / "languages.js").read_text(encoding="utf-8"))
if backend != frontend:
    findings.append("languages.d and languages.js differ")
languages = [code for code, _ in backend]
manifest = json.loads((FRONTEND / "manifest.json").read_text(encoding="utf-8"))
for name, declared in (("sap.app", manifest["sap.app"]["i18n"]["supportedLocales"]),
                       ("i18n model", manifest["sap.ui5"]["models"]["i18n"]["settings"]["supportedLocales"])):
    if declared != languages:
        findings.append(f"manifest.json: supportedLocales of {name} differ from languages.d")

ui = compare(FRONTEND / "i18n", "i18n", languages,
    lambda code, key: code != "de" and key.startswith("help.") and key.endswith(".body"))
messages = compare(MESSAGES, "messages", languages, lambda code, key: False)

for finding in findings:
    print(finding)
print(f"{len(languages)} languages, {ui} interface texts, {messages} messages, {len(findings)} findings")
sys.exit(1 if findings else 0)
