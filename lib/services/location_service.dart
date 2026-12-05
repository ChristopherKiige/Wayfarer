import 'package:geolocator/geolocator.dart';

/// Why the device location couldn't be found, in words for the user.
class LocationException implements Exception {
  const LocationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Finds where the phone is, using the device's GPS / network location.
class LocationService {
  const LocationService();

  /// The current position. Asks for permission only when [ask] is true,
  /// so a refresh never pops up the permission dialog again.
  Future<({double latitude, double longitude})> current({bool ask = true}) async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationException('Location is turned off on this device.');
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied && ask) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationException('Location permission is turned off for Wayfarer in Settings.');
    }
    if (permission != LocationPermission.whileInUse && permission != LocationPermission.always) {
      throw const LocationException('Location permission was not given.');
    }

    try {
      final Position position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 10),
        ),
      );
      return (latitude: position.latitude, longitude: position.longitude);
    } catch (_) {
      // No fix in time (indoors, emulator without a location set): fall back
      // to the last position the phone knew, if there is one.
      final Position? last = await Geolocator.getLastKnownPosition();
      if (last != null) return (latitude: last.latitude, longitude: last.longitude);
      throw const LocationException("Couldn't find your location.");
    }
  }
}
