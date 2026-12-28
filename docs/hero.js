// Hero: real listings drifting at three depths, the way jaybulb.com floats its app icons. Straight from Scrounger's own
// API. Every string is a stranger's, so textContent only. No results, no floats: the sky still stands on its own.
(function () {
  var sky = document.querySelector('.sky'); if (!sky) return;
  // x%, y%, width px, depth 1 (far) to 3 (near), tilt
  var SPOTS = [[9, 20, 190, 3, -7], [91, 22, 200, 3, 6], [8, 68, 176, 2, 5], [92, 70, 184, 3, -5], [24, 88, 168, 2, -4], [76, 89, 172, 2, 5], [27, 9, 120, 1, 6], [72, 8, 124, 1, -6], [50, 96, 130, 1, 3]];
  // wide windows: the words take the left, so the listings gather on the right like a desk of them
  if (innerWidth > 900) SPOTS = [[26, 30, 220, 3, -6], [70, 24, 210, 3, 5], [48, 52, 240, 3, -2], [20, 72, 200, 2, 6], [80, 60, 190, 2, -5], [58, 80, 210, 3, 4], [88, 86, 130, 1, -6], [46, 12, 130, 1, 7], [6, 50, 120, 1, -4]];
  var API = 'https://curbside-api.trommatic.workers.dev/api/search?city=vancouver&sort=date';
  fetch(API).then(function (r) { return r.json(); }).then(function (d) {
    var all = (d.items || []).filter(function (it) { return it.thumb && it.priceString && it.price >= 10; });
    // One seller often posts twenty things in a row: walk the page in strides, one pick per neighbourhood first.
    all = all.map(function (_, i) { return all[(i * 41) % all.length]; }).filter(function (it, i, a) { return a.indexOf(it) === i; });
    var seen = {}, items = all.filter(function (it) { var k = (it.location || '').toLowerCase(); return !seen[k] && (seen[k] = 1); });
    all.forEach(function (it) { if (items.length < SPOTS.length && items.indexOf(it) < 0) items.push(it); });
    SPOTS.forEach(function (s, i) {
      var it = items[i]; if (!it) return;
      var f = document.createElement('figure'), img = new Image(), b = document.createElement('figcaption');
      f.className = 'float d' + s[3];
      f.style.cssText = '--x:' + s[0] + '%;--y:' + s[1] + '%;--w:' + s[2] + 'px;--tilt:' + s[4] + 'deg;--dl:-' + i * 1.3 + 's';
      img.alt = ''; img.decoding = 'async'; img.src = it.thumb.replace('_300x300', '_600x450');
      img.onload = function () { f.classList.add('in'); }; img.onerror = function () { f.remove(); };
      b.textContent = it.priceString; f.append(img, b); sky.appendChild(f);
    });
  }).catch(function () {});
})();
