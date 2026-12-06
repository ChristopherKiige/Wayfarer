import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wayfarer/data/sample_data.dart';
import 'package:wayfarer/main.dart';
import 'package:wayfarer/models/place.dart';
import 'package:wayfarer/models/trip.dart';
import 'package:wayfarer/screens/settings_screen.dart';
import 'package:wayfarer/screens/trip_detail_screen.dart';
import 'package:wayfarer/screens/trip_form_screen.dart';
import 'package:wayfarer/services/location_service.dart';
import 'package:wayfarer/services/places_service.dart';
import 'package:wayfarer/widgets/place_card.dart';
import 'package:wayfarer/state/app_state.dart';
import 'package:wayfarer/state/settings_controller.dart';

/// Stands in for OpenStreetMap so tests never use the network: always
/// "finds" the sample places.
class _FakePlacesService extends PlacesService {
  @override
  Future<List<Place>> nearby(double latitude, double longitude) async => samplePlaces;
}

/// A places service whose server is always down.
class _OfflinePlacesService extends PlacesService {
  @override
  Future<List<Place>> nearby(double latitude, double longitude) async =>
      throw const PlacesException('No internet connection.');
}

/// Records where places were looked up, so tests can check the location used.
class _RecordingPlacesService extends PlacesService {
  final List<(double, double)> lookups = <(double, double)>[];

  @override
  Future<List<Place>> nearby(double latitude, double longitude) async {
    lookups.add((latitude, longitude));
    return samplePlaces;
  }
}

/// A phone with location turned off.
class _NoLocation extends LocationService {
  const _NoLocation();

  @override
  Future<({double latitude, double longitude})> current({bool ask = true}) async =>
      throw const LocationException('Location is turned off on this device.');
}

/// A phone that is at a fixed spot.
class _FixedLocation extends LocationService {
  const _FixedLocation(this.latitude, this.longitude);

  final double latitude;
  final double longitude;

  @override
  Future<({double latitude, double longitude})> current({bool ask = true}) async =>
      (latitude: latitude, longitude: longitude);
}

Future<AppState> _freshState({PlacesService? places, LocationService? location}) async {
  // In-memory storage, so tests never touch real device data.
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final AppState app = await AppState.load(
    placesService: places ?? _FakePlacesService(),
    location: location ?? const _NoLocation(),
  );
  await app.places.refresh(homeLatitude, homeLongitude);
  return app;
}

Future<AppState> _reloadState() async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  return AppState.load(placesService: _FakePlacesService(), location: const _NoLocation());
}

Future<void> _scrollTo(WidgetTester tester, Finder target, Finder screen) async {
  await tester.scrollUntilVisible(
    target,
    180,
    scrollable: find.descendant(of: screen, matching: find.byType(Scrollable)).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('App launches on Discover with sample places', (WidgetTester tester) async {
    await tester.pumpWidget(WayfarerApp(state: await _freshState()));
    await tester.pump();

    expect(find.text('Wayfarer'), findsOneWidget);
    expect(find.text('Canadian Automotive Museum'), findsOneWidget);
  });

  testWidgets('Searching filters the place list', (WidgetTester tester) async {
    await tester.pumpWidget(WayfarerApp(state: await _freshState()));
    await tester.pump();

    await tester.enterText(find.byType(TextField).first, 'museum');
    await tester.pump();

    expect(find.text('Canadian Automotive Museum'), findsOneWidget);
    expect(find.text('Lakeview Park'), findsNothing);
  });

  testWidgets('New trip form shows validation errors when empty', (WidgetTester tester) async {
    await tester.pumpWidget(WayfarerApp(state: await _freshState()));
    await tester.pump();

    await tester.tap(find.text('New trip'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Create trip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create trip'));
    await tester.pump();

    expect(find.text('Please name your trip'), findsOneWidget);
    expect(find.text('Pick your trip dates'), findsOneWidget);
  });

  testWidgets('Deleting a trip and Undo restore its stops and saved data', (
    WidgetTester tester,
  ) async {
    final AppState app = await _freshState();
    final Trip trip = app.trips.upcomingTrips.first;
    final int tripCount = app.trips.trips.length;
    await tester.pumpWidget(WayfarerApp(state: app));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trips'));
    await tester.pumpAndSettle();

    final Finder card = find.byKey(ValueKey<String>(trip.id));
    await tester.drag(card, Offset(-tester.getSize(card).width, 0));
    await tester.pumpAndSettle();

    expect(find.byKey(ValueKey<String>(trip.id)), findsNothing);
    expect(find.text('Deleted "${trip.name}"'), findsOneWidget);
    expect(app.trips.tripById(trip.id), isNull);
    expect((await _reloadState()).trips.tripById(trip.id), isNull);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(find.byKey(ValueKey<String>(trip.id)), findsOneWidget);
    expect(app.trips.trips.length, tripCount);
    expect(app.trips.tripById(trip.id)!.toJson(), trip.toJson());
    expect((await _reloadState()).trips.tripById(trip.id)!.toJson(), trip.toJson());
    expect(tester.takeException(), isNull);
  });

  testWidgets('A trip can be created through the form and date picker', (
    WidgetTester tester,
  ) async {
    final AppState app = await _freshState();
    final int tripCount = app.trips.trips.length;
    final DateTime today = dateOnly(DateTime.now());
    final DateTime start = DateTime(today.year, today.month, today.day + 2);
    final DateTime end = DateTime(today.year, today.month, today.day + 3);
    await tester.pumpWidget(WayfarerApp(state: app));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trips'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New trip'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextFormField, 'Trip name'), 'Campus afternoon');
    await tester.enterText(find.widgetWithText(TextFormField, 'Destination'), 'Oshawa');
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_calendar));
    await tester.pumpAndSettle();

    final Finder picker = find.byType(DateRangePickerDialog);
    final MaterialLocalizations labels = MaterialLocalizations.of(tester.element(picker));
    await tester.tap(find.byTooltip(labels.inputDateModeButtonLabel));
    await tester.pumpAndSettle();
    final Finder dates = find.descendant(of: picker, matching: find.byType(TextField));
    await tester.enterText(dates.first, labels.formatCompactDate(start));
    await tester.enterText(dates.last, labels.formatCompactDate(end));
    await tester.tap(find.text(labels.okButtonLabel));
    await tester.pumpAndSettle();
    expect(picker, findsNothing);

    await tester.tap(
      find.byWidgetPredicate(
        (Widget widget) => widget is Semantics && widget.properties.label == 'Colour 2',
      ),
    );
    final Finder form = find.byType(TripFormScreen);
    await _scrollTo(tester, find.byType(SwitchListTile), form);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await _scrollTo(tester, find.widgetWithText(TextFormField, 'Notes (optional)'), form);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Notes (optional)'),
      'Bring water and a camera.',
    );
    await tester.pumpAndSettle();
    await _scrollTo(tester, find.text('Create trip'), form);
    await tester.tap(find.text('Create trip'));
    await tester.pumpAndSettle();

    expect(form, findsNothing);
    expect(find.text('Campus afternoon'), findsOneWidget);
    expect(find.text('Created "Campus afternoon"'), findsOneWidget);
    expect(app.trips.trips.length, tripCount + 1);
    final Trip trip = app.trips.trips.singleWhere((Trip t) => t.name == 'Campus afternoon');
    expect(trip.destination, 'Oshawa');
    expect(trip.startDate, start);
    expect(trip.endDate, end);
    expect(trip.notes, 'Bring water and a camera.');
    expect(trip.colorIndex, 1);
    expect(trip.reminder, isFalse);
    expect((await _reloadState()).trips.tripById(trip.id)!.toJson(), trip.toJson());

    await tester.tap(find.text('Campus afternoon'));
    await tester.pumpAndSettle();
    expect(find.byType(TripDetailScreen), findsOneWidget);
    expect(find.text('Oshawa'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Settings selected in the UI survive an app-state reload', (
    WidgetTester tester,
  ) async {
    final AppState app = await _freshState();
    await tester.pumpWidget(WayfarerApp(state: app));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Teal'));
    await tester.pumpAndSettle();

    final Finder settings = find.byType(SettingsScreen);
    await _scrollTo(tester, find.byType(Slider), settings);
    final Rect slider = tester.getRect(find.byType(Slider));
    await tester.tapAt(Offset(slider.left + slider.width * 0.75, slider.center.dy));
    await tester.pumpAndSettle();
    final double textScale = app.settings.textScale;
    expect(textScale, greaterThan(1.0));

    await _scrollTo(tester, find.text('Miles'), settings);
    await tester.tap(find.text('Miles'));
    await tester.pumpAndSettle();
    await _scrollTo(tester, find.text('Fahrenheit (°F)'), settings);
    await tester.tap(find.text('Fahrenheit (°F)'));
    await tester.pumpAndSettle();
    await _scrollTo(tester, find.text('Display name'), settings);
    await tester.tap(find.text('Display name'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Suryansh');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final AppState reloaded = await _reloadState();
    expect(identical(reloaded.settings, app.settings), isFalse);
    expect(reloaded.settings.themeMode, ThemeMode.dark);
    expect(reloaded.settings.accent, AccentColor.teal);
    expect(reloaded.settings.textScale, textScale);
    expect(reloaded.settings.distanceUnit, DistanceUnit.mi);
    expect(reloaded.settings.tempUnit, TempUnit.fahrenheit);
    expect(reloaded.settings.displayName, 'Suryansh');

    await tester.pumpWidget(WayfarerApp(state: reloaded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Suryansh'), findsOneWidget);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SegmentedButton<ThemeMode>>(find.byType(SegmentedButton<ThemeMode>)).selected,
      <ThemeMode>{ThemeMode.dark},
    );
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Teal')).selected, isTrue);
    expect(Theme.of(tester.element(settings)).brightness, Brightness.dark);
    await _scrollTo(tester, find.byType(Slider), settings);
    expect(tester.widget<Slider>(find.byType(Slider)).value, textScale);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Discover keeps showing places, with a note and Retry, when offline', (
    WidgetTester tester,
  ) async {
    final AppState app = await _freshState(places: _OfflinePlacesService());
    await tester.pumpWidget(WayfarerApp(state: app));
    await tester.pumpAndSettle();

    expect(find.textContaining('No internet connection.'), findsOneWidget);
    expect(find.textContaining('built-in list'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.byType(PlaceCard), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Discover loads places around the device location when it is available', (
    WidgetTester tester,
  ) async {
    // Ontario Tech University, north Oshawa.
    final _RecordingPlacesService osm = _RecordingPlacesService();
    final AppState app = await _freshState(
      places: osm,
      location: const _FixedLocation(43.9445, -78.8965),
    );
    await tester.pumpWidget(WayfarerApp(state: app));
    await tester.pumpAndSettle();

    expect(find.text('Near you'), findsOneWidget);
    expect(osm.lookups.last, (43.9445, -78.8965));
    expect(app.location.usingDevice, isTrue);
    expect(app.location.distanceTo(samplePlaces.first), greaterThan(0));

    // The spot is remembered for the next launch.
    final AppState reloaded = await _reloadState();
    expect(reloaded.location.usingDevice, isTrue);
    expect(reloaded.location.latitude, 43.9445);
  });

  testWidgets('Without location, Discover falls back to Oshawa and offers the location button', (
    WidgetTester tester,
  ) async {
    final AppState app = await _freshState();
    await tester.pumpWidget(WayfarerApp(state: app));
    await tester.pumpAndSettle();

    expect(find.text('Near Oshawa, ON'), findsOneWidget);
    await tester.tap(find.byTooltip('Use my location'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Location is turned off on this device.'), findsOneWidget);
    expect(find.byType(PlaceCard), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Saved places keep their details after a restart', (WidgetTester tester) async {
    final AppState app = await _freshState();
    final Place museum = samplePlaces.firstWhere((Place p) => p.id == 'auto-museum');
    expect(app.trips.toggleSaved(museum), isTrue);

    final AppState reloaded = await _reloadState();
    expect(reloaded.trips.isSaved('auto-museum'), isTrue);
    expect(
      reloaded.trips.savedPlaces.singleWhere((Place p) => p.id == 'auto-museum').toJson(),
      museum.toJson(),
    );
  });

  test('Places service turns an OpenStreetMap answer into places', () async {
    final MockClient osm = MockClient((http.Request request) async {
      expect(request.url.host, 'overpass-api.de');
      expect(request.bodyFields['data'], contains('out center tags'));
      return http.Response(
        jsonEncode(<String, dynamic>{
          'elements': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'node',
              'id': 1,
              'lat': 43.90,
              'lon': -78.86,
              'tags': <String, String>{
                'name': 'Test Café',
                'amenity': 'cafe',
                'cuisine': 'coffee_shop;bakery',
                'addr:housenumber': '12',
                'addr:street': 'King St',
                'addr:city': 'Oshawa',
                'opening_hours': 'Mo-Fr 07:00-17:00',
              },
            },
            <String, dynamic>{
              'type': 'way',
              'id': 2,
              'center': <String, double>{'lat': 43.86, 'lon': -78.83},
              'tags': <String, String>{'name': 'Test Park', 'leisure': 'park'},
            },
            // No name, and a tag we don't use: both skipped.
            <String, dynamic>{
              'type': 'node',
              'id': 3,
              'lat': 43.9,
              'lon': -78.8,
              'tags': <String, String>{'amenity': 'cafe'},
            },
            <String, dynamic>{
              'type': 'node',
              'id': 4,
              'lat': 43.9,
              'lon': -78.8,
              'tags': <String, String>{'name': 'Gas station', 'amenity': 'fuel'},
            },
          ],
        }),
        200,
      );
    });

    final List<Place> places = await PlacesService(client: osm).nearby(43.8971, -78.8658);

    expect(places.map((Place p) => p.name), unorderedEquals(<String>['Test Café', 'Test Park']));
    final Place cafe = places.singleWhere((Place p) => p.name == 'Test Café');
    expect(cafe.id, 'osm-node-1');
    expect(cafe.category, PlaceCategory.food);
    expect(cafe.kind, 'Café');
    expect(cafe.description, 'Coffee shop, bakery café');
    expect(cafe.address, '12 King St, Oshawa');
    expect(cafe.openingHours, 'Mo-Fr 07:00-17:00');
    final Place park = places.singleWhere((Place p) => p.name == 'Test Park');
    expect(park.category, PlaceCategory.outdoors);
    expect(park.latitude, 43.86);
  });

  test('Places service skips a server that answers with a web page instead of JSON', () async {
    final List<String> hosts = <String>[];
    final MockClient mixed = MockClient((http.Request request) async {
      hosts.add(request.url.host);
      if (hosts.length == 1) return http.Response('<html>Please wait...</html>', 200);
      return http.Response(
        jsonEncode(<String, dynamic>{
          'elements': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'node',
              'id': 6,
              'lat': 43.9,
              'lon': -78.86,
              'tags': <String, String>{'name': 'Second Server Park', 'leisure': 'park'},
            },
          ],
        }),
        200,
      );
    });

    final List<Place> places = await PlacesService(
      client: mixed,
      retryDelay: Duration.zero,
    ).nearby(43.9, -78.9);

    expect(hosts.length, 2);
    expect(places.single.name, 'Second Server Park');
  });

  test('Places service tries a backup server when the main one is busy', () async {
    final List<String> hosts = <String>[];
    final MockClient flaky = MockClient((http.Request request) async {
      hosts.add(request.url.host);
      if (hosts.length == 1) return http.Response('Bad Gateway', 502);
      return http.Response(
        jsonEncode(<String, dynamic>{
          'elements': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'node',
              'id': 5,
              'lat': 43.9,
              'lon': -78.86,
              'tags': <String, String>{'name': 'Backup Museum', 'tourism': 'museum'},
            },
          ],
        }),
        200,
      );
    });

    final List<Place> places = await PlacesService(
      client: flaky,
      retryDelay: Duration.zero,
    ).nearby(43.9, -78.9);

    expect(hosts.length, 2);
    expect(hosts.first, 'overpass-api.de');
    expect(places.single.name, 'Backup Museum');
  });

  test('Places service explains a busy server', () async {
    final MockClient busy = MockClient((http.Request request) async => http.Response('', 429));
    expect(
      PlacesService(client: busy, retryDelay: Duration.zero).nearby(43.9, -78.9),
      throwsA(
        isA<PlacesException>().having(
          (PlacesException e) => e.message,
          'message',
          contains('busy'),
        ),
      ),
    );
  });

  test('Trip survives a JSON round trip', () {
    final Trip trip = Trip(
      id: 't1',
      name: 'Test',
      destination: 'Oshawa',
      startDate: DateTime(2026, 11, 14),
      endDate: DateTime(2026, 11, 15),
      stops: <TripStop>[
        TripStop(
          id: 's1',
          title: 'Stop',
          date: DateTime(2026, 11, 15),
          minutes: 600,
          place: samplePlaces.first,
        ),
      ],
    );
    final Trip copy = Trip.fromJson(trip.toJson());
    expect(copy.name, 'Test');
    expect(copy.dayCount, 2);
    expect(copy.stops.single.time, const TimeOfDay(hour: 10, minute: 0));
    expect(copy.stops.single.place!.toJson(), samplePlaces.first.toJson());
  });
}
