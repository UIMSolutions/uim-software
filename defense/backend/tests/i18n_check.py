#!/usr/bin/env python3
"""Consistency check of all language files. Run from anywhere: backend/tests/i18n_check.py

- the language lists of backend, frontend and manifest.json are identical and every catalog file exists
- every language has all keys of the English file, except help articles (*.body), which fall back to English
- placeholders ({0}, {1}, ...) match the English text; no straight apostrophes next to placeholders in the
  Fiori texts (UI5 treats them as escape characters)
- keys shared by the Fiori app and the web UI have the same text in translated languages
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FRONTEND = ROOT / "frontend"
CATALOGS = {
    "frontend": FRONTEND / "i18n" / "i18n",
    "web": ROOT / "backend/data/i18n/ui",
    "messages": ROOT / "backend/data/i18n/messages",
}
errors = []


def load(path):
    result = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if line and not line.startswith("#") and "=" in line:
            key, value = line.split("=", 1)
            if key in result:
                errors.append(f"{path.name}: duplicate key {key}")
            result[key] = re.sub(r"\\u([0-9a-fA-F]{4})", lambda m: chr(int(m[1], 16)), value)
    return result


def placeholders(text):
    return sorted(set(re.findall(r"\{\d\}", text)))


source = ROOT / "backend/source/uim/platform/defense/domain/enumerations/languages.d"
backend = re.findall(r'^    \{"(\w+)", "([^"]+)"\}', source.read_text(encoding="utf-8"), re.M)
ui5 = re.findall(r'\{ key: "(\w+)", name: "([^"]+)" \}', (FRONTEND / "model/languages.js").read_text(encoding="utf-8"))
manifest = json.loads((FRONTEND / "manifest.json").read_text(encoding="utf-8"))
codes = [code for code, _ in backend]
if backend != ui5:
    errors.append("language lists of languages.d and languages.js differ")
for locales in (manifest["sap.app"]["i18n"]["supportedLocales"],
                manifest["sap.ui5"]["models"]["i18n"]["settings"]["supportedLocales"]):
    if sorted(locales) != sorted(codes):
        errors.append("supportedLocales in manifest.json differ from languages.d")

texts = {}
for name, base in CATALOGS.items():
    english = load(base.with_name(base.name + ".properties"))
    texts[name] = {"en": english}
    for code in codes:
        if code == "en":
            continue
        path = base.with_name(f"{base.name}_{code}.properties")
        if not path.exists():
            errors.append(f"missing file {path.relative_to(ROOT)}")
            continue
        translated = texts[name][code] = load(path)
        for key, value in english.items():
            if key not in translated:
                if not key.endswith(".body"):
                    errors.append(f"{path.name}: missing key {key}")
            elif placeholders(value) != placeholders(translated[key]):
                errors.append(f"{path.name}: placeholders of {key} differ")
            elif name == "frontend" and placeholders(value) and "'" in translated[key]:
                errors.append(f"{path.name}: apostrophe in {key} breaks its placeholder")
        for key in translated.keys() - english.keys():
            errors.append(f"{path.name}: unknown key {key}")

for code in codes:
    fiori, web = texts["frontend"].get(code, {}), texts["web"].get(code, {})
    english_fiori, english_web = texts["frontend"]["en"], texts["web"]["en"]
    for key in fiori.keys() & web.keys():
        if english_fiori[key] == english_web[key] and fiori[key] != web[key]:
            errors.append(f"{code}: {key} differs between Fiori app and web UI")

print("\n".join(errors) or f"ok: {len(codes)} languages, {sum(len(t['en']) for t in texts.values())} texts")
sys.exit(1 if errors else 0)
