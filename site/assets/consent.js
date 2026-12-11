// Cookie consent for sonnatracer.com.
// Google Tag Manager (and the Google Analytics it carries) is only loaded after the visitor
// presses Accept. Decline, or no answer, means nothing from Google is loaded at all.
// The answer is kept in this browser for a year; "Cookie settings" in the footer reopens it.
(function () {
  var GTM_ID = 'GTM-MKCBZ9F5';
  var KEY = 'sonna-tracer-consent';
  var YEAR = 365 * 24 * 60 * 60 * 1000;
  var loaded = false;

  function read() {
    try {
      var saved = JSON.parse(localStorage.getItem(KEY) || 'null');
      if (saved && (saved.v === 'yes' || saved.v === 'no') && Date.now() - saved.t < YEAR) return saved.v;
    } catch (e) {}
    return null;
  }

  function write(v) {
    try { localStorage.setItem(KEY, JSON.stringify({ v: v, t: Date.now() })); } catch (e) {}
  }

  window.dataLayer = window.dataLayer || [];
  function gtag() { window.dataLayer.push(arguments); }

  function loadTags() {
    if (loaded) return;
    loaded = true;
    // Analytics only: nothing for adverts, ever.
    gtag('consent', 'default', {
      ad_storage: 'denied', ad_user_data: 'denied', ad_personalization: 'denied',
      analytics_storage: 'granted'
    });
    window.dataLayer.push({ 'gtm.start': new Date().getTime(), event: 'gtm.js' });
    var s = document.createElement('script');
    s.async = true;
    s.src = 'https://www.googletagmanager.com/gtm.js?id=' + GTM_ID;
    document.head.appendChild(s);
  }

  // Taking consent back: stop Analytics and remove its cookies from this site.
  function withdraw() {
    if (loaded) gtag('consent', 'update', { analytics_storage: 'denied' });
    var host = location.hostname.replace(/^www\./, '');
    document.cookie.split(';').forEach(function (c) {
      var name = c.split('=')[0].trim();
      if (name === '_ga' || name.indexOf('_ga_') === 0 || name === '_gid' || name === '_gat') {
        ['', '; domain=' + host, '; domain=.' + host].forEach(function (d) {
          document.cookie = name + '=; expires=Thu, 01 Jan 1970 00:00:00 GMT; path=/' + d;
        });
      }
    });
  }

  var css = '' +
    '.cc{position:fixed;left:16px;right:16px;bottom:16px;z-index:1000;max-width:560px;margin:0 auto;' +
    'background:#0a1f16;color:#faf7ef;border:1px solid #24493a;border-radius:16px;padding:18px 20px;' +
    'box-shadow:0 12px 40px rgba(0,0,0,.28);font:15px/1.5 "Inter Tight",system-ui,-apple-system,sans-serif}' +
    '.cc p{margin:0 0 14px}.cc a{color:#bbf132;text-underline-offset:3px}' +
    '.cc .row{display:flex;gap:10px}' +
    '.cc button{flex:1;min-height:44px;border-radius:999px;font-weight:700;font-size:15px;line-height:1;font-family:inherit;cursor:pointer;' +
    'border:1px solid #faf7ef;background:transparent;color:#faf7ef}' +
    '.cc button:focus-visible{outline:2px solid #bbf132;outline-offset:2px}' +
    '[data-consent-open]{background:none;border:0;padding:0;color:inherit;font:inherit;cursor:pointer;' +
    'text-decoration:underline;text-underline-offset:3px}';

  function show() {
    if (document.getElementById('cc')) return;
    if (!document.getElementById('cc-style')) {
      var st = document.createElement('style');
      st.id = 'cc-style';
      st.textContent = css;
      document.head.appendChild(st);
    }
    var box = document.createElement('div');
    box.className = 'cc';
    box.id = 'cc';
    box.setAttribute('role', 'dialog');
    box.setAttribute('aria-label', 'Cookies');
    box.innerHTML =
      '<p>May we use Google Analytics to count visits and see which pages help? It sets cookies in your browser. ' +
      'Nothing is used for adverts. <a href="/privacy#website">More in our privacy policy</a>.</p>' +
      '<div class="row"><button type="button" data-v="no">Decline</button>' +
      '<button type="button" data-v="yes">Accept</button></div>';
    box.addEventListener('click', function (e) {
      var v = e.target && e.target.getAttribute && e.target.getAttribute('data-v');
      if (!v) return;
      var before = read();
      write(v);
      box.remove();
      if (v === 'yes') loadTags();
      else if (before === 'yes' || loaded) withdraw();
    });
    document.body.appendChild(box);
  }

  function start() {
    var answer = read();
    if (answer === 'yes') loadTags();
    else if (answer === null) show();
    document.addEventListener('click', function (e) {
      var t = e.target && e.target.closest && e.target.closest('[data-consent-open]');
      if (t) { e.preventDefault(); show(); }
    });
    // The footer link's style lives here too, so pages need nothing else.
    if (!document.getElementById('cc-style')) {
      var st = document.createElement('style');
      st.id = 'cc-style';
      st.textContent = css;
      document.head.appendChild(st);
    }
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start);
  else start();
})();
