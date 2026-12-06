import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/sample_data.dart';
import '../models/place.dart';
import '../models/trip.dart';
import '../services/notification_service.dart';

class TripStore extends ChangeNotifier {
  TripStore(this._prefs) {
    final String? raw = _prefs.getString(_kTrips);
    if (raw == null) {
      // First launch: start with sample trips so the app isn't empty.
      _trips = buildSampleTrips();
      _saved = _sampleSaved();
      _save();
    } else {
      _trips = _decode(raw);
      _saved = _loadSaved();
    }
  }

  static const String _kTrips = 'data.trips';


  static const String _kSaved = 'data.savedPlacesV2';

  static const String _kLegacySaved = 'data.savedPlaces';

  final SharedPreferences _prefs;
  late List<Trip> _trips;

  late Map<String, Place> _saved;

  List<Trip> get trips {
    final List<Trip> sorted = List<Trip>.of(_trips)
      ..sort((Trip a, Trip b) => a.startDate.compareTo(b.startDate));
    return List<Trip>.unmodifiable(sorted);
  }

  List<Trip> get upcomingTrips => trips.where((Trip t) => !t.isPast).toList();
  List<Trip> get pastTrips => trips.where((Trip t) => t.isPast).toList().reversed.toList();

  Trip? get nextTrip {
    final List<Trip> upcoming = upcomingTrips;
    return upcoming.isEmpty ? null : upcoming.first;
  }

  List<Place> get savedPlaces => List<Place>.unmodifiable(_saved.values);

  int get totalStops => _trips.fold(0, (int sum, Trip t) => sum + t.stops.length);

  Trip? tripById(String id) {
    for (final Trip t in _trips) {
      if (t.id == id) return t;
    }
    return null;
  }

  // ---- Trips ----

  /// 9 AM the day before the trip starts.
  static DateTime _reminderTime(Trip trip) {
    final DateTime start = dateOnly(trip.startDate);
    return DateTime(start.year, start.month, start.day - 1, 9);
  }

  void addTrip(Trip trip) async {
    _trips.add(trip);
    _changed();

    if (trip.reminder) {
      await NotificationService.instance.requestPermissions();
      await NotificationService.instance.scheduleTripReminder(
        id: trip.id.hashCode,
        tripTitle: trip.name,
        scheduledDate: _reminderTime(trip),
        tripStart: trip.startDate,
      );
    }
  }

  void updateTrip(Trip trip) async {
    final int i = _trips.indexWhere((Trip t) => t.id == trip.id);
    if (i == -1) return;
    final List<TripStop> kept = trip.stops
        .where(
          (TripStop s) =>
      !dateOnly(s.date).isBefore(dateOnly(trip.startDate)) &&
          !dateOnly(s.date).isAfter(dateOnly(trip.endDate)),
    )
        .toList();
    final updatedTrip = trip.copyWith(stops: kept);
    _trips[i] = updatedTrip;
    _changed();

    if (updatedTrip.reminder) {
      await NotificationService.instance.requestPermissions();
      await NotificationService.instance.scheduleTripReminder(
        id: updatedTrip.id.hashCode,
        tripTitle: updatedTrip.name,
        scheduledDate: _reminderTime(updatedTrip),
        tripStart: updatedTrip.startDate,
      );
    } else {
      await NotificationService.instance.cancelReminder(updatedTrip.id.hashCode);
    }
  }

  void removeTrip(String id) async {
    _trips.removeWhere((Trip t) => t.id == id);
    _changed();
    await NotificationService.instance.cancelReminder(id.hashCode);
  }

  // ---- Stops ----

  void addStop(String tripId, TripStop stop) {
    final Trip? trip = tripById(tripId);
    if (trip == null) return;
    _replace(trip.copyWith(stops: <TripStop>[...trip.stops, stop]));
  }

  void updateStop(String tripId, TripStop stop) {
    final Trip? trip = tripById(tripId);
    if (trip == null) return;
    _replace(
      trip.copyWith(
        stops: <TripStop>[for (final TripStop s in trip.stops) s.id == stop.id ? stop : s],
      ),
    );
  }

  void removeStop(String tripId, String stopId) {
    final Trip? trip = tripById(tripId);
    if (trip == null) return;
    _replace(trip.copyWith(stops: trip.stops.where((TripStop s) => s.id != stopId).toList()));
  }

  // ---- Saved places ----

  bool isSaved(String placeId) => _saved.containsKey(placeId);

  bool toggleSaved(Place place) {
    final bool nowSaved = _saved.remove(place.id) == null;
    if (nowSaved) _saved[place.id] = place;
    _changed();
    return nowSaved;
  }

  void resetToSamples() {
    _trips = buildSampleTrips();
    _saved = _sampleSaved();
    _changed();
  }

  // ---- Internals ----

  void _replace(Trip trip) {
    final int i = _trips.indexWhere((Trip t) => t.id == trip.id);
    if (i != -1) _trips[i] = trip;
    _changed();
  }

  void _changed() {
    _save();
    notifyListeners();
  }

  void _save() {
    _prefs.setString(_kTrips, jsonEncode(_trips.map((Trip t) => t.toJson()).toList()));
    _prefs.setString(_kSaved, jsonEncode(_saved.values.map((Place p) => p.toJson()).toList()));
  }

  static Map<String, Place> _sampleSaved() => <String, Place>{
    for (final String id in <String>['parkwood', 'lakeview-park']) id: placeById(id)!,
  };

  static List<Trip> _decode(String raw) {
    try {
      final List<dynamic> list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((dynamic e) => _upgradeStops(Trip.fromJson(e as Map<String, dynamic>)))
          .toList();
    } catch (e) {
      debugPrint('Could not read saved trips, starting fresh: $e');
      return <Trip>[];
    }
  }

  static Trip _upgradeStops(Trip trip) {
    if (!trip.stops.any((TripStop s) => s.legacyPlaceId != null)) return trip;
    return trip.copyWith(
      stops: <TripStop>[
        for (final TripStop s in trip.stops)
          s.legacyPlaceId == null ? s : s.withPlace(placeById(s.legacyPlaceId)),
      ],
    );
  }

  Map<String, Place> _loadSaved() {
    final String? raw = _prefs.getString(_kSaved);
    if (raw == null) {
      // Upgrade from the Part 2 build, which saved sample place ids.
      return <String, Place>{
        for (final String id in _prefs.getStringList(_kLegacySaved) ?? <String>[])
          if (placeById(id) case final Place p) id: p,
      };
    }
    try {
      final Iterable<Place> places = (jsonDecode(raw) as List<dynamic>).map(
        (dynamic e) => Place.fromJson(e as Map<String, dynamic>),
      );
      return <String, Place>{for (final Place p in places) p.id: p};
    } catch (e) {
      debugPrint('Could not read saved places, starting fresh: $e');
      return <String, Place>{};
    }
  }
}
