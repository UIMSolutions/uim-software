/* Web interface of PS. Embedded into the binary and served at /ui/static/ps.js.
   Loaded in <head> without defer, so that the theme applies before the first paint.
   Theme "auto" follows the operating system; light and dark are set by the server. */
(function () {
  'use strict';

  var root = document.documentElement;
  if (root.getAttribute('data-bs-theme')) return;

  var dark = window.matchMedia('(prefers-color-scheme: dark)');
  function apply() { root.setAttribute('data-bs-theme', dark.matches ? 'dark' : 'light'); }
  apply();
  dark.addEventListener('change', apply);
})();
