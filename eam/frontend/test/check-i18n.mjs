// Checks that all i18n*.properties files have the same keys and placeholders as i18n.properties, that they are
// ASCII (\\u-escaped) and that languages.js, manifest.json and the files name the same languages.
import { readFileSync, readdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const errors = [];

function load(file) {
    const text = readFileSync(join(root, "i18n", file), "utf8");
    if (/[^\x00-\x7f]/.test(text)) errors.push(`${file}: contains unescaped non-ASCII characters`);
    const entries = new Map();
    text.split("\n").forEach((line) => {
        const eq = line.indexOf("=");
        if (eq <= 0 || line.startsWith("#")) return;
        const key = line.slice(0, eq);
        if (entries.has(key)) errors.push(`${file}: duplicate key ${key}`);
        entries.set(key, line.slice(eq + 1));
    });
    return entries;
}
const placeholders = (text) => (text.match(/\{\d+\}/g) || []).sort().join();

const reference = load("i18n.properties");
const files = readdirSync(join(root, "i18n")).filter((f) => /^i18n_\w+\.properties$/.test(f));
files.forEach((file) => {
    const entries = load(file);
    reference.forEach((text, key) => {
        if (!(entries.get(key) || "").trim()) errors.push(`${file}: ${key} is missing`);
        else if (placeholders(entries.get(key)) !== placeholders(text)) errors.push(`${file}: placeholders of ${key} differ`);
        // UI5 message patterns: an apostrophe quotes text, so a placeholder after it would not be replaced.
        else if (/\{\d+\}/.test(text) && entries.get(key).includes("'")) errors.push(`${file}: apostrophe in ${key}`);
    });
    entries.forEach((_, key) => { if (!reference.has(key)) errors.push(`${file}: ${key} is unknown`); });
});

const available = files.map((f) => f.slice(5, -11)).sort().join();
const manifest = JSON.parse(readFileSync(join(root, "manifest.json"), "utf8"));
const declared = {
    "manifest.json sap.app": manifest["sap.app"].i18n.supportedLocales,
    "manifest.json i18n model": manifest["sap.ui5"].models.i18n.settings.supportedLocales,
    "model/languages.js": [...readFileSync(join(root, "model/languages.js"), "utf8").matchAll(/key: "(\w+)"/g)].map((m) => m[1])
};
Object.entries(declared).forEach(([where, list]) => {
    if ([...list].sort().join() !== available) errors.push(`${where}: ${list} instead of ${available}`);
});

errors.forEach((e) => console.error(e));
console.log(errors.length ? `${errors.length} problem(s)` : `ok: ${reference.size} keys in ${available}`);
process.exit(errors.length ? 1 : 0);
