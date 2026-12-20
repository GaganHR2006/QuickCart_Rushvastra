import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/errors/app_exception.dart';

/// Wraps [ImagePicker] and maps denied permissions cleanly.
class ImagePickerService {
  ImagePickerService({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  Future<Uint8List?> pickImage(ImageSource source) async {
    try {
      final file = await _picker.pickImage(source: source);
      if (file == null) return null;
      return await file.readAsBytes();
    } on PlatformException catch (e) {
      final code = e.code.toLowerCase();
      if (code.contains('denied') ||
          code.contains('permission') ||
          code.contains('restricted')) {
        final target =
            source == ImageSource.camera ? 'Camera' : 'Photo library';
        throw MediaPermissionFailure(
          '$target permission was denied. Enable it in App Settings to continue.',
        );
      }
      throw const UnexpectedFailure(
        'Could not access the camera or photo library. Please try again.',
      );
    }
  }

  Future<bool> openAppSettings() => Geolocator.openAppSettings();
}
