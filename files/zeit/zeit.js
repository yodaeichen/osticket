/* Zeiterfassung: Menüpunkt "Zeit" und Schnellzugriff im Ticket (von osticket-zeit eingebunden) */
(function () {
  function ready(f) { document.readyState !== 'loading' ? f() : document.addEventListener('DOMContentLoaded', f); }
  function ticketButton() {
    var old = document.getElementById('zeit-quick'); if (old) old.remove();
    var id = (location.search.match(/[?&]id=(\d+)/) || [])[1];
    if (!/\/scp\/tickets\.php$/.test(location.pathname) || !id) return;
    var a = document.createElement('a');
    a.id = 'zeit-quick'; a.href = 'zeit.php?tid=' + id; a.textContent = '⏱ Zeit buchen';
    a.style.cssText = 'position:fixed;right:12px;bottom:14px;z-index:9999;background:#1f4e79;color:#fff;padding:11px 16px;border-radius:24px;box-shadow:0 2px 8px rgba(0,0,0,.35);text-decoration:none;font-size:14px';
    document.body.appendChild(a);
  }
  ready(function () {
    var nav = document.getElementById('nav');
    if (nav && !nav.querySelector('a[href$="zeit.php"]')) {
      var onZeit = /\/scp\/zeit\.php$/.test(location.pathname);
      var li = document.createElement('li'); li.className = onZeit ? 'active' : 'inactive';
      var a = document.createElement('a'); a.href = 'zeit.php'; a.textContent = 'Zeit'; li.appendChild(a); nav.appendChild(li);
      if (onZeit) [].forEach.call(nav.children, function (x) { if (x !== li) { x.classList.remove('active'); x.classList.add('inactive'); } });
    }
    ticketButton();
    if (window.jQuery) window.jQuery(document).on('pjax:end', ticketButton);
  });
})();
