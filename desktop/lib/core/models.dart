/// Domain models mirroring `core/models/models.go` and `contracts/openapi.yaml`.
library;

int _asInt(Object? value) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}

double _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? 0;
  return 0;
}

String _asString(Object? value, [String fallback = '']) {
  if (value == null) return fallback;
  return value.toString();
}

List<String> _asStringList(Object? value) {
  if (value is List) {
    return value.map((e) => e.toString()).toList(growable: false);
  }
  return const [];
}

class CastMember {
  const CastMember({required this.name, this.role = '', this.avatar = ''});

  final String name;
  final String role;
  final String avatar;

  factory CastMember.fromJson(Map<String, dynamic> json) => CastMember(
        name: _asString(json['name']),
        role: _asString(json['role']),
        avatar: _asString(json['avatar']),
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'role': role,
        'avatar': avatar,
      };
}

class ResourceDetector {
  const ResourceDetector({
    required this.resourceId,
    required this.name,
    this.provider = '',
    this.kind = '',
    this.url = '',
    this.quality = '',
    this.size = '',
    this.season = 0,
    this.episode = 0,
  });

  final String resourceId;
  final String name;
  final String provider;
  final String kind;
  final String url;
  final String quality;
  final String size;
  final int season;
  final int episode;

  bool get isDownload => kind == 'download' && url.isNotEmpty;

  factory ResourceDetector.fromJson(Map<String, dynamic> json) => ResourceDetector(
        resourceId: _asString(json['resourceId']),
        name: _asString(json['name']),
        provider: _asString(json['provider']),
        kind: _asString(json['kind']),
        url: _asString(json['url']),
        quality: _asString(json['quality']),
        size: _asString(json['size']),
        season: _asInt(json['season']),
        episode: _asInt(json['episode']),
      );

  Map<String, dynamic> toJson() => {
        'resourceId': resourceId,
        'name': name,
        'provider': provider,
        'kind': kind,
        'url': url,
        'quality': quality,
        'size': size,
        'season': season,
        'episode': episode,
      };
}

class Subject {
  const Subject({
    required this.id,
    required this.title,
    this.poster = '',
    this.year = 0,
    this.rating = 0,
    this.kind = '',
    this.synopsis = '',
    this.genres = const [],
    this.dubs = const [],
    this.durationMinutes = 0,
    this.seasonCount = 0,
    this.cast = const [],
    this.resourceDetectors = const [],
  });

  final String id;
  final String title;
  final String poster;
  final int year;
  final double rating;
  final String kind;
  final String synopsis;
  final List<String> genres;
  final List<String> dubs;
  final int durationMinutes;
  final int seasonCount;
  final List<CastMember> cast;
  final List<ResourceDetector> resourceDetectors;

  bool get isSeries => kind == 'series' || kind == 'tv' || seasonCount > 0;

  factory Subject.fromJson(Map<String, dynamic> json) {
    final castRaw = (json['cast'] as List<dynamic>?) ?? const [];
    final resourcesRaw = (json['resourceDetectors'] as List<dynamic>?) ?? const [];
    return Subject(
      id: _asString(json['id']),
      title: _asString(json['title']),
      poster: _asString(json['poster']),
      year: _asInt(json['year']),
      rating: _asDouble(json['rating']),
      kind: _asString(json['kind']),
      synopsis: _asString(json['synopsis']),
      genres: _asStringList(json['genres']),
      dubs: _asStringList(json['dubs']),
      durationMinutes: _asInt(json['durationMinutes']),
      seasonCount: _asInt(json['seasonCount']),
      cast: castRaw
          .whereType<Map<String, dynamic>>()
          .map(CastMember.fromJson)
          .toList(growable: false),
      resourceDetectors: resourcesRaw
          .whereType<Map<String, dynamic>>()
          .map(ResourceDetector.fromJson)
          .toList(growable: false),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'poster': poster,
        'year': year,
        'rating': rating,
        'kind': kind,
        'synopsis': synopsis,
        'genres': genres,
        'dubs': dubs,
        'durationMinutes': durationMinutes,
        'seasonCount': seasonCount,
        'cast': cast.map((e) => e.toJson()).toList(growable: false),
      };
}

class CatalogSection {
  const CatalogSection({required this.title, required this.items});

  final String title;
  final List<Subject> items;

  factory CatalogSection.fromJson(Map<String, dynamic> json) {
    final raw = (json['items'] as List<dynamic>?) ?? const [];
    return CatalogSection(
      title: _asString(json['title']),
      items: raw
          .whereType<Map<String, dynamic>>()
          .map(Subject.fromJson)
          .toList(growable: false),
    );
  }
}

class Episode {
  const Episode({
    required this.subjectId,
    required this.season,
    required this.number,
    this.title = '',
    this.durationSeconds = 0,
  });

  final String subjectId;
  final int season;
  final int number;
  final String title;
  final int durationSeconds;

  factory Episode.fromJson(Map<String, dynamic> json) => Episode(
        subjectId: _asString(json['subjectId']),
        season: _asInt(json['season']),
        number: _asInt(json['number']),
        title: _asString(json['title']),
        durationSeconds: _asInt(json['durationSeconds']),
      );
}

class Season {
  const Season({required this.number, required this.episodes});

  final int number;
  final List<Episode> episodes;

  factory Season.fromJson(Map<String, dynamic> json) {
    final raw = (json['episodes'] as List<dynamic>?) ?? const [];
    return Season(
      number: _asInt(json['number']),
      episodes: raw
          .whereType<Map<String, dynamic>>()
          .map(Episode.fromJson)
          .toList(growable: false),
    );
  }
}

class StreamRendition {
  const StreamRendition({
    required this.quality,
    required this.url,
    this.size = '',
    this.cookie = '',
    this.referer = '',
    this.kind = '',
  });

  final String quality;
  final String url;
  final String size;
  final String cookie;
  final String referer;
  final String kind;

  bool get isWeb => kind == 'web';

  factory StreamRendition.fromJson(Map<String, dynamic> json) => StreamRendition(
        quality: _asString(json['quality']),
        url: _asString(json['url']),
        size: _asString(json['size']),
        cookie: _asString(json['cookie']),
        referer: _asString(json['referer']),
        kind: _asString(json['kind']),
      );
}

class SubtitleTrack {
  const SubtitleTrack({
    required this.language,
    required this.url,
    this.format = '',
  });

  final String language;
  final String url;
  final String format;

  factory SubtitleTrack.fromJson(Map<String, dynamic> json) => SubtitleTrack(
        language: _asString(json['language']),
        url: _asString(json['url']),
        format: _asString(json['format']),
      );
}

class PlayInfo {
  const PlayInfo({required this.streams, required this.subtitles});

  final List<StreamRendition> streams;
  final List<SubtitleTrack> subtitles;

  factory PlayInfo.fromJson(Map<String, dynamic> json) {
    final streamsRaw = (json['streams'] as List<dynamic>?) ?? const [];
    final subsRaw = (json['subtitles'] as List<dynamic>?) ?? const [];
    return PlayInfo(
      streams: streamsRaw
          .whereType<Map<String, dynamic>>()
          .map(StreamRendition.fromJson)
          .toList(growable: false),
      subtitles: subsRaw
          .whereType<Map<String, dynamic>>()
          .map(SubtitleTrack.fromJson)
          .toList(growable: false),
    );
  }
}

class CaptionHit {
  const CaptionHit({
    required this.lang,
    required this.url,
    this.title = '',
    this.name = '',
    this.format = '',
    this.release = '',
  });

  final String lang;
  final String url;
  final String title;
  final String name;
  final String format;
  final String release;

  factory CaptionHit.fromJson(Map<String, dynamic> json) => CaptionHit(
        lang: _asString(json['lang']),
        url: _asString(json['url']),
        title: _asString(json['title']),
        name: _asString(json['name']),
        format: _asString(json['format']),
        release: _asString(json['release']),
      );
}

class RankingCategory {
  const RankingCategory({required this.id, required this.title});

  final String id;
  final String title;

  factory RankingCategory.fromJson(Map<String, dynamic> json) => RankingCategory(
        id: _asString(json['id']),
        title: _asString(json['title']),
      );
}

class Ranking {
  const Ranking({
    required this.category,
    required this.categories,
    required this.items,
  });

  final String category;
  final List<RankingCategory> categories;
  final List<Subject> items;

  factory Ranking.fromJson(Map<String, dynamic> json) {
    final cats = (json['categories'] as List<dynamic>?) ?? const [];
    final items = (json['items'] as List<dynamic>?) ?? const [];
    return Ranking(
      category: _asString(json['category'], 'all'),
      categories: cats
          .whereType<Map<String, dynamic>>()
          .map(RankingCategory.fromJson)
          .toList(growable: false),
      items: items
          .whereType<Map<String, dynamic>>()
          .map(Subject.fromJson)
          .toList(growable: false),
    );
  }
}

class Person {
  const Person({
    required this.name,
    this.role = '',
    this.avatar = '',
    this.titles = const [],
  });

  final String name;
  final String role;
  final String avatar;
  final List<Subject> titles;

  factory Person.fromJson(Map<String, dynamic> json) {
    final rawTitles = (json['titles'] as List<dynamic>?) ?? const [];
    return Person(
      name: _asString(json['name']),
      role: _asString(json['role']),
      avatar: _asString(json['avatar']),
      titles: rawTitles
          .whereType<Map<String, dynamic>>()
          .map(Subject.fromJson)
          .toList(growable: false),
    );
  }
}
