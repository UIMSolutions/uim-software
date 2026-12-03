/* Defense & Security web UI: sidebar toggles, password visibility, help topic filter.
 * The sidebar states live in cookies (ui.left, ui.right) so the server renders them without flicker. */
(function () {
  "use strict";

  var wide = window.matchMedia("(min-width: 1200px)");

  function remember(name, collapsed) {
    document.cookie = name + "=" + (collapsed ? "1" : "0") + "; path=/ui; max-age=31536000; samesite=strict";
  }

  function page() {
    return document.querySelector(".page");
  }

  function syncExpanded() {
    var p = page();
    if (!p) return;
    document.querySelectorAll('[data-ui-toggle="left"]').forEach(function (b) {
      b.setAttribute("aria-expanded", String(!p.classList.contains("sidebar-left-collapsed")));
    });
    var rightOpen = wide.matches ? !p.classList.contains("sidebar-right-collapsed") : p.classList.contains("panel-shown");
    document.querySelectorAll('[data-ui-toggle="right"]').forEach(function (b) {
      b.setAttribute("aria-expanded", String(rightOpen));
    });
  }

  function toggle(which) {
    var p = page();
    if (!p) return;
    if (which === "left") {
      remember("ui.left", p.classList.toggle("sidebar-left-collapsed"));
    } else if (which === "right") {
      if (wide.matches) remember("ui.right", p.classList.toggle("sidebar-right-collapsed"));
      else p.classList.toggle("panel-shown");
    }
    syncExpanded();
  }

  document.addEventListener("click", function (e) {
    var button = e.target.closest("[data-ui-toggle]");
    if (button) {
      e.preventDefault();
      toggle(button.getAttribute("data-ui-toggle"));
    }
  });

  document.addEventListener("keydown", function (e) {
    var p = page();
    if (e.key === "Escape" && p && p.classList.contains("panel-shown")) {
      p.classList.remove("panel-shown");
      syncExpanded();
    }
  });

  document.addEventListener("change", function (e) {
    if (e.target.matches("[data-ui-show-passwords]")) {
      document.querySelectorAll("input[data-ui-password]").forEach(function (input) {
        input.type = e.target.checked ? "text" : "password";
      });
    }
  });

  document.addEventListener("input", function (e) {
    var selector = e.target.getAttribute && e.target.getAttribute("data-ui-filter");
    if (!selector) return;
    var q = e.target.value.trim().toLowerCase();
    document.querySelectorAll(selector).forEach(function (el) {
      el.hidden = q.length > 0 && el.textContent.toLowerCase().indexOf(q) < 0;
    });
  });

  wide.addEventListener("change", syncExpanded);
  document.addEventListener("DOMContentLoaded", syncExpanded);
})();
