import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/preview.dart';

/// Why we couldn't find where this phone is, in words for its owner.
class LocationUnavailable implements Exception {
  const LocationUnavailable(this.message, {this.openSettings = false});

  final String message;

  /// The phone won't ask again; it has to be allowed in its settings.
  final bool openSettings;
}

typedef Position2 = ({double latitude, double longitude});

/// Asks the phone where it is, once, when someone taps for it. Phones only:
/// a computer can only guess.
class LocationService {
  bool get supported =>
      kPulpitPreview ||
      (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS));

  /// [exact] is for placing a church; nearby is enough for finding one.
  Future<Position2> here({bool exact = false}) async {
    if (kPulpitPreview) return (latitude: 6.5095, longitude: 3.3711);
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationUnavailable(
        'Location is off on this phone. Turn it on, then try again.',
      );
    }
    var allowed = await Geolocator.checkPermission();
    if (allowed == LocationPermission.denied) {
      allowed = await Geolocator.requestPermission();
    }
    if (allowed == LocationPermission.deniedForever) {
      throw const LocationUnavailable(
        'PulpitFlow isn’t allowed to use your location. You can change that '
        'in your phone’s settings.',
        openSettings: true,
      );
    }
    if (allowed == LocationPermission.denied) {
      throw const LocationUnavailable(
        'We can only do this with your location. You can still search by city.',
      );
    }
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: exact ? LocationAccuracy.high : LocationAccuracy.medium,
          timeLimit: const Duration(seconds: 20),
        ),
      );
      if (exact && p.accuracy > 500) {
        throw const LocationUnavailable(
          'Your phone only gave a rough location. Allow precise location for '
          'PulpitFlow, or step outside, then try again.',
        );
      }
      return (latitude: p.latitude, longitude: p.longitude);
    } on LocationUnavailable {
      rethrow;
    } catch (_) {
      throw const LocationUnavailable(
        'Your phone couldn’t find where you are. Try again near a window or '
        'outside.',
      );
    }
  }

  Future<void> openSettings() => Geolocator.openAppSettings();
}

final locationService = LocationService();
