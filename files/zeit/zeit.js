/* Zeiterfassung: Menüpunkt "Zeit" und Schnellzugriff im Ticket (von osticket-zeit eingebunden) */
(function () {
  var onZeit = /\/scp\/zeit\.php$/.test(location.pathname);
  function ready(f) { document.readyState !== 'loading' ? f() : document.addEventListener('DOMContentLoaded', f); }

  function navItem() {
    var nav = document.getElementById('nav');
    if (!nav || nav.querySelector('li.zeit-nav')) return;
    var li = document.createElement('li'); li.className = 'zeit-nav ' + (onZeit ? 'active' : 'inactive');
    var a = document.createElement('a'); a.href = '/scp/zeit.php'; a.textContent = 'Zeit'; li.appendChild(a);
    var after = null;   // direkt hinter "Tickets" einsortieren, damit er auf dem Handy sofort sichtbar ist
    [].forEach.call(nav.children, function (x) { var l = x.querySelector && x.querySelector('a[href*="tickets.php"]'); if (l && !after) after = x; });
    if (after && after.nextSibling) nav.insertBefore(li, after.nextSibling); else nav.appendChild(li);
    if (onZeit) [].forEach.call(nav.children, function (x) { if (x !== li) { x.classList.remove('active'); x.classList.add('inactive'); } });
  }
  function infoLink() {   // zusätzlich in der Kopfzeile (neben Profil / Abmelden)
    var info = document.getElementById('info');
    if (!info || info.querySelector('a.zeit-info')) return;
    var prof = info.querySelector('a[href*="profile.php"]');
    var a = document.createElement('a'); a.className = 'zeit-info'; a.href = '/scp/zeit.php'; a.textContent = 'Zeit';
    if (prof) { info.insertBefore(a, prof); info.insertBefore(document.createTextNode(' | '), prof); } else info.appendChild(a);
  }
  function ticketButton() {
    var old = document.getElementById('zeit-quick'); if (old) old.remove();
    var id = (location.search.match(/[?&]id=(\d+)/) || [])[1];
    if (!/\/scp\/tickets\.php$/.test(location.pathname) || !id) return;
    var a = document.createElement('a');
    a.id = 'zeit-quick'; a.href = '/scp/zeit.php?tid=' + id; a.textContent = '⏱ Zeit buchen';
    a.style.cssText = 'position:fixed;right:12px;bottom:14px;z-index:9999;background:#1f4e79;color:#fff;padding:11px 16px;border-radius:24px;box-shadow:0 2px 8px rgba(0,0,0,.35);text-decoration:none;font-size:14px';
    document.body.appendChild(a);
  }
  function all() { navItem(); infoLink(); ticketButton(); }

  ready(function () {
    all();
    if (window.jQuery) window.jQuery(document).on('pjax:end', all);
    // Falls osTicket Menü oder Kopfzeile nachträglich neu aufbaut: Einträge wieder ergänzen
    if (window.MutationObserver) {
      var t = null;
      new MutationObserver(function () { clearTimeout(t); t = setTimeout(function () { navItem(); infoLink(); }, 100); })
        .observe(document.body, { childList: true, subtree: true });
    }
  });
})();
