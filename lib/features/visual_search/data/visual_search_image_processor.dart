import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../../../core/errors/app_exception.dart';

/// Resizes photos to max 1280 px, strips EXIF/GPS metadata, and re-encodes
/// as JPEG strictly under 1 MB.
class VisualSearchImageProcessor {
  const VisualSearchImageProcessor();

  static const int maxDimensionPx = 1280;
  static const int maxBytes = 1000 * 1000;

  Uint8List processToCleanJpeg(Uint8List rawBytes) {
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) {
      throw const ValidationFailure(
        'Could not read the selected image. Please choose a valid photo.',
      );
    }

    // Apply orientation before stripping EXIF tags so portrait photos stay upright.
    var current = img.bakeOrientation(decoded);
    current.exif.clear();

    final longest = math.max(current.width, current.height);
    if (longest > maxDimensionPx) {
      final scale = maxDimensionPx / longest;
      current = img.copyResize(
        current,
        width: math.max(1, (current.width * scale).round()),
        height: math.max(1, (current.height * scale).round()),
        interpolation: img.Interpolation.average,
      );
      current.exif.clear();
    }

    for (final quality in const [85, 75, 65, 55, 45, 35]) {
      final encoded = Uint8List.fromList(img.encodeJpg(current, quality: quality));
      if (encoded.length < maxBytes) {
        return encoded;
      }
    }

    // Final safety downscale if image is still >= 1 MB at quality 35.
    while (math.max(current.width, current.height) > 320) {
      current = img.copyResize(
        current,
        width: math.max(1, (current.width * 0.8).round()),
        height: math.max(1, (current.height * 0.8).round()),
        interpolation: img.Interpolation.average,
      );
      current.exif.clear();
      final encoded = Uint8List.fromList(img.encodeJpg(current, quality: 70));
      if (encoded.length < maxBytes) {
        return encoded;
      }
    }

    throw const ValidationFailure(
      'Selected image is too large to upload. Please choose another photo.',
    );
  }
}
