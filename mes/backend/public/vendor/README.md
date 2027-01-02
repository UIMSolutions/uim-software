# Offline web assets

Vendored from UIMSolutions/d-mindmap at 6be58c5d803f776dd4fcc2e0732613f5ac7fa7fe, retaining the versions originally referenced by these Diet templates:

- @tabler/core 1.0.0 (MIT)
- @tabler/icons-webfont 3.19.0 (MIT)
- htmx.org 2.0.4 (0BSD)

The icon CSS uses the included WOFF2 font only (modern browsers); no external font or fallback fetch. License files are alongside the assets. The D compiler embeds the files via string imports; the HTTP router serves exact same-origin routes. No npm or internet access is required at runtime to render the Diet UI. The separate Fiori/OpenUI5 frontend is not covered by this change.
