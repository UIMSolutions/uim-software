/* Sidebars. Runs in <head>: the remembered state applies before the first paint. */
(function () {
    "use strict";
    const root = document.documentElement;
    const wide = window.matchMedia("(min-width: 1200px)");
    const store = {
        get: (key) => { try { return localStorage.getItem(key); } catch (e) { return null; } },
        set: (key, value) => { try { localStorage.setItem(key, value); } catch (e) { /* storage is blocked */ } }
    };

    const folded = () => root.dataset.bsSidebar === "folded";
    const detailsOpen = () => root.dataset.details === "open";

    function fold(on) {
        if (on) { root.dataset.bsSidebar = "folded"; } else { delete root.dataset.bsSidebar; }
        announce();
    }
    function details(open) {
        if (open) { root.dataset.details = "open"; } else { delete root.dataset.details; }
        announce();
    }
    function announce() {
        const set = (id, value) => {
            const button = document.getElementById(id);
            if (button) { button.setAttribute("aria-expanded", String(value)); }
        };
        set("toggle-menu", !folded());
        set("toggle-details", detailsOpen());
    }
    /* On narrow screens the panel covers the page: there it is not remembered. */
    function chooseDetails(open) {
        details(open);
        if (wide.matches) { store.set("cve.details", open ? "open" : "closed"); }
        else if (open) { document.getElementById("close-details").focus(); }
        else { document.getElementById("toggle-details").focus(); }
    }

    fold(store.get("cve.menu") === "folded");
    details(wide.matches && store.get("cve.details") === "open");

    document.addEventListener("DOMContentLoaded", announce);
    document.addEventListener("click", (event) => {
        if (event.target.closest("#toggle-menu")) {
            fold(!folded());
            store.set("cve.menu", folded() ? "folded" : "open");
        } else if (event.target.closest("#toggle-details")) {
            chooseDetails(!detailsOpen());
        } else if (event.target.closest("#close-details, #details-backdrop")) {
            chooseDetails(false);
        }
    });
    document.addEventListener("keydown", (event) => {
        if (event.key === "Escape" && detailsOpen() && !wide.matches) { chooseDetails(false); }
    });
    /* Selecting a row opens the panel; its first content, loaded with the page, does not. */
    document.addEventListener("htmx:afterSwap", (event) => {
        if (event.detail.target.id === "details-body" && event.detail.requestConfig.elt.id !== "details-body"
                && !detailsOpen()) {
            chooseDetails(true);
        }
    });
    /* A link inside of a row opens its page and not the details as well. */
    document.addEventListener("htmx:beforeRequest", (event) => {
        const cause = event.detail.requestConfig.triggeringEvent;
        if (event.detail.elt.matches(".selectable") && cause && cause.target.closest("a")) { event.preventDefault(); }
    });
}());
