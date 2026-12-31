#!/bin/sh
# Puts Tabler, htmx and the used Tabler icons into public/ so the service serves them itself.
# Commit the result: afterwards builds and runs need no network.
set -eu
TABLER=${TABLER:-1.8.6}
HTMX=${HTMX:-2.0.11}
ICONS=${ICONS:-3.65.0}
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fetch() { # package dir
    mkdir -p "$tmp/$2" "public/vendor/$2"
    npm pack "$1" --silent --pack-destination "$tmp/$2" >/dev/null
    tar -xzf "$tmp/$2"/*.tgz -C "$tmp/$2"
    cp "$tmp/$2/package/LICENSE" "public/vendor/$2/" 2>/dev/null || true
}
fetch "@tabler/core@$TABLER" tabler
cp "$tmp/tabler/package/dist/css/tabler.min.css" "$tmp/tabler/package/dist/js/tabler.min.js" public/vendor/tabler/
fetch "htmx.org@$HTMX" htmx
cp "$tmp/htmx/package/dist/htmx.min.js" public/vendor/htmx/

# One sprite with the icons that the templates use: <use href="/static/vendor/icons/icons.svg#NAME">
fetch "@tabler/icons@$ICONS" icons
{
    echo '<svg xmlns="http://www.w3.org/2000/svg">'
    for name in home alert-triangle checklist server users shield-lock history shield-check user key logout \
            language menu-2 layout-sidebar-right search plus trash pencil x check minus lock chevron-left \
            chevron-right clock flame refresh; do
        echo "<symbol id=\"$name\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\">"
        grep -o '<\(path\|circle\|rect\|line\)[^>]*>' "$tmp/icons/package/icons/outline/$name.svg"
        echo '</symbol>'
    done
    echo '</svg>'
} > public/vendor/icons/icons.svg
ls -l public/vendor/*
