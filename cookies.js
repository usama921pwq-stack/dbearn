// Change this one line to your real email address:
var CONTACT = 'PUT-YOUR-EMAIL@gmail.com';
(function () {
  var KEY = 'cookie-choice', choice = null;
  try { choice = localStorage.getItem(KEY); } catch (e) {}
  // until the visitor accepts, ask Google for non-personalised ads only
  window.adsbygoogle = window.adsbygoogle || [];
  if (choice !== 'accept') window.adsbygoogle.requestNonPersonalizedAds = 1;
  window.cookieReset = function () { try { localStorage.removeItem(KEY); } catch (e) {} location.reload(); };
  function ready() {
    document.querySelectorAll('.mail').forEach(function (a) { a.textContent = CONTACT; a.href = 'mailto:' + CONTACT; });
    if (choice) return;
    var box = document.createElement('div');
    box.setAttribute('role', 'dialog');
    box.style.cssText = 'position:fixed;left:12px;right:12px;bottom:12px;z-index:99999;max-width:640px;margin:auto;background:#1b1b1b;color:#eee;border:1px solid #f5c542;border-radius:14px;padding:14px;font:14px/1.5 system-ui,sans-serif';
    box.innerHTML = 'We use cookies to run this site and show ads. See our <a href="/privacy.html" style="color:#f5c542">Privacy Policy</a>.<div style="margin-top:10px;display:flex;gap:8px"></div>';
    [['Accept cookies', 'accept'], ['Reject', 'reject']].forEach(function (b) {
      var btn = document.createElement('button');
      btn.textContent = b[0];
      btn.style.cssText = 'flex:1;padding:10px;border-radius:10px;border:0;font-weight:700;background:' + (b[1] === 'accept' ? '#f5c542;color:#221800' : '#333;color:#eee');
      btn.onclick = function () { try { localStorage.setItem(KEY, b[1]); } catch (e) {} box.remove(); if (b[1] === 'accept') location.reload(); };
      box.lastChild.appendChild(btn);
    });
    document.body.appendChild(box);
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', ready); else ready();
})();
