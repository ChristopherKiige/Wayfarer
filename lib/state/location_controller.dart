import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/sample_data.dart';
import '../models/place.dart';
import '../services/location_service.dart';
import '../utils/format.dart';

/// The point Discover measures distances from and loads places and weather
/// for: the phone's location when we have it, otherwise downtown Oshawa.
class LocationController extends ChangeNotifier {
  LocationController(this._prefs, this._service) {
    _restore();
  }

  static const String _key = 'cache.lastLocation';

  final SharedPreferences _prefs;
  final LocationService _service;

  double _latitude = homeLatitude;
  double _longitude = homeLongitude;
  bool _usingDevice = false;
  bool _isLocating = false;
  bool _asked = false;
  String? _problem;

  double get latitude => _latitude;
  double get longitude => _longitude;

  /// True when distances are measured from the phone's own location.
  bool get usingDevice => _usingDevice;
  bool get isLocating => _isLocating;

  /// Why the device location couldn't be used, or null.
  String? get problem => _problem;

  /// "you" or "Oshawa, ON", for "Near …" labels.
  String get label => _usingDevice ? 'you' : homeLabel;

  /// Straight-line distance in km from here to [place].
  double distanceTo(Place place) =>
      distanceKm(_latitude, _longitude, place.latitude, place.longitude);

  /// Looks up the device location. The permission dialog is shown the first
  /// time, or whenever [ask] is true (the "Use my location" button).
  /// Returns true when distances now come from the device.
  Future<bool> locate({bool ask = false}) async {
    if (_isLocating) return _usingDevice;
    _isLocating = true;
    notifyListeners();
    try {
      final ({double latitude, double longitude}) position = await _service.current(
        ask: ask || !_asked,
      );
      _latitude = position.latitude;
      _longitude = position.longitude;
      _usingDevice = true;
      _problem = null;
      await _prefs.setString(
        _key,
        jsonEncode(<String, double>{'lat': _latitude, 'lon': _longitude}),
      );
    } on LocationException catch (e) {
      _problem = e.message;
    } catch (_) {
      _problem = "Couldn't find your location.";
    } finally {
      _asked = true;
      _isLocating = false;
      notifyListeners();
    }
    return _usingDevice;
  }

  /// Starts from the last device location we found, so distances are right
  /// straight away on the next launch.
  void _restore() {
    final String? raw = _prefs.getString(_key);
    if (raw == null) return;
    try {
      final Map<String, dynamic> json = jsonDecode(raw) as Map<String, dynamic>;
      _latitude = (json['lat'] as num).toDouble();
      _longitude = (json['lon'] as num).toDouble();
      _usingDevice = true;
    } catch (_) {
      _prefs.remove(_key);
    }
  }
}
