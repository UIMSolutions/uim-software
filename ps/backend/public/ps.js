/* Web interface of PS. Embedded into the binary and served at /ui/static/ps.js.
   Loaded in <head> without defer, so that theme and sidebars apply before the first paint.

   Theme "auto" follows the operating system; light and dark are set by the server.
   Left sidebar:  icon bar or full width from 992 px, remembered; a collapsible menu below (tabler).
   Right sidebar: own column from 1200 px, remembered; below it covers the page, takes the focus and starts closed.
   Keys outside input fields: [ left sidebar, ] or ? right sidebar; Esc closes the covering right sidebar. */
(function () {
  'use strict';

  var root = document.documentElement;

  // ---- Theme
  if (!root.getAttribute('data-bs-theme')) {
    var dark = window.matchMedia('(prefers-color-scheme: dark)');
    var applyTheme = function () { root.setAttribute('data-bs-theme', dark.matches ? 'dark' : 'light'); };
    applyTheme();
    dark.addEventListener('change', applyTheme);
  }

  // ---- Sidebars
  var LEFT = 'ps.sidebar.left.collapsed';
  var RIGHT = 'ps.sidebar.right.open';
  var hasIconBar = window.matchMedia('(min-width: 992px)');
  var hasColumn = window.matchMedia('(min-width: 1200px)');
  var returnFocus = null;

  function stored(key) {
    try { return window.localStorage.getItem(key) === '1'; } catch (e) { return false; }
  }
  function store(key, on) {
    try { window.localStorage.setItem(key, on ? '1' : '0'); } catch (e) { /* storage is blocked: not remembered */ }
  }
  function rightOpen() { return root.classList.contains('ps-right-open'); }

  root.classList.toggle('ps-left-collapsed', stored(LEFT));
  root.classList.toggle('ps-right-open', hasColumn.matches && stored(RIGHT));

  /* Brings buttons, tooltips and the page behind the covering sidebar in line with the state. */
  function sync() {
    var collapsed = root.classList.contains('ps-left-collapsed');
    document.querySelectorAll('[data-ps-toggle="left"]').forEach(function (b) { b.setAttribute('aria-expanded', String(!collapsed)); });
    document.querySelectorAll('[data-ps-toggle="right"]').forEach(function (b) { b.setAttribute('aria-expanded', String(rightOpen())); });
    document.querySelectorAll('#sidebar-left .nav-link').forEach(function (link) {
      var label = link.querySelector('.ps-collapsible');
      if (collapsed && hasIconBar.matches && label) link.title = label.textContent.trim();
      else link.removeAttribute('title');
    });
    var page = document.querySelector('.page');
    if (page) page.inert = rightOpen() && !hasColumn.matches;
  }

  function menuOpen() {
    var menu = document.getElementById('sidebar-menu');
    return !!menu && menu.classList.contains('show');
  }

  function toggleLeft() {
    if (!hasIconBar.matches) {
      if (rightOpen()) setRight(false);
      var toggler = document.querySelector('#sidebar-left .navbar-toggler');
      if (toggler) toggler.click();
      return;
    }
    root.classList.add('ps-animate');
    store(LEFT, root.classList.toggle('ps-left-collapsed'));
    sync();
  }

  function setRight(open) {
    var panel = document.getElementById('sidebar-right');
    if (!panel || open === rightOpen()) return;
    root.classList.add('ps-animate');
    // On small screens only one of the two is open.
    if (open && !hasIconBar.matches && menuOpen()) document.querySelector('#sidebar-left .navbar-toggler').click();
    if (open) returnFocus = document.activeElement;
    var hadFocus = panel.contains(document.activeElement);
    root.classList.toggle('ps-right-open', open);
    if (hasColumn.matches) store(RIGHT, open);
    sync();
    if (open && !hasColumn.matches) panel.focus();
    if (!open && (hadFocus || !hasColumn.matches) && returnFocus && returnFocus.isConnected) returnFocus.focus();
  }

  function typing(el) {
    return !!el && (/^(INPUT|TEXTAREA|SELECT)$/.test(el.tagName) || el.isContentEditable);
  }

  document.addEventListener('click', function (e) {
    var button = e.target.closest('[data-ps-toggle]');
    if (!button) return;
    var what = button.getAttribute('data-ps-toggle');
    if (what === 'left') toggleLeft();
    else setRight(what === 'right' && !rightOpen());
  });

  document.addEventListener('keydown', function (e) {
    if (e.key === 'Escape') {
      if (rightOpen() && !hasColumn.matches) setRight(false);
      return;
    }
    // AltGr types [ and ] on German keyboards; some systems report it as Ctrl+Alt.
    if (e.repeat || e.metaKey || (e.ctrlKey && !e.altKey && !e.getModifierState('AltGraph'))) return;
    if (typing(e.target) || document.querySelector('.modal.show')) return;
    if (e.key === '[') toggleLeft();
    else if (e.key === ']' || e.key === '?') setRight(!rightOpen());
    else return;
    e.preventDefault();
  });

  hasColumn.addEventListener('change', function () {
    root.classList.toggle('ps-right-open', hasColumn.matches && stored(RIGHT));
    sync();
  });
  hasIconBar.addEventListener('change', sync);
  document.addEventListener('DOMContentLoaded', sync);
  document.addEventListener('htmx:load', sync);     // also after "Back", which replaces the page
})();
