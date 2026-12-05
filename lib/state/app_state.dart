import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/sample_data.dart';
import '../services/location_service.dart';
import '../services/places_service.dart';
import '../services/weather_service.dart';
import 'location_controller.dart';
import 'places_controller.dart';
import 'settings_controller.dart';
import 'trip_store.dart';


class AppState {
  AppState._(
    SharedPreferences prefs,
    PlacesService placesService,
    LocationService locationService,
    this.weather,
  ) : settings = SettingsController(prefs),
      trips = TripStore(prefs),
      places = PlacesController(prefs, placesService, samplePlaces),
      location = LocationController(prefs, locationService);



  final SettingsController settings;
  final TripStore trips;
  final PlacesController places;
  final LocationController location;
  final WeatherService weather;


  final ValueNotifier<int> tab = ValueNotifier<int>(0);


  static const int discoverTab = 0;
  static const int tripsTab = 1;
  static const int mapTab = 2;
  static const int profileTab = 3;


  static Future<AppState> load({
    PlacesService? placesService,
    WeatherService? weather,
    LocationService? location,
  }) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return AppState._(
      prefs,
      placesService ?? PlacesService(),
      location ?? const LocationService(),
      weather ?? WeatherService(),
    );
  }
}


class AppScope extends InheritedNotifier<SettingsController> {
  AppScope({super.key, required this.state, required super.child})
    : super(notifier: state.settings);

  final AppState state;

  static AppState of(BuildContext context) {
    final AppScope? scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'No AppScope above this widget');
    return scope!.state;
  }

  static AppState read(BuildContext context) {
    final AppScope? scope = context.getInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'No AppScope above this widget');
    return scope!.state;
  }
}
