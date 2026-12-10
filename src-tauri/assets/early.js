(function () {
  if (window.__INFINITY_EARLY__) return;
  window.__INFINITY_EARLY__ = true;

  // Block script-driven popups, like Brave's default "Block pop-ups".
  try {
    window.open = function () { return null; };
    window.showModalDialog = function () { return null; };
  } catch (e) {}

  // target="_blank" links open in the same tab unless the chrome decides otherwise.
  document.addEventListener(
    'click',
    function (event) {
      var node = event.target;
      var link = node && node.closest ? node.closest('a[target]') : null;
      if (link && link.target && link.target !== '_self') {
        link.target = '_self';
      }
    },
    true
  );
})();
