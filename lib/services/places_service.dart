import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../models/place.dart';
import '../utils/format.dart';

/// A problem loading places, with a message that can be shown to the user.
class PlacesException implements Exception {
  const PlacesException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Finds real places near a point using OpenStreetMap's Overpass API (free,
/// no API key).
///
/// One request asks for every named park, beach, café, restaurant, museum,
/// gallery, cinema and similar spot around a point. Each result is
/// turned into a [Place], and the list is trimmed so no category crowds out
/// the others.
class PlacesService {
  PlacesService({http.Client? client, this.retryDelay = const Duration(seconds: 3)})
    : _client = client ?? http.Client();

  final http.Client _client;

  /// How long to wait before going through the servers a second time when
  /// they are all busy. Tests set this to zero.
  final Duration retryDelay;

  /// Public Overpass servers, tried in order. The main one is often
  /// overloaded, so when it says it's busy (or doesn't answer) we ask the
  /// next mirror instead of failing straight away.
  static final List<Uri> _endpoints = <Uri>[
    Uri.https('overpass-api.de', '/api/interpreter'),
    Uri.https('overpass.kumi.systems', '/api/interpreter'),
    Uri.https('overpass.private.coffee', '/api/interpreter'),
  ];

  /// HTTP codes that mean "this server is busy", so another one may work.
  static const Set<int> _busyCodes = <int>{429, 502, 503, 504};

  /// Overpass asks apps to identify themselves.
  static const Map<String, String> _headers = <String, String>{
    'User-Agent': 'Wayfarer/1.0 (CSCI 3101U student project)',
  };

  static const int radiusMetres = 5000;

  /// Places to eat are searched closer in: a city centre has hundreds of
  /// them, which would make the answer slow and huge.
  static const int foodRadiusMetres = 2000;

  /// The most places kept per category, nearest first.
  static const int perCategory = 20;

  /// OpenStreetMap tag values we treat as outings, grouped by tag key, with
  /// the category and the friendly "kind" label each one gets.
  static const Map<String, Map<String, (PlaceCategory, String)>> _kinds =
      <String, Map<String, (PlaceCategory, String)>>{
        'leisure': <String, (PlaceCategory, String)>{
          'park': (PlaceCategory.outdoors, 'Park'),
          'nature_reserve': (PlaceCategory.outdoors, 'Nature reserve'),
          'garden': (PlaceCategory.outdoors, 'Garden'),
          'beach_resort': (PlaceCategory.outdoors, 'Beach'),
          'ice_rink': (PlaceCategory.fun, 'Ice rink'),
          'bowling_alley': (PlaceCategory.fun, 'Bowling'),
          'amusement_arcade': (PlaceCategory.fun, 'Arcade'),
          'water_park': (PlaceCategory.fun, 'Water park'),
          'miniature_golf': (PlaceCategory.fun, 'Mini golf'),
          'escape_game': (PlaceCategory.fun, 'Escape room'),
        },
        'natural': <String, (PlaceCategory, String)>{'beach': (PlaceCategory.outdoors, 'Beach')},
        'tourism': <String, (PlaceCategory, String)>{
          'viewpoint': (PlaceCategory.outdoors, 'Lookout'),
          'museum': (PlaceCategory.culture, 'Museum'),
          'gallery': (PlaceCategory.culture, 'Gallery'),
          'attraction': (PlaceCategory.culture, 'Attraction'),
          'zoo': (PlaceCategory.fun, 'Zoo'),
          'theme_park': (PlaceCategory.fun, 'Theme park'),
          'aquarium': (PlaceCategory.fun, 'Aquarium'),
        },
        'amenity': <String, (PlaceCategory, String)>{
          'restaurant': (PlaceCategory.food, 'Restaurant'),
          'cafe': (PlaceCategory.food, 'Café'),
          'theatre': (PlaceCategory.culture, 'Theatre'),
          'arts_centre': (PlaceCategory.culture, 'Arts centre'),
          'cinema': (PlaceCategory.fun, 'Cinema'),
        },
      };

  /// Places within [radiusMetres] of the point, nearest first within each
  /// category. Throws a [PlacesException] with a user-friendly message.
  Future<List<Place>> nearby(double latitude, double longitude) async {
    final http.Response res = await _post(_query(latitude, longitude));

    try {
      final Map<String, dynamic> body = jsonDecode(res.body) as Map<String, dynamic>;
      final List<dynamic> elements = (body['elements'] as List<dynamic>?) ?? <dynamic>[];
      final List<Place> places = <Place>[
        for (final dynamic e in elements) ?_toPlace(e as Map<String, dynamic>),
      ];
      return _nearestPerCategory(places, latitude, longitude);
    } on FormatException {
      throw const PlacesException('Got an unexpected answer from the places server.');
    }
  }

  /// Sends the query to each server in [_endpoints] until one answers with
  /// a 200. If they are all busy, waits [retryDelay] and goes through them
  /// once more, as the Overpass servers ask. Throws a [PlacesException]
  /// describing the last failure.
  Future<http.Response> _post(String query) async {
    PlacesException failure = const PlacesException('No internet connection.');
    for (int round = 0; round < 2; round++) {
      if (round > 0) await Future<void>.delayed(retryDelay);
      for (final Uri endpoint in _endpoints) {
        try {
          final http.Response res = await _client
              .post(endpoint, headers: _headers, body: <String, String>{'data': query})
              .timeout(const Duration(seconds: 12));
          if (res.statusCode == 200) {
            // Some mirrors answer 200 with a web page (a block or "please
            // wait" page) instead of JSON: treat that like a busy server and
            // try the next one.
            if (res.body.trimLeft().startsWith('{')) return res;
            failure = const PlacesException('Got an unexpected answer from the places server.');
            continue;
          }
          if (!_busyCodes.contains(res.statusCode)) {
            throw PlacesException('Couldn\'t load places (error ${res.statusCode}).');
          }
          failure = const PlacesException('The places servers are busy right now.');
        } on TimeoutException {
          failure = const PlacesException('OpenStreetMap took too long to answer.');
        } on PlacesException {
          rethrow;
        } on Exception {
          // No connection: another server won't help.
          throw failure;
        }
      }
    }
    throw failure;
  }

  /// One Overpass QL query covering every tag in [_kinds]. `nwr` searches
  /// points, outlines and relations; `out center` gives outlines (like
  /// parks) a single centre point we can put on the map.
  ///
  /// Each line searches a box around the point rather than a circle: boxes
  /// are by far the fastest search Overpass offers, which matters on the
  /// free public servers.
  String _query(double lat, double lon) {
    final StringBuffer q = StringBuffer('[out:json][timeout:12];(');
    _kinds.forEach((String key, Map<String, (PlaceCategory, String)> kinds) {
      // One search line per category, so food can use a smaller radius.
      for (final PlaceCategory category in PlaceCategory.values) {
        final List<String> values = <String>[
          for (final MapEntry<String, (PlaceCategory, String)> k in kinds.entries)
            if (k.value.$1 == category) k.key,
        ];
        if (values.isEmpty) continue;
        final int radius = category == PlaceCategory.food ? foodRadiusMetres : radiusMetres;
        q.write('nwr["name"]["$key"~"^(${values.join('|')})\$"](${_box(lat, lon, radius)});');
      }
    });
    q.write(');out center tags;');
    return q.toString();
  }

  String _box(double lat, double lon, int metres) {
    const double metresPerDegree = 111320;
    final double dLat = metres / metresPerDegree;
    final double dLon = metres / (metresPerDegree * math.cos(lat * math.pi / 180));
    String f(double v) => v.toStringAsFixed(5);
    return '${f(lat - dLat)},${f(lon - dLon)},${f(lat + dLat)},${f(lon + dLon)}';
  }

  Place? _toPlace(Map<String, dynamic> e) {
    final Map<String, dynamic> tags = (e['tags'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    final String? name = tags['name'] as String?;
    final Map<String, dynamic>? centre = e['center'] as Map<String, dynamic>?;
    final num? lat = (e['lat'] ?? centre?['lat']) as num?;
    final num? lon = (e['lon'] ?? centre?['lon']) as num?;
    if (name == null || lat == null || lon == null) return null;

    (PlaceCategory, String)? match;
    for (final MapEntry<String, Map<String, (PlaceCategory, String)>> entry in _kinds.entries) {
      match = entry.value[tags[entry.key]];
      if (match != null) break;
    }
    if (match == null) return null;
    final (PlaceCategory category, String kind) = match;

    return Place(
      id: 'osm-${e['type']}-${e['id']}',
      name: name,
      category: category,
      kind: kind,
      latitude: lat.toDouble(),
      longitude: lon.toDouble(),
      description: _description(tags, kind),
      address: _address(tags),
      openingHours: (tags['opening_hours'] as String?) ?? '',
      website: (tags['website'] ?? tags['contact:website'] ?? '') as String,
    );
  }


  String _description(Map<String, dynamic> tags, String kind) {
    final String? own = tags['description'] as String?;
    if (own != null && own.isNotEmpty) return own;
    final String? cuisine = tags['cuisine'] as String?;
    if (cuisine == null || cuisine.isEmpty) return '';
    final String words = cuisine
        .split(';')
        .map((String c) => c.trim().replaceAll('_', ' '))
        .where((String c) => c.isNotEmpty)
        .join(', ');
    return words.isEmpty
        ? ''
        : '${words[0].toUpperCase()}${words.substring(1)} ${kind.toLowerCase()}';
  }

  String _address(Map<String, dynamic> tags) {
    final String street = <String?>[
      tags['addr:housenumber'] as String?,
      tags['addr:street'] as String?,
    ].whereType<String>().join(' ');
    final String? city = tags['addr:city'] as String?;
    return <String>[if (street.isNotEmpty) street, ?city].join(', ');
  }

  List<Place> _nearestPerCategory(List<Place> places, double lat, double lon) {
    double dist(Place p) => distanceKm(lat, lon, p.latitude, p.longitude);
    final Set<String> seen = <String>{};
    final List<Place> unique = places.where((Place p) => seen.add(p.id)).toList()
      ..sort((Place a, Place b) => dist(a).compareTo(dist(b)));
    return <Place>[
      for (final PlaceCategory c in PlaceCategory.values)
        ...unique.where((Place p) => p.category == c).take(perCategory),
    ];
  }
}
