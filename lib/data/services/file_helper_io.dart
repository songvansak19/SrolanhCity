import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'exif_stripper.dart';
import 'photo_media_types.dart';

Future<Uint8List?> readLocalFileBytes(String path) async {
  try {
    if (path.startsWith('data:')) {
      final commaIdx = path.indexOf(',');
      if (commaIdx == -1) return null;
      return base64Decode(path.substring(commaIdx + 1));
    }
    final file = File(path);
    if (!file.existsSync()) return null;
    return await file.readAsBytes();
  } catch (_) {
    return null;
  }
}

Future<void> deleteLocalFile(String? path) async {
  if (path == null || path.isEmpty || path.startsWith('data:')) return;
  try {
    final file = File(path);
    if (file.existsSync()) {
      await file.delete();
    }
  } catch (_) {}
}

const _heicBrands = <String>{
  'heic',
  'heix',
  'hevc',
  'hevx',
  'heim',
  'heis',
  'mif1',
  'msf1',
};

/// Detects the supported persistent file extension (`'jpg'`, `'png'`, `'webp'`)
/// from [bytes] magic headers (falling back to [fallbackPath]), or returns
/// `null` for empty/unsupported formats such as HEIC/HEIF.
String? detectSupportedImageExtension(
  Uint8List bytes, {
  String fallbackPath = '',
}) {
  if (bytes.isEmpty) return null;
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return 'jpg';
  }
  if (bytes.length >= 4 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'png';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'webp';
  }
  if (bytes.length >= 12 &&
      bytes[4] == 0x66 &&
      bytes[5] == 0x74 &&
      bytes[6] == 0x79 &&
      bytes[7] == 0x70) {
    final brand = String.fromCharCodes(bytes.sublist(8, 12)).toLowerCase();
    if (_heicBrands.contains(brand)) {
      return null;
    }
  }

  final lower = fallbackPath.toLowerCase();
  if (lower.endsWith('.heic') || lower.endsWith('.heif')) return null;
  if (lower.endsWith('.png')) return 'png';
  if (lower.endsWith('.webp')) return 'webp';
  return 'jpg';
}

/// Extracts pre-strip EXIF metadata in memory, strips hidden JPEG EXIF/GPS
/// metadata (`hackathonshow.md §6`), and saves the clean image to persistent
/// app storage.
Future<PersistedPhotoResult> persistSanitizedPhotoWithExif(
  XFile picked,
  int index,
) async {
  try {
    final rawBytes = await picked.readAsBytes();
    final ext = detectSupportedImageExtension(
      rawBytes,
      fallbackPath: picked.path,
    );
    if (ext == null) {
      return const PersistedPhotoResult(path: '', unsupportedFormat: true);
    }
    final exif = ext == 'jpg'
        ? ExifStripper.extractJpegMetadata(rawBytes)
        : const PhotoExifMetadata();
    final sanitizedBytes = ext == 'jpg'
        ? ExifStripper.stripJpegMetadata(rawBytes)
        : rawBytes;

    final docsDir = await getApplicationDocumentsDirectory();
    final photosDir = Directory('${docsDir.path}/report_photos');
    if (!photosDir.existsSync()) {
      await photosDir.create(recursive: true);
    }
    final uniquePath =
        '${photosDir.path}/report_${DateTime.now().microsecondsSinceEpoch}_$index.$ext';
    await File(uniquePath).writeAsBytes(sanitizedBytes, flush: true);
    return PersistedPhotoResult(path: uniquePath, exifMetadata: exif);
  } catch (_) {
    return PersistedPhotoResult(path: picked.path);
  }
}

/// Backward-compatible wrapper returning only the sanitized local file path.
Future<String> persistSanitizedPhoto(XFile picked, int index) async {
  final result = await persistSanitizedPhotoWithExif(picked, index);
  return result.path;
}
