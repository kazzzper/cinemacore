/// Ad-block rules and document-start stubs for KindWeb embeds, ported from the
/// Android `WebStreamView` and iOS `WebStreamView` rules
/// (`docs/streamhype-network-map.md`).
library;

/// Hosts the embed's ad stack uses; blocked for navigations and pop-ups.
const Set<String> blockedHosts = {
  'histats.com',
  'dtscout.com',
  'dtscdn.com',
  'crwdcntrl.net',
  'mrktmtrcs.net',
  'adnxs.com',
  'gtcinfight.cfd',
  'juchartfardinglazybed.cfd',
  'eo145lzbx5hw2wpq.cfd',
  'jokeconnect.com',
  'doubleclick.net',
  'googlesyndication.com',
  'googleadservices.com',
  'popads.net',
  'propellerads.com',
  'onclickads.net',
  'adsterra.com',
  'exoclick.com',
  'juicyads.com',
  'trafficjunky.com',
  'hilltopads.net',
};

const List<String> adPathMarkers = [
  '/ads/',
  '/ad/',
  'popunder',
  'clickunder',
  'interstitial',
  'advert',
  '/banner',
  'sponsor',
  'disable-devtool',
  '/sbx.js',
];

/// The rotating pop-under hosts all live on `.cfd`; a wildcard beats a list.
bool isBlockedHost(String host) {
  final lower = host.toLowerCase();
  if (lower.endsWith('.cfd')) return true;
  for (final blocked in blockedHosts) {
    if (lower == blocked || lower.endsWith('.$blocked')) return true;
  }
  return false;
}

bool isAdPath(String path) {
  final lower = path.toLowerCase();
  return adPathMarkers.any(lower.contains);
}

bool isBlockedUrl(String rawUrl) {
  final uri = Uri.tryParse(rawUrl);
  if (uri == null) return true;
  if (uri.scheme != 'http' && uri.scheme != 'https') return true;
  if (isBlockedHost(uri.host)) return true;
  if (isAdPath(uri.path)) return true;
  final full = '${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}';
  return isAdPath(full);
}

/// Two hosts share a site when their last two labels match.
String site(String host) {
  final labels = host.toLowerCase().split('.').where((p) => p.isNotEmpty).toList();
  if (labels.length <= 2) return labels.join('.');
  return labels.sublist(labels.length - 2).join('.');
}

bool sameSite(String hostA, String hostB) =>
    hostA.isNotEmpty && hostB.isNotEmpty && site(hostA) == site(hostB);

/// Whether a main-frame navigation may proceed.
///
/// Ad hosts, ad paths and non-web schemes are denied. After the embed reports
/// playback, a navigation to another site has no legitimate purpose left.
bool allowWebNavigation(
  String targetUrl, {
  required String embedUrl,
  bool playbackStarted = false,
}) {
  final target = Uri.tryParse(targetUrl);
  if (target == null) return false;
  if (target.scheme != 'http' && target.scheme != 'https') return false;
  if (isBlockedUrl(targetUrl)) return false;
  if (playbackStarted) {
    final embedHost = Uri.tryParse(embedUrl)?.host ?? '';
    if (!sameSite(target.host, embedHost)) return false;
  }
  return true;
}

/// Document-start script injected into the KindWeb webview.
///
/// Stubs pop-unders and anti-devtools scripts, blocks known ad hosts inside
/// the page's own fetch/XHR calls, seeks to [startAt] when resuming, and
/// reports video progress to Dart through `window.desktopWebview.postMessage`.
String webAdBlockScript({double? startAt}) {
  final seconds = (startAt ?? 0).clamp(0, double.infinity).toStringAsFixed(3);
  final hosts = blockedHosts.map((h) => "'$h'").join(',');
  return '''
(function () {
  try { window.open = function () { return null; }; } catch (e) {}
  try {
    Object.defineProperty(window, 'open', {
      value: function () { return null; },
      writable: true,
      configurable: true
    });
  } catch (e) {}
  try {
    if (window.top !== window.self) {
      window.open = function () { return null; };
    }
  } catch (e) {}

  var BLOCKED = [$hosts];
  function blockedHost(host) {
    host = (host || '').toLowerCase();
    if (host.slice(-4) === '.cfd') return true;
    for (var i = 0; i < BLOCKED.length; i++) {
      var b = BLOCKED[i];
      if (host === b || host.slice(-(b.length + 1)) === '.' + b) return true;
    }
    return false;
  }
  try {
    var realFetch = window.fetch;
    if (realFetch) {
      window.fetch = function (input, init) {
        try {
          var raw = (typeof input === 'string') ? input : (input && input.url) || '';
          var u = new URL(raw, location.href);
          if (blockedHost(u.hostname)) {
            return Promise.reject(new Error('blocked'));
          }
        } catch (e) {}
        return realFetch.apply(this, arguments);
      };
    }
  } catch (e) {}
  try {
    var realOpen = XMLHttpRequest.prototype.open;
    XMLHttpRequest.prototype.open = function (method, url) {
      try {
        var u = new URL(url, location.href);
        if (blockedHost(u.hostname)) throw new Error('blocked');
      } catch (e) {
        if (e && e.message === 'blocked') throw e;
      }
      return realOpen.apply(this, arguments);
    };
  } catch (e) {}

  function post(name, data) {
    try {
      if (window.desktopWebview && window.desktopWebview.postMessage) {
        window.desktopWebview.postMessage(name, data);
      }
    } catch (e) {}
  }

  var start = $seconds;
  var settled = !(start > 0);
  var watched = null;
  var deadline = Date.now() + 30000;
  function activeVideo() {
    var list = document.querySelectorAll('video');
    for (var i = 0; i < list.length; i++) {
      if (list[i].readyState > 0) return list[i];
    }
    return null;
  }
  function settle() { settled = true; }
  function trySeek() {
    var v = activeVideo();
    if (v && v !== watched) {
      watched = v;
      if (start > 0) {
        settled = false;
        deadline = Date.now() + 30000;
      }
    }
    if (settled || !v) return;
    if (Date.now() > deadline) { settle(); return; }
    if (!isFinite(v.duration) || v.duration <= 0) return;
    if (start >= v.duration - 10) { settle(); return; }
    if (v.currentTime >= start - 2) { settle(); return; }
    try { v.currentTime = start; } catch (e) { settle(); }
  }
  function report(v) {
    if (!v || !isFinite(v.duration) || v.duration <= 0 || v.currentTime <= 0) return;
    post('progress', { p: v.currentTime, d: v.duration });
  }
  var events = ['loadedmetadata', 'loadeddata', 'durationchange',
                'canplay', 'playing', 'timeupdate'];
  for (var i = 0; i < events.length; i++) {
    document.addEventListener(events[i], trySeek, true);
  }
  document.addEventListener('playing', function () { post('playing', true); }, true);
  document.addEventListener('pause', function () { report(activeVideo()); }, true);
  var watchUntil = Date.now() + 30000;
  var poll = setInterval(function () {
    trySeek();
    if (Date.now() > watchUntil) clearInterval(poll);
  }, 400);
  setInterval(function () {
    var v = activeVideo();
    if (v && !v.paused) report(v);
  }, 3000);
})();
''';
}
