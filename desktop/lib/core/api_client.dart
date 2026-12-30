// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'models.dart';

class ApiException implements Exception {
  const ApiException(
    this.message, {
    this.statusCode = 0,
    this.code = '',
    this.retryable = true,
  });

  final String message;
  final int statusCode;
  final String code;
  final bool retryable;

  bool get regionLocked => statusCode == 451 || code == 'region_locked';

  @override
  String toString() => message;
}

class _CacheEntry {
  _CacheEntry(this.data, this.expiresAt);
  final Map<String, dynamic> data;
  final DateTime expiresAt;
}

/// Thin HTTP client for the local Go `cinemacore` server (`contracts/openapi.yaml`)
/// with bounded in-memory TTL caching and clear error mapping.
class CinemacoreApiClient {
  CinemacoreApiClient({required Uri baseUri, http.Client? client})
      : base = baseUri,
        _client = client ?? http.Client();

  Uri base;
  final http.Client _client;
  final Map<String, _CacheEntry> _cache = {};
  static const int _maxCacheEntries = 128;

  Uri get baseUri => base;

  void updateBaseUri(Uri uri) {
    if (base != uri) {
      base = uri;
      clearCache();
    }
  }

  void clearCache() => _cache.clear();

  Future<Map<String, dynamic>> _getJson(
    String path, {
    Map<String, String>? query,
    Duration timeout = const Duration(seconds: 16),
    Duration cacheTtl = Duration.zero,
    bool forceRefresh = false,
  }) async {
    final resolved = base.resolve(path);
    final uri = query == null || query.isEmpty
        ? resolved
        : resolved.replace(queryParameters: {
            ...resolved.queryParameters,
            ...query,
          });
    final cacheKey = uri.toString();

    if (!forceRefresh && cacheTtl > Duration.zero) {
      final hit = _cache[cacheKey];
      if (hit != null) {
        if (DateTime.now().isBefore(hit.expiresAt)) {
          // Touch key for LRU eviction order.
          _cache.remove(cacheKey);
          _cache[cacheKey] = hit;
          return hit.data;
        }
        _cache.remove(cacheKey);
      }
    }

    final http.Response response;
    try {
      response = await _client.get(uri).timeout(timeout);
    } on TimeoutException {
      throw const ApiException(
        'The server is slow to answer. Check your connection and try again.',
      );
    } on SocketException {
      throw const ApiException(
        'Could not reach the local server. Try reconnecting in Settings.',
      );
    } on HttpException {
      throw const ApiException(
        'The local server closed the connection unexpectedly. Try again.',
      );
    } on HandshakeException {
      throw const ApiException(
        'Secure connection failed. Check your network and try again.',
      );
    } catch (_) {
      throw const ApiException(
        'Unable to reach the local server. Try again.',
      );
    }

    if (response.statusCode == 200) {
      try {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        final map = decoded is Map<String, dynamic>
            ? decoded
            : <String, dynamic>{'value': decoded};
        if (cacheTtl > Duration.zero) {
          if (_cache.length >= _maxCacheEntries) {
            _cache.remove(_cache.keys.first);
          }
          _cache[cacheKey] = _CacheEntry(map, DateTime.now().add(cacheTtl));
        }
        return map;
      } catch (_) {
        throw const ApiException(
          'The server sent an unreadable response. Try again.',
        );
      }
    }

    String code = '';
    String message = '';
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) {
        code = (decoded['code'] ?? '').toString();
        message = (decoded['message'] ?? '').toString();
      }
    } catch (_) {}

    if (response.statusCode == 451 || code == 'region_locked') {
      throw ApiException(
        message.isEmpty ? 'Not available in this region.' : message,
        statusCode: response.statusCode,
        code: 'region_locked',
        retryable: false,
      );
    }
    if (response.statusCode == 400) {
      throw ApiException(
        message.isEmpty ? 'That request is not valid.' : message,
        statusCode: response.statusCode,
        code: code,
        retryable: false,
      );
    }
    if (response.statusCode == 404) {
      throw ApiException(
        message.isEmpty ? 'This item could not be found.' : message,
        statusCode: response.statusCode,
        code: code,
        retryable: false,
      );
    }
    if (code == 'stream_unavailable') {
      throw ApiException(
        'No playable source was found for this title. Try another title or source.',
        statusCode: response.statusCode,
        code: code,
        retryable: true,
      );
    }
    throw ApiException(
      message.isEmpty
          ? 'The server could not reach the provider (HTTP ${response.statusCode}). Try again.'
          : 'The provider could not answer: $message',
      statusCode: response.statusCode,
      code: code,
      retryable: true,
    );
  }

  Future<bool> health() async {
    try {
      final res = await _client
          .get(base.resolve('/health'))
          .timeout(const Duration(seconds: 2));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<List<CatalogSection>> home({bool forceRefresh = false}) async {
    final decoded = await _getJson(
      '/v1/home',
      timeout: const Duration(seconds: 24),
      cacheTtl: const Duration(minutes: 5),
      forceRefresh: forceRefresh,
    );
    final raw = (decoded['sections'] as List<dynamic>?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(CatalogSection.fromJson)
        .toList(growable: false);
  }

  Future<List<Subject>> search(String query) async {
    final decoded = await _getJson(
      '/v1/search',
      query: {'q': query},
      cacheTtl: const Duration(minutes: 3),
    );
    final raw = (decoded['items'] as List<dynamic>?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(Subject.fromJson)
        .toList(growable: false);
  }

  Future<List<String>> suggestions(String query) async {
    final decoded = await _getJson(
      '/v1/search/suggestions',
      query: {'q': query},
      cacheTtl: const Duration(minutes: 2),
    );
    final raw = (decoded['items'] as List<dynamic>?) ?? const [];
    return raw.map((e) => e.toString()).toList(growable: false);
  }

  Future<List<String>> trending() async {
    final decoded = await _getJson(
      '/v1/search/trending',
      cacheTtl: const Duration(minutes: 10),
    );
    final raw = (decoded['items'] as List<dynamic>?) ?? const [];
    return raw.map((e) => e.toString()).toList(growable: false);
  }

  Future<Subject> detail(String id, {bool forceRefresh = false}) async {
    final decoded = await _getJson(
      '/v1/detail/${Uri.encodeComponent(id)}',
      cacheTtl: const Duration(minutes: 10),
      forceRefresh: forceRefresh,
    );
    return Subject.fromJson(decoded);
  }

  Future<List<Season>> seasons(String id) async {
    final decoded = await _getJson(
      '/v1/detail/${Uri.encodeComponent(id)}/seasons',
      cacheTtl: const Duration(minutes: 10),
    );
    final raw = (decoded['seasons'] as List<dynamic>?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(Season.fromJson)
        .toList(growable: false);
  }

  Future<List<Subject>> related(String id) async {
    final decoded = await _getJson(
      '/v1/detail/${Uri.encodeComponent(id)}/related',
      cacheTtl: const Duration(minutes: 10),
    );
    final raw = (decoded['items'] as List<dynamic>?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(Subject.fromJson)
        .toList(growable: false);
  }

  Future<PlayInfo> play(String subjectId, {int season = 0, int episode = 0}) async {
    final query = <String, String>{'subjectId': subjectId};
    if (season > 0) query['season'] = '$season';
    if (episode > 0) query['episode'] = '$episode';
    final decoded = await _getJson(
      '/v1/play',
      query: query,
      timeout: const Duration(seconds: 30),
    );
    return PlayInfo.fromJson(decoded);
  }

  Future<List<ResourceDetector>> resources({
    required String title,
    int year = 0,
    int season = 0,
    int episode = 0,
    String kind = '',
  }) async {
    final query = <String, String>{'title': title};
    if (year > 0) query['year'] = '$year';
    if (season > 0) query['season'] = '$season';
    if (episode > 0) query['episode'] = '$episode';
    if (kind.isNotEmpty) query['kind'] = kind;
    final decoded = await _getJson(
      '/v1/resources',
      query: query,
      timeout: const Duration(seconds: 40),
      cacheTtl: const Duration(minutes: 5),
    );
    final raw = (decoded['items'] as List<dynamic>?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(ResourceDetector.fromJson)
        .toList(growable: false);
  }

  Future<List<CaptionHit>> subtitleSearch(String query) async {
    final decoded = await _getJson(
      '/v1/subtitles/search',
      query: {'q': query},
      cacheTtl: const Duration(minutes: 5),
    );
    final raw = (decoded['items'] as List<dynamic>?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(CaptionHit.fromJson)
        .toList(growable: false);
  }

  Future<Ranking> rankings({String category = 'all', int page = 1}) async {
    final decoded = await _getJson(
      '/v1/rankings',
      query: {'category': category, 'page': '$page'},
      cacheTtl: const Duration(minutes: 5),
    );
    return Ranking.fromJson(decoded);
  }

  Future<Person> person(String name) async {
    final decoded = await _getJson(
      '/v1/person',
      query: {'name': name},
      cacheTtl: const Duration(minutes: 10),
    );
    return Person.fromJson(decoded);
  }

  void dispose() {
    _cache.clear();
    _client.close();
  }
}
