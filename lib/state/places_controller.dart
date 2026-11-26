import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/place.dart';
import '../services/places_service.dart';


enum PlacesSource {
  live,
  saved,
  builtIn,
}


class PlacesController extends ChangeNotifier {
  PlacesController(this._prefs, this._service, this._builtIn) {
    _loadSaved();
  }

  static const String _kCache = 'cache.nearbyPlaces';

  final SharedPreferences _prefs;
  final PlacesService _service;
  final List<Place> _builtIn;

  late List<Place> _places;
  late PlacesSource _source;
  DateTime? _updatedAt;
  bool _loading = false;
  String? _error;

  List<Place> get places => List<Place>.unmodifiable(_places);
  PlacesSource get source => _source;

  DateTime? get updatedAt => _updatedAt;

  bool get isLoading => _loading;

  String? get error => _error;

  Future<void> refresh(double latitude, double longitude) async {
    if (_loading) return;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _places = await _service.nearby(latitude, longitude);
      _source = PlacesSource.live;
      _updatedAt = DateTime.now();
      _save();
    } on PlacesException catch (e) {
      _error = e.message;
    }
    _loading = false;
    notifyListeners();
  }

  void _save() {
    _prefs.setString(
      _kCache,
      jsonEncode(<String, dynamic>{
        'updatedAt': _updatedAt?.toIso8601String(),
        'places': _places.map((Place p) => p.toJson()).toList(),
      }),
    );
  }

  void _loadSaved() {
    _places = _builtIn;
    _source = PlacesSource.builtIn;
    final String? raw = _prefs.getString(_kCache);
    if (raw == null) return;
    try {
      final Map<String, dynamic> json = jsonDecode(raw) as Map<String, dynamic>;
      final List<Place> saved = (json['places'] as List<dynamic>)
          .map((dynamic p) => Place.fromJson(p as Map<String, dynamic>))
          .toList();
      if (saved.isEmpty) return;
      _places = saved;
      _source = PlacesSource.saved;
      final String? at = json['updatedAt'] as String?;
      _updatedAt = at == null ? null : DateTime.parse(at);
    } catch (e) {
      // A broken saved list just means starting from the built-in one.
      debugPrint('Ignoring unreadable saved places: $e');
    }
  }
}
