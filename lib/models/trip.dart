import 'package:flutter/material.dart';

import 'place.dart';


const List<Color> tripColors = <Color>[
  Color(0xFF2B5BA8),
  Color(0xFF00897B),
  Color(0xFF6A4FB3),
  Color(0xFFE0663A),
  Color(0xFFC2185B),
  Color(0xFF5D7A2E),
];


DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);


int daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;


class TripStop {
  const TripStop({
    required this.id,
    required this.title,
    required this.date,
    required this.minutes,
    this.place,
    this.note = '',
    this.legacyPlaceId,
  });

  final String id;
  final String title;
  final DateTime date;
  final int minutes;
  final Place? place;
  final String note;


  final String? legacyPlaceId;

  TimeOfDay get time => TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);

  TripStop withPlace(Place? newPlace) =>
      TripStop(id: id, title: title, date: date, minutes: minutes, place: newPlace, note: note);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'date': date.toIso8601String(),
    'minutes': minutes,
    'place': place?.toJson(),
    'note': note,
  };

  factory TripStop.fromJson(Map<String, dynamic> json) => TripStop(
    id: json['id'] as String,
    title: json['title'] as String,
    date: DateTime.parse(json['date'] as String),
    minutes: json['minutes'] as int,
    place: json['place'] == null ? null : Place.fromJson(json['place'] as Map<String, dynamic>),
    note: (json['note'] as String?) ?? '',
    legacyPlaceId: json['placeId'] as String?,
  );
}

class Trip {
  const Trip({
    required this.id,
    required this.name,
    required this.destination,
    required this.startDate,
    required this.endDate,
    this.notes = '',
    this.colorIndex = 0,
    this.reminder = true,
    this.stops = const <TripStop>[],
  });

  final String id;
  final String name;
  final String destination;
  final DateTime startDate;
  final DateTime endDate;
  final String notes;
  final int colorIndex;


  final bool reminder;
  final List<TripStop> stops;

  Color get color => tripColors[colorIndex % tripColors.length];


  int get dayCount => daysBetween(startDate, endDate) + 1;


  List<DateTime> get days => List<DateTime>.generate(
    dayCount,
    (int i) => DateTime(startDate.year, startDate.month, startDate.day + i),
  );

  bool get isPast => dateOnly(endDate).isBefore(dateOnly(DateTime.now()));

  bool get isOngoing {
    final DateTime today = dateOnly(DateTime.now());
    return !today.isBefore(dateOnly(startDate)) && !today.isAfter(dateOnly(endDate));
  }

  List<TripStop> stopsOn(DateTime day) {
    final List<TripStop> list =
        stops.where((TripStop s) => DateUtils.isSameDay(s.date, day)).toList()
          ..sort((TripStop a, TripStop b) => a.minutes.compareTo(b.minutes));
    return list;
  }

  List<TripStop> get orderedStops => <TripStop>[for (final DateTime day in days) ...stopsOn(day)];

  Trip copyWith({
    String? name,
    String? destination,
    DateTime? startDate,
    DateTime? endDate,
    String? notes,
    int? colorIndex,
    bool? reminder,
    List<TripStop>? stops,
  }) {
    return Trip(
      id: id,
      name: name ?? this.name,
      destination: destination ?? this.destination,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      notes: notes ?? this.notes,
      colorIndex: colorIndex ?? this.colorIndex,
      reminder: reminder ?? this.reminder,
      stops: stops ?? this.stops,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'destination': destination,
    'startDate': startDate.toIso8601String(),
    'endDate': endDate.toIso8601String(),
    'notes': notes,
    'colorIndex': colorIndex,
    'reminder': reminder,
    'stops': stops.map((TripStop s) => s.toJson()).toList(),
  };

  factory Trip.fromJson(Map<String, dynamic> json) => Trip(
    id: json['id'] as String,
    name: json['name'] as String,
    destination: json['destination'] as String,
    startDate: DateTime.parse(json['startDate'] as String),
    endDate: DateTime.parse(json['endDate'] as String),
    notes: (json['notes'] as String?) ?? '',
    colorIndex: (json['colorIndex'] as int?) ?? 0,
    reminder: (json['reminder'] as bool?) ?? true,
    stops: ((json['stops'] as List<dynamic>?) ?? <dynamic>[])
        .map((dynamic s) => TripStop.fromJson(s as Map<String, dynamic>))
        .toList(),
  );
}

String newId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);
