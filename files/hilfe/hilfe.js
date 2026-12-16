/* Kontexthilfe: F1 (oder Link "Hilfe") öffnet den passenden FAQ-Bereich der Wissensdatenbank (von osticket-hilfe eingebunden) */
(function () {
  var MAP = null;
  var DEFAULTS = {   // Seite -> Suchbegriff in der Wissensdatenbank (per osticket-hilfe --set auf FAQ-Nummer oder Adresse änderbar)
    'tickets': 'Tickets', 'ticket': 'Ticket bearbeiten', 'ticket-neu': 'Neues Ticket',
    'zeit-buchen': 'Zeit buchen', 'zeit-auswertung': 'Zeitauswertung', 'zeit-projekte': 'Zeit Projekte',
    'dashboard': 'Dashboard', 'benutzer': 'Benutzer', 'aufgaben': 'Aufgaben', 'wissensdatenbank': 'Wissensdatenbank',
    'profil': 'Profil', 'agentenverzeichnis': 'Agentenverzeichnis', 'admin': 'Administration'
  };
  function pageKey() {
    var p = location.pathname.replace(/^.*\//, ''), q = location.search;
    if (p === 'tickets.php') return /[?&]id=\d+/.test(q) ? 'ticket' : (/[?&]a=open/.test(q) ? 'ticket-neu' : 'tickets');
    if (p === 'zeit.php') return /tab=report/.test(q) ? 'zeit-auswertung' : (/tab=projects/.test(q) ? 'zeit-projekte' : 'zeit-buchen');
    if (p === '' || p === 'index.php') return location.pathname.indexOf('/scp/') >= 0 ? 'dashboard' : '';
    var m = { 'users.php': 'benutzer', 'tasks.php': 'aufgaben', 'kb.php': 'wissensdatenbank', 'faq.php': 'wissensdatenbank',
      'profile.php': 'profil', 'directory.php': 'agentenverzeichnis' };
    if (m[p]) return m[p];
    return /^(admin|settings|helptopics|emails|staff|teams|departments|slas|lists|forms|apps|plugins|pages|logs|system|roles|categories|filters|queues)\w*\.php$/.test(p) ? 'admin' : p.replace(/\.php$/, '');
  }
  function target() {
    var k = pageKey(), v = MAP && MAP[k];
    if (v === undefined || v === null || v === '') v = DEFAULTS[k] || k || 'Hilfe';
    if (typeof v === 'number' || /^\d+$/.test(String(v))) return '/scp/faq.php?id=' + v;
    if (/^(https?:)?\/\//.test(String(v)) || String(v).charAt(0) === '/') return String(v);
    return '/scp/faq.php?q=' + encodeURIComponent(v);
  }
  function open() { window.open(target(), '_blank', 'noopener'); }
  function ready(f) { document.readyState !== 'loading' ? f() : document.addEventListener('DOMContentLoaded', f); }
  function link() {
    var info = document.getElementById('info');
    if (!info || info.querySelector('a.hilfe-info')) return;
    var a = document.createElement('a'); a.className = 'hilfe-info'; a.href = '#'; a.title = 'Hilfe zu dieser Seite (F1)'; a.textContent = 'Hilfe';
    a.addEventListener('click', function (e) { e.preventDefault(); open(); });
    var out = info.querySelector('a[href*="logout.php"]');
    if (out) { info.insertBefore(a, out); info.insertBefore(document.createTextNode(' | '), out); } else info.appendChild(a);
  }
  document.addEventListener('keydown', function (e) {
    if (e.key === 'F1' && !e.ctrlKey && !e.altKey && !e.shiftKey && !e.metaKey) { e.preventDefault(); open(); }
  });
  ready(function () {
    link();
    fetch('/images/hilfe/map.json?_=' + Date.now(), { credentials: 'same-origin' }).then(function (r) { return r.ok ? r.json() : {}; })
      .then(function (j) { MAP = j || {}; }).catch(function () { MAP = {}; });
    if (window.jQuery) window.jQuery(document).on('pjax:end', link);
    if (window.MutationObserver) { var t = null; new MutationObserver(function () { clearTimeout(t); t = setTimeout(link, 100); }).observe(document.body, { childList: true, subtree: true }); }
  });
})();
