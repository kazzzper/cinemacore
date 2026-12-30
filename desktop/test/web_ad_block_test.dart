import 'package:flutter_test/flutter_test.dart';

import 'package:cinemacore_desktop/core/web_ad_block.dart';

void main() {
  test('ad hosts, subdomains, rotating .cfd hosts and ad paths are blocked', () {
    expect(isBlockedUrl('https://histats.com/script.js'), isTrue);
    expect(isBlockedUrl('https://cdn.histats.com/script.js'), isTrue);
    expect(isBlockedUrl('https://anything.random.cfd/pop.js'), isTrue);
    expect(isBlockedUrl('https://adnxs.com/ads/banner'), isTrue);
    expect(isBlockedUrl('https://example.com/ads/video.js'), isTrue);
    expect(isBlockedUrl('https://example.com/banner/img.png'), isTrue);
    expect(isBlockedUrl('https://example.com/disable-devtool.js'), isTrue);
    expect(isBlockedUrl('javascript:alert(1)'), isTrue);
    expect(isBlockedUrl('https://movieboxhd.net/detail/dune'), isFalse);
    expect(isBlockedUrl('https://h5-api.aoneroom.com/play/info'), isFalse);
  });

  test('site comparison uses the last two labels', () {
    expect(sameSite('h5-api.aoneroom.com', 'movieboxhd.net'), isFalse);
    expect(sameSite('api.example.com', 'cdn.example.com'), isTrue);
    expect(sameSite('example.com', 'example.com'), isTrue);
  });

  test('navigation stays on the embed until playback starts, then denies off-site', () {
    const embed = 'https://player.streamhype.example/embed/abc';
    expect(
      allowWebNavigation('https://player.streamhype.example/embed/abc?t=2', embedUrl: embed),
      isTrue,
    );
    expect(
      allowWebNavigation('https://histats.com/x', embedUrl: embed),
      isFalse,
    );
    expect(
      allowWebNavigation('https://ads.example.com/popunder', embedUrl: embed),
      isFalse,
    );
    expect(
      allowWebNavigation('https://other.example/redirect', embedUrl: embed, playbackStarted: false),
      isTrue,
    );
    expect(
      allowWebNavigation('https://other.example/redirect', embedUrl: embed, playbackStarted: true),
      isFalse,
    );
    expect(
      allowWebNavigation('https://cdn.streamhype.example/media', embedUrl: embed, playbackStarted: true),
      isTrue,
    );
  });

  test('injected script stubs pop-ups, blocks hosts and reports progress', () {
    final script = webAdBlockScript(startAt: 42.5);
    expect(script, contains('window.open'));
    expect(script, contains('jokeconnect.com'));
    expect(script, contains('histats.com'));
    expect(script, contains('desktopWebview.postMessage'));
    expect(script, contains("post('progress'"));
    expect(script, contains('var start = 42.500;'));
  });
}
