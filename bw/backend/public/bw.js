/* BW web UI shell behaviour. Embedded into the binary and served at /ui/static/bw.js.
   Loaded synchronously in <head> so the sidebar state and the theme apply before the first paint.

   - Left sidebar: collapse to icons (desktop), remembered in localStorage.
   - Right sidebar: contextual help panel, remembered on desktop; an overlay on small screens.
   - Theme "auto": follows the operating system (the server renders light/dark explicitly).
   - Forms: data-bw-confirm asks before submitting; file inputs check data-bw-max-bytes.
   - Keyboard: "/" search, "[" left sidebar, "]" or "?" help panel, Esc closes the help panel. */
(function () {
  'use strict';

  var root = document.documentElement;
  var KEY_LEFT = 'bw.sidebar.left.collapsed';
  var KEY_RIGHT = 'bw.sidebar.right.open';
  var desktop = window.matchMedia('(min-width: 992px)');

  function load(key) {
    try { return window.localStorage.getItem(key); } catch (e) { return null; }
  }
  function store(key, value) {
    try { window.localStorage.setItem(key, value); } catch (e) { /* private mode */ }
  }

  // ---- state before first paint
  if (load(KEY_LEFT) === '1') root.classList.add('bw-left-collapsed');
  if (load(KEY_RIGHT) === '1' && desktop.matches) root.classList.add('bw-right-open');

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
    var left = !root.classList.contains('bw-left-collapsed');
    var right = root.classList.contains('bw-right-open');
    document.querySelectorAll('[data-bw-toggle="left"]').forEach(function (b) {
      b.setAttribute('aria-expanded', String(left));
    });
    document.querySelectorAll('[data-bw-toggle="right"]').forEach(function (b) {
      b.setAttribute('aria-expanded', String(right));
      b.classList.toggle('active', right);
    });
    var panel = document.getElementById('bw-sidebar-right');
    if (panel) panel.setAttribute('aria-hidden', String(!right));
  }

  function toggleLeft() {
    var collapsed = root.classList.toggle('bw-left-collapsed');
    store(KEY_LEFT, collapsed ? '1' : '0');
    syncAria();
  }

  function setRight(open) {
    root.classList.toggle('bw-right-open', open);
    if (desktop.matches) store(KEY_RIGHT, open ? '1' : '0');
    syncAria();
    if (open) {
      var panel = document.getElementById('bw-sidebar-right');
      if (panel && !desktop.matches) panel.focus();
    }
  }

  function toggleRight() {
    setRight(!root.classList.contains('bw-right-open'));
  }

  function typing(el) {
    if (!el) return false;
    var tag = el.tagName;
    return tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || el.isContentEditable;
  }

  document.addEventListener('DOMContentLoaded', function () {
    syncAria();

    document.addEventListener('click', function (e) {
      var t = e.target.closest('[data-bw-toggle]');
      if (!t) return;
      e.preventDefault();
      var which = t.getAttribute('data-bw-toggle');
      if (which === 'left') toggleLeft();
      else if (which === 'right') toggleRight();
      else if (which === 'right-close') setRight(false);
    });

    document.addEventListener('keydown', function (e) {
      if (e.ctrlKey || e.metaKey || e.altKey) return;
      if (e.key === 'Escape' && root.classList.contains('bw-right-open') && !desktop.matches) {
        setRight(false);
        return;
      }
      if (typing(e.target)) return;
      if (e.key === '/') {
        var search = document.getElementById('bw-search');
        if (search) { e.preventDefault(); search.focus(); search.select(); }
      } else if (e.key === '[') {
        e.preventDefault();
        toggleLeft();
      } else if (e.key === ']' || e.key === '?') {
        e.preventDefault();
        toggleRight();
      }
    });

    // Destructive forms ask first: <form data-bw-confirm="Delete …?"> (no inline handlers, CSP).
    document.addEventListener('submit', function (e) {
      var form = e.target;
      var question = form && form.getAttribute && form.getAttribute('data-bw-confirm');
      if (question && !window.confirm(question)) e.preventDefault();
    });

    // A chosen file larger than data-bw-max-bytes is rejected before the upload starts.
    document.addEventListener('change', function (e) {
      var input = e.target;
      if (!input || input.type !== 'file' || !input.files || !input.files.length) return;
      var max = parseInt(input.getAttribute('data-bw-max-bytes') || '0', 10);
      var tooBig = max > 0 && input.files[0].size > max;
      input.classList.toggle('is-invalid', tooBig);
      input.setCustomValidity(tooBig ? (input.getAttribute('data-bw-too-big') || 'File too large') : '');
    });

    // Leaving the small-screen layout must not leave the overlay state behind.
    var onResize = function () {
      if (desktop.matches) root.classList.toggle('bw-right-open', load(KEY_RIGHT) === '1');
      else root.classList.remove('bw-right-open');
      syncAria();
    };
    if (desktop.addEventListener) desktop.addEventListener('change', onResize);
  });
})();
