// Checks the translations without a browser: node test/i18n-check.mjs
// Same languages everywhere (init.js, manifest.json, backend), same keys and placeholders in every bundle.
import { existsSync, readFileSync } from "node:fs";

const root = new URL("../", import.meta.url);
const read = (path) => readFileSync(new URL(path, root), "utf8");
const problems = [];
const check = (ok, message) => { if (!ok) problems.push(message); };

function parse(path) {
    const entries = new Map();
    for (const line of read(path).split("\n")) {
        const at = line.indexOf("=");
        if (line.startsWith("#") || at < 0) continue;
        const key = line.slice(0, at);
        check(!entries.has(key), `${path}: duplicate key ${key}`);
        entries.set(key, line.slice(at + 1));
    }
    return entries;
}
const placeholders = (text) => [...new Set(text.match(/\{\d+\}/g) || [])].sort().join();
const sorted = (list) => [...list].sort().join();

const languages = [...read("init.js").matchAll(/\{ key: "(\w+)"/g)].map((m) => m[1]);
const backend = read("../backend/source/uim/platform/etd/domain/types/languages.d").match(/supportedLanguages = \[([^\]]+)\]/)[1].match(/\w+/g);
check(sorted(languages) === sorted(backend), "init.js and languages.d list different languages");

const fileCode = (key) => (key === "nb" ? "no" : key); // UI5 names the Norwegian bundle "no"
const manifest = JSON.parse(read("manifest.json"));
for (const locales of [manifest["sap.app"].i18n.supportedLocales, manifest["sap.ui5"].models.i18n.settings.supportedLocales]) {
    check(sorted(locales) === sorted(languages.map(fileCode)), "manifest.json: supportedLocales differ from init.js");
}

const optional = (key) => /^help\..+\.body$/.test(key); // long articles exist in English and German only
const english = parse("i18n/i18n.properties");
for (const language of languages) {
    const path = `i18n/i18n_${fileCode(language)}.properties`;
    if (!existsSync(new URL(path, root))) {
        problems.push(`${path} is missing`);
        continue;
    }
    const bundle = parse(path);
    for (const [key, text] of english) {
        if (!bundle.has(key)) check(optional(key) && language !== "de", `${path}: ${key} is missing`);
        else check(placeholders(bundle.get(key)) === placeholders(text), `${path}: ${key} has other placeholders`);
    }
    for (const [key, text] of bundle) {
        check(english.has(key), `${path}: unknown key ${key}`);
        check(/^[\x20-\x7e]*$/.test(text), `${path}: ${key} is not escaped`);
    }
}

problems.forEach((p) => console.error(p));
console.log(`${languages.length} languages, ${english.size} keys, ${problems.length} problem(s)`);
process.exit(problems.length ? 1 : 0);
