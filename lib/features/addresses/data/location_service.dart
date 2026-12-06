import 'package:geolocator/geolocator.dart';

import '../../../core/errors/app_exception.dart';

class Coordinates {
  const Coordinates({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;
}

/// Optional GPS coordinate helper using `geolocator`.
/// Manual address entry always remains available if permission is denied.
class LocationService {
  const LocationService();

  Future<Coordinates> getCurrentCoordinates() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw const ValidationFailure(
        'Location services are disabled. You can still enter your address manually.',
      );
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw const ValidationFailure(
        'Location permission denied. Please enter your address manually.',
      );
    }

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.medium,
        timeLimit: Duration(seconds: 10),
      ),
    );

    return Coordinates(
      latitude: position.latitude,
      longitude: position.longitude,
    );
  }
}
