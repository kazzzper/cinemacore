import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:cinemacore_desktop/core/resource_gate.dart';

Map<String, dynamic> _vectors() {
  final file = File('../contracts/resource-gate-vectors.json');
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

void main() {
  final vectors = _vectors();
  final gateHtml = vectors['gate_html'] as String;
  final directHtml = vectors['direct_html'] as String;

  test('gate form parsing matches shared vectors', () {
    final fields = ResourceGateResolver.parseGateForm(gateHtml);
    expect(fields, isNotNull);
    expect(fields, equals(vectors['gate_fields']));
    expect(ResourceGateResolver.parseGateForm(directHtml), isNull);
  });

  test('direct link parsing matches shared vectors', () {
    expect(ResourceGateResolver.parseDirectLink(directHtml), vectors['direct_url']);
    expect(ResourceGateResolver.parseDirectLink(gateHtml), isNull);
  });

  test('size label and exact byte count match shared vectors', () {
    expect(ResourceGateResolver.parseSizeLabel(gateHtml), vectors['gate_size']);
    expect(ResourceGateResolver.parseFileSize(gateHtml), vectors['gate_bytes']);
    expect(ResourceGateResolver.parseHumanBytes(vectors['gate_size'] as String), 125829120);
    expect(ResourceGateResolver.parseHumanBytes('1.5 GB'), 1610612736);
    expect(ResourceGateResolver.parseHumanBytes('nonsense'), isNull);
  });

  test('direct links on other hosts or non-/d/ paths are rejected', () {
    expect(
      ResourceGateResolver.parseDirectLink(
        '<a href="https://evil.example/d/file.mkv">x</a>',
      ),
      isNull,
    );
    expect(
      ResourceGateResolver.parseDirectLink(
        '<a href="https://dwbe01.downloadwella.com/file.mkv">x</a>',
      ),
      isNull,
    );
  });

  test('resolver GETs the gate, POSTs the form and returns the direct link', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    var sawPost = false;
    var sawCookie = false;
    var sawReferer = false;
    server.listen((request) async {
      if (request.method == 'GET') {
        request.response.headers.set('content-type', 'text/html; charset=utf-8');
        request.response.headers.add('set-cookie', 'session=abc123; Path=/; HttpOnly');
        request.response.write(gateHtml);
        await request.response.close();
        return;
      }
      if (request.method == 'POST') {
        sawPost = true;
        final body = await utf8.decoder.bind(request).join();
        expect(body, contains('op=download2'));
        expect(body, contains('id=REDACTEDCODE'));
        sawCookie = request.headers.value('cookie')?.contains('session=abc123') ?? false;
        sawReferer = request.headers.value('referer') == 'https://thenkiri.com/';
        request.response.headers.set('content-type', 'text/html; charset=utf-8');
        request.response.write(directHtml);
        await request.response.close();
      }
    });

    // The stored vector points at thenkiri.com; rewrite it to the local gate
    // while keeping the same form and direct-link page.
    final resolver = ResourceGateResolver(client: http.Client());
    final gateUrl = 'http://127.0.0.1:${server.port}/gate';
    // Direct resolution checks the gate origin only for Referer fallback; the
    // vector form has its own referer, so the local gate works.
    final result = await resolver.resolve(gateUrl);
    expect(sawPost, isTrue);
    expect(sawCookie, isTrue);
    expect(sawReferer, isTrue);
    expect(result.url, vectors['direct_url']);
    expect(result.referer, gateUrl);
    expect(result.totalBytes, vectors['gate_bytes']);
  });

  test('a non-download gate page produces a readable error', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((request) async {
      request.response.statusCode = 200;
      request.response.write('<html><body>changed page</body></html>');
      await request.response.close();
    });
    final resolver = ResourceGateResolver(client: http.Client());
    await expectLater(
      resolver.resolve('http://127.0.0.1:${server.port}/gate'),
      throwsA(
        isA<ResourceGateException>().having(
          (e) => e.message,
          'message',
          contains('changed'),
        ),
      ),
    );
  });
}
