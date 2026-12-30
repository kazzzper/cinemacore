import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// A resolved direct file URL and the referer its host expects.
class ResolvedResource {
  const ResolvedResource({
    required this.url,
    required this.referer,
    this.totalBytes = 0,
  });

  final String url;
  final String referer;
  final int totalBytes;
}

/// Why a download gate could not be resolved, in user-facing words.
class ResourceGateException implements Exception {
  const ResourceGateException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Resolves a DownloadWella gate page on the device: GET the page, read its
/// download form, POST it, and read the direct link from the answer. The direct
/// link is bound to this device and expires, so it is never stored.
class ResourceGateResolver {
  ResourceGateResolver({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const String userAgent = 'Mozilla/5.0';
  static const Duration _timeout = Duration(seconds: 25);

  Future<ResolvedResource> resolve(String gateUrl) async {
    final gate = Uri.tryParse(gateUrl);
    if (gate == null || !gate.hasScheme || gate.host.isEmpty) {
      throw const ResourceGateException('That download page link is not valid.');
    }
    final origin = '${gate.scheme}://${gate.host}';
    final http.Response page;
    try {
      page = await _client.get(
        gate,
        headers: {'User-Agent': userAgent, 'Referer': '$origin/'},
      ).timeout(_timeout);
    } catch (_) {
      throw const ResourceGateException('The download page is not reachable right now.');
    }
    if (page.statusCode < 200 || page.statusCode >= 300) {
      throw const ResourceGateException('The download page refused the request.');
    }
    final html = utf8.decode(page.bodyBytes, allowMalformed: true);
    final gateBytes = parseFileSize(html);
    final fields = parseGateForm(html);
    if (fields == null) {
      throw const ResourceGateException('The download page has changed. Try again later.');
    }
    final referer = (fields['referer'] ?? '').trim().isNotEmpty
        ? fields['referer']!.trim()
        : '$origin/';
    final cookie = cookieHeader(page.headers['set-cookie']);
    final body = _formBody(fields);
    final http.Response answer;
    try {
      answer = await _client
          .post(
            gate,
            headers: {
              'User-Agent': userAgent,
              'Referer': referer,
              'Content-Type': 'application/x-www-form-urlencoded',
              if (cookie.isNotEmpty) 'Cookie': cookie,
            },
            body: body,
          )
          .timeout(_timeout);
    } catch (_) {
      throw const ResourceGateException('The download page did not answer. Try again.');
    }
    if (answer.statusCode < 200 || answer.statusCode >= 300) {
      throw const ResourceGateException('The download page refused the request.');
    }
    final bodyHtml = utf8.decode(answer.bodyBytes, allowMalformed: true);
    final direct = parseDirectLink(bodyHtml);
    if (direct == null) {
      throw const ResourceGateException(
        'The direct download link is not available. Try again later.',
      );
    }
    final total = gateBytes > 0 ? gateBytes : parseFileSize(bodyHtml);
    return ResolvedResource(url: direct, referer: gateUrl, totalBytes: total);
  }

  // Parsing shared with `contracts/resource-gate-vectors.json`.

  /// Reads the DownloadWella download form fields from a gate page.
  static Map<String, String>? parseGateForm(String html) {
    final form = RegExp(
      r'''<form\b[^>]*\bname\s*=\s*["']F1["'][^>]*>''',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    if (form == null) return null;
    final rest = html.substring(form.end);
    final endMatch = RegExp(r'</form>', caseSensitive: false).firstMatch(rest);
    final body = endMatch == null ? rest : rest.substring(0, endMatch.start);
    final fields = <String, String>{};
    for (final input in RegExp(r'<input\b[^>]*>', caseSensitive: false, dotAll: true)
        .allMatches(body)) {
      final tag = input.group(0)!;
      final name = _attribute(tag, 'name');
      if (name.isEmpty) continue;
      fields[name] = _unescape(_attribute(tag, 'value'));
    }
    if ((fields['op'] ?? '').isEmpty || (fields['id'] ?? '').isEmpty) return null;
    return fields;
  }

  /// Reads the direct file URL from the page the gate answers with. Only the
  /// download subdomain `/d/...` shape is accepted.
  static String? parseDirectLink(String html) {
    for (final match in RegExp(
      r'''<a\b[^>]*\bhref\s*=\s*"([^"]+)"''',
      caseSensitive: false,
      dotAll: true,
    ).allMatches(html)) {
      final raw = _unescape(match.group(1)!);
      final uri = Uri.tryParse(raw);
      if (uri == null || uri.scheme != 'https') continue;
      final host = uri.host.toLowerCase();
      if (!host.endsWith('.downloadwella.com') && !host.endsWith('.wetafiles.com')) {
        continue;
      }
      if (!uri.path.startsWith('/d/')) continue;
      return raw;
    }
    return null;
  }

  /// Reads the human-readable size beside the gate form, e.g. `"120.0 MB"`.
  static String? parseSizeLabel(String html) {
    final match = RegExp(
      r'''<span\b[^>]*\bclass\s*=\s*["'][^"']*\bstatd\b[^"']*["'][^>]*>\s*size\s*</span>\s*<span\b[^>]*>([^<]+)</span>''',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    if (match == null) return null;
    final label = _unescape(match.group(1)!).trim();
    return label.isEmpty ? null : label;
  }

  /// Exact bytes from the forum-code block, falling back to the size label.
  static int parseFileSize(String html) {
    final exact = RegExp(r'-\s*(\d+)\s*\[/URL\]', caseSensitive: false)
        .firstMatch(html);
    if (exact != null) {
      final bytes = int.tryParse(exact.group(1)!) ?? 0;
      if (bytes > 0) return bytes;
    }
    final label = parseSizeLabel(html);
    if (label == null) return 0;
    return parseHumanBytes(label) ?? 0;
  }

  /// Converts a base-1024 size label into bytes.
  static int? parseHumanBytes(String label) {
    final cleaned = label.trim();
    final match = RegExp(r'^([0-9]+(?:\.[0-9]+)?)\s*(B|KB|MB|GB|TB)$', caseSensitive: false)
        .firstMatch(cleaned);
    if (match == null) return null;
    final value = double.tryParse(match.group(1)!);
    if (value == null || value <= 0) return null;
    const powers = {'B': 0, 'KB': 1, 'MB': 2, 'GB': 3, 'TB': 4};
    final power = powers[match.group(2)!.toUpperCase()] ?? 0;
    var bytes = value;
    for (var i = 0; i < power; i++) {
      bytes *= 1024;
    }
    final rounded = bytes.round();
    return rounded > 0 ? rounded : null;
  }

  static String _formBody(Map<String, String> fields) {
    final keys = fields.keys.toList()..sort();
    return keys.map((k) => '${_encode(k)}=${_encode(fields[k]!)}').join('&');
  }

  static String _encode(String value) =>
      Uri.encodeComponent(value).replaceAll('%20', '+');

  static String cookieHeader(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    final pairs = <String>[];
    for (final match in RegExp(r'(?:^|,\s*)([^=;,\s]+)=([^;,]*)').allMatches(raw)) {
      pairs.add('${match.group(1)}=${match.group(2)}');
    }
    return pairs.join('; ');
  }

  static String _attribute(String tag, String name) {
    final match = RegExp(
      '\\b$name\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')',
      caseSensitive: false,
    ).firstMatch(tag);
    if (match == null) return '';
    return match.group(1) ?? match.group(2) ?? '';
  }

  static String _unescape(String text) => text
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');
}
