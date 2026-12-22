/* ASP web UI shell behaviour. Embedded into the binary and served at /ui/static/asp.js.
   Loaded synchronously in <head> so the sidebar state and the theme apply before the first paint.

   - Left sidebar: collapse to icons (desktop), remembered in localStorage.
   - Right sidebar: contextual help panel, remembered on desktop; an overlay on small screens.
   - Theme "auto": follows the operating system (the server renders light/dark explicitly).
   - Forms: data-asp-confirm asks before submitting; file inputs check data-asp-max-bytes.
   - File drop zones (.asp-dropzone): show the chosen file, highlight while a file is dragged over.
   - Keyboard: "/" search, "[" left sidebar, "]" or "?" help panel, Esc closes the help panel. */
(function () {
  'use strict';

  var root = document.documentElement;
  var KEY_LEFT = 'asp.sidebar.left.collapsed';
  var KEY_RIGHT = 'asp.sidebar.right.open';
  var desktop = window.matchMedia('(min-width: 992px)');

  function load(key) {
    try { return window.localStorage.getItem(key); } catch (e) { return null; }
  }
  function store(key, value) {
    try { window.localStorage.setItem(key, value); } catch (e) { /* private mode */ }
  }

  // ---- state before first paint
  if (load(KEY_LEFT) === '1') root.classList.add('asp-left-collapsed');
  if (load(KEY_RIGHT) === '1' && desktop.matches) root.classList.add('asp-right-open');

  // ---- theme
  // An empty or missing attribute means "auto".
  if (!root.getAttribute('data-bs-theme')) {
    var dark = window.matchMedia('(prefers-color-scheme: dark)');
    var applyTheme = function () { root.setAttribute('data-bs-theme', dark.matches ? 'dark' : 'light'); };
    applyTheme();
    if (dark.addEventListener) dark.addEventListener('change', applyTheme);
  }

  // ---- toggles
  function syncAria() {
    var left = !root.classList.contains('asp-left-collapsed');
    var right = root.classList.contains('asp-right-open');
    document.querySelectorAll('[data-asp-toggle="left"]').forEach(function (b) {
      b.setAttribute('aria-expanded', String(left));
    });
    document.querySelectorAll('[data-asp-toggle="right"]').forEach(function (b) {
      b.setAttribute('aria-expanded', String(right));
      b.classList.toggle('active', right);
    });
    var panel = document.getElementById('asp-sidebar-right');
    if (panel) panel.setAttribute('aria-hidden', String(!right));
  }

  function toggleLeft() {
    var collapsed = root.classList.toggle('asp-left-collapsed');
    store(KEY_LEFT, collapsed ? '1' : '0');
    syncAria();
  }

  function setRight(open) {
    root.classList.toggle('asp-right-open', open);
    if (desktop.matches) store(KEY_RIGHT, open ? '1' : '0');
    syncAria();
    if (open) {
      var panel = document.getElementById('asp-sidebar-right');
      if (panel && !desktop.matches) panel.focus();
    }
  }

  function toggleRight() {
    setRight(!root.classList.contains('asp-right-open'));
  }

  // Size in the page language, matching the server's format: "1.5 MB" / "1,5 MB".
  function formatBytes(n) {
    if (n < 1024) return n + ' B';
    var units = ['KB', 'MB', 'GB', 'TB'], v = n / 1024, u = 0;
    while (v >= 1024 && u < units.length - 1) { v /= 1024; u++; }
    var lang = root.getAttribute('lang') || 'en';
    var text;
    try {
      text = new Intl.NumberFormat(lang, { minimumFractionDigits: 1, maximumFractionDigits: 1 }).format(v);
    } catch (e) { text = v.toFixed(1); }
    return text + ' ' + units[u];
  }

  function typing(el) {
    if (!el) return false;
    var tag = el.tagName;
    return tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || el.isContentEditable;
  }

  document.addEventListener('DOMContentLoaded', function () {
    syncAria();

    document.addEventListener('click', function (e) {
      var t = e.target.closest('[data-asp-toggle]');
      if (!t) return;
      e.preventDefault();
      var which = t.getAttribute('data-asp-toggle');
      if (which === 'left') toggleLeft();
      else if (which === 'right') toggleRight();
      else if (which === 'right-close') setRight(false);
    });

    document.addEventListener('keydown', function (e) {
      if (e.ctrlKey || e.metaKey || e.altKey) return;
      // Esc closes the help panel unless an open dropdown or dialog claims the key first.
      if (e.key === 'Escape' && root.classList.contains('asp-right-open') &&
          !document.querySelector('.dropdown-menu.show, .modal.show')) {
        var wasInside = e.target.closest && e.target.closest('#asp-sidebar-right');
        setRight(false);
        if (wasInside) {
          var opener = document.querySelector('[data-asp-toggle="right"]');
          if (opener) opener.focus();
        }
        return;
      }
      if (typing(e.target)) return;
      if (e.key === '/') {
        var search = document.getElementById('asp-search');
        if (search) { e.preventDefault(); search.focus(); search.select(); }
      } else if (e.key === '[') {
        e.preventDefault();
        toggleLeft();
      } else if (e.key === ']' || e.key === '?') {
        e.preventDefault();
        toggleRight();
      }
    });

    // Destructive forms ask first: <form data-asp-confirm="Delete …?"> (no inline handlers, CSP).
    document.addEventListener('submit', function (e) {
      var form = e.target;
      var question = form && form.getAttribute && form.getAttribute('data-asp-confirm');
      if (question && !window.confirm(question)) e.preventDefault();
    });

    // A chosen file larger than data-asp-max-bytes is rejected before the upload starts.
    document.addEventListener('change', function (e) {
      var input = e.target;
      if (!input || input.type !== 'file' || !input.files) return;
      if (!input.files.length) { // dialog cancelled: some browsers clear the selection
        var empty = input.closest('.asp-dropzone');
        if (empty) empty.classList.remove('asp-has-file', 'asp-invalid');
        input.classList.remove('is-invalid');
        input.setCustomValidity('');
        return;
      }
      var max = parseInt(input.getAttribute('data-asp-max-bytes') || '0', 10);
      var tooBig = max > 0 && input.files[0].size > max;
      input.classList.toggle('is-invalid', tooBig);
      input.setCustomValidity(tooBig ? (input.getAttribute('data-asp-too-big') || 'File too large') : '');
      var zone = input.closest('.asp-dropzone');
      if (zone) {
        var file = input.files[0];
        var shown = zone.querySelector('.asp-dropzone-file');
        if (shown) shown.textContent = file.name + ' · ' + formatBytes(file.size);
        zone.classList.add('asp-has-file');
        zone.classList.toggle('asp-invalid', tooBig);
      }
    });

    // Drop zones: the transparent file input receives the drop itself; only the highlight is scripted.
    ['dragenter', 'dragover'].forEach(function (type) {
      document.addEventListener(type, function (e) {
        var zone = e.target.closest && e.target.closest('.asp-dropzone');
        if (zone) zone.classList.add('asp-dragover');
      });
    });
    // A file dropped beside a zone would make the browser leave the page to open it.
    ['dragover', 'drop'].forEach(function (type) {
      window.addEventListener(type, function (e) {
        if (!(e.target.closest && e.target.closest('.asp-dropzone')) && e.dataTransfer &&
            Array.prototype.indexOf.call(e.dataTransfer.types || [], 'Files') >= 0) e.preventDefault();
      });
    });
    ['dragleave', 'drop'].forEach(function (type) {
      document.addEventListener(type, function (e) {
        var zone = e.target.closest && e.target.closest('.asp-dropzone');
        if (zone && (type === 'drop' || !zone.contains(e.relatedTarget))) zone.classList.remove('asp-dragover');
      });
    });
    // A reset or a back/forward restore must not keep a stale file name.
    document.addEventListener('reset', function (e) {
      e.target.querySelectorAll('.asp-dropzone').forEach(function (zone) {
        zone.classList.remove('asp-has-file', 'asp-invalid');
        var shown = zone.querySelector('.asp-dropzone-file');
        if (shown) shown.textContent = '';
      });
    });

    // Leaving the small-screen layout must not leave the overlay state behind.
    var onResize = function () {
      if (desktop.matches) root.classList.toggle('asp-right-open', load(KEY_RIGHT) === '1');
      else root.classList.remove('asp-right-open');
      syncAria();
    };
    if (desktop.addEventListener) desktop.addEventListener('change', onResize);
  });
})();
