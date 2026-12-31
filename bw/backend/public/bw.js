/* BW web UI shell behaviour. Embedded into the binary and served at /ui/static/bw.js.
   Loaded synchronously in <head> so the sidebar state and the theme apply before the first paint.

   - Left sidebar: collapse to icons (desktop) and collapse single groups; both remembered in localStorage.
   - Right sidebar: help and notifications tabs, open state, tab and width (drag or arrow keys on the handle)
     remembered on desktop; an overlay on small screens.
   - Files: drag and drop onto [data-bw-dropzone]; selects with data-bw-autosubmit submit their form.
   - User form: the effective rights follow the checked roles ([data-bw-scopes] → [data-bw-scope]).
   - Theme "auto": follows the operating system (the server renders light/dark explicitly).
   - Forms: data-bw-confirm asks before submitting; file inputs check data-bw-max-bytes.
   - Keyboard: "/" search, "[" left sidebar, "]" or "?" help panel, Esc closes the help panel. */
(function () {
  'use strict';

  var root = document.documentElement;
  var KEY_LEFT = 'bw.sidebar.left.collapsed';
  var KEY_RIGHT = 'bw.sidebar.right.open';
  var KEY_WIDTH = 'bw.sidebar.right.width';
  var KEY_TAB = 'bw.sidebar.right.tab';
  var KEY_GROUPS = 'bw.sidebar.left.groups';
  var MIN_WIDTH = 280;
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

  // At most 40 rem, and the content keeps at least 720 px next to the expanded navigation.
  function maxWidth() { return Math.max(MIN_WIDTH, Math.min(640, window.innerWidth - 240 - 720)); }
  function setWidth(px, remember) {
    px = Math.min(maxWidth(), Math.max(MIN_WIDTH, Math.round(px)));
    root.style.setProperty('--bw-right-width', px + 'px');
    if (remember) store(KEY_WIDTH, String(px));
    return px;
  }
  var savedWidth = parseInt(load(KEY_WIDTH) || '', 10);
  if (savedWidth > 0) setWidth(savedWidth, false);

  function collapsedGroups() {
    try { return JSON.parse(load(KEY_GROUPS) || '[]'); } catch (e) { return []; }
  }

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

  // ---- navigation groups
  function applyGroups() {
    var collapsed = collapsedGroups();
    document.querySelectorAll('[data-bw-group]').forEach(function (g) {
      var closed = collapsed.indexOf(g.getAttribute('data-bw-group')) >= 0 && !g.classList.contains('bw-group-active');
      g.classList.toggle('bw-group-collapsed', closed);
      var b = g.querySelector('.bw-group-toggle');
      if (b) b.setAttribute('aria-expanded', String(!closed));
    });
  }
  function toggleGroup(g) {
    if (g.classList.contains('bw-group-active')) return; // the group of the current page stays open
    var key = g.getAttribute('data-bw-group');
    var collapsed = collapsedGroups().filter(function (k) { return k !== key; });
    if (!g.classList.contains('bw-group-collapsed')) collapsed.push(key);
    store(KEY_GROUPS, JSON.stringify(collapsed));
    applyGroups();
  }

  // ---- side panel: resize and tabs
  function setupResize() {
    var handle = document.querySelector('.bw-resize-handle');
    if (!handle) return;
    var current = function () {
      var panel = document.getElementById('bw-sidebar-right');
      return panel ? panel.getBoundingClientRect().width : MIN_WIDTH;
    };
    var syncValue = function () {
      handle.setAttribute('aria-valuemin', String(MIN_WIDTH));
      handle.setAttribute('aria-valuemax', String(maxWidth()));
      handle.setAttribute('aria-valuenow', String(Math.round(current())));
    };
    handle.addEventListener('pointerdown', function (e) {
      if (!desktop.matches) return;
      e.preventDefault();
      handle.setPointerCapture(e.pointerId);
      root.classList.add('bw-resizing');
      var move = function (ev) { setWidth(window.innerWidth - ev.clientX, false); };
      var up = function (ev) {
        root.classList.remove('bw-resizing');
        setWidth(window.innerWidth - ev.clientX, true);
        handle.removeEventListener('pointermove', move);
        handle.removeEventListener('pointerup', up);
        handle.removeEventListener('pointercancel', up);
        syncValue();
      };
      handle.addEventListener('pointermove', move);
      handle.addEventListener('pointerup', up);
      handle.addEventListener('pointercancel', up);
    });
    handle.addEventListener('dblclick', function () {
      root.style.removeProperty('--bw-right-width');
      store(KEY_WIDTH, '');
      syncValue();
    });
    handle.addEventListener('keydown', function (e) {
      var step = e.shiftKey ? 64 : 16;
      if (e.key === 'ArrowLeft') setWidth(current() + step, true);
      else if (e.key === 'ArrowRight') setWidth(current() - step, true);
      else if (e.key === 'Home') setWidth(maxWidth(), true);
      else if (e.key === 'End') setWidth(MIN_WIDTH, true);
      else return;
      e.preventDefault();
      syncValue();
    });
    syncValue();
  }

  function setupTabs() {
    var saved = load(KEY_TAB);
    var tabs = document.querySelectorAll('[data-bw-tab]');
    tabs.forEach(function (t) {
      t.addEventListener('shown.bs.tab', function () { store(KEY_TAB, t.getAttribute('data-bw-tab')); });
      if (saved && t.getAttribute('data-bw-tab') === saved && saved !== 'help' && window.bootstrap)
        window.bootstrap.Tab.getOrCreateInstance(t).show();
    });
  }

  // ---- file drop zone
  function setupDropzones() {
    document.querySelectorAll('[data-bw-dropzone]').forEach(function (zone) {
      var input = document.getElementById(zone.getAttribute('data-bw-dropzone'));
      if (!input) return;
      var name = zone.querySelector('.bw-dropzone-name');
      zone.setAttribute('tabindex', '0');
      zone.setAttribute('role', 'button');
      var showName = function () {
        if (name) name.textContent = input.files && input.files.length ? input.files[0].name : '';
      };
      zone.addEventListener('click', function () { input.click(); });
      zone.addEventListener('keydown', function (e) {
        if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); input.click(); }
      });
      ['dragenter', 'dragover'].forEach(function (type) {
        zone.addEventListener(type, function (e) { e.preventDefault(); zone.classList.add('bw-dragover'); });
      });
      ['dragleave', 'dragend', 'drop'].forEach(function (type) {
        zone.addEventListener(type, function () { zone.classList.remove('bw-dragover'); });
      });
      zone.addEventListener('drop', function (e) {
        e.preventDefault();
        if (!e.dataTransfer || !e.dataTransfer.files.length) return;
        input.files = e.dataTransfer.files;
        input.dispatchEvent(new Event('change', { bubbles: true }));
      });
      input.addEventListener('change', showName);
    });
  }

  // ---- effective rights of the user form
  function syncRights() {
    var boxes = document.querySelectorAll('input[data-bw-scopes]');
    if (!boxes.length) return;
    var granted = {};
    boxes.forEach(function (b) {
      if (!b.checked) return;
      (b.getAttribute('data-bw-scopes') || '').split(' ').forEach(function (s) { if (s) granted[s] = true; });
    });
    document.querySelectorAll('[data-bw-effective-rights] [data-bw-scope]').forEach(function (row) {
      row.classList.toggle('bw-granted', !!granted[row.getAttribute('data-bw-scope')]);
    });
  }

  document.addEventListener('DOMContentLoaded', function () {
    syncAria();
    applyGroups();
    setupResize();
    setupTabs();
    setupDropzones();
    syncRights();

    document.addEventListener('click', function (e) {
      var g = e.target.closest('.bw-group-toggle');
      if (g) { toggleGroup(g.closest('[data-bw-group]')); }
    });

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
      if (input && input.hasAttribute && input.hasAttribute('data-bw-autosubmit') && input.form) {
        input.form.requestSubmit ? input.form.requestSubmit() : input.form.submit();
        return;
      }
      if (input && input.hasAttribute && input.hasAttribute('data-bw-scopes')) { syncRights(); return; }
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

    // A remembered panel width is clamped to the current window.
    var clampTimer = 0;
    window.addEventListener('resize', function () {
      clearTimeout(clampTimer);
      clampTimer = setTimeout(function () {
        var w = parseInt(load(KEY_WIDTH) || '', 10);
        if (w > 0) setWidth(w, false);
      }, 100);
    });
  });
})();
