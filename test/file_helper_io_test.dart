@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:srolanhcity/data/services/file_helper_io.dart';

void main() {
  group('detectSupportedImageExtension', () {
    test('detects JPEG, PNG, and WebP from magic bytes regardless of path', () {
      final jpegBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
      final pngBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A]);
      final webpBytes = Uint8List.fromList([
        0x52, 0x49, 0x46, 0x46, // RIFF
        0x24, 0x00, 0x00, 0x00,
        0x57, 0x45, 0x42, 0x50, // WEBP
      ]);

      expect(
        detectSupportedImageExtension(jpegBytes, fallbackPath: '/tmp/no_ext'),
        equals('jpg'),
      );
      expect(
        detectSupportedImageExtension(pngBytes, fallbackPath: '/tmp/photo.bin'),
        equals('png'),
      );
      expect(
        detectSupportedImageExtension(webpBytes, fallbackPath: '/tmp/photo.jpg'),
        equals('webp'),
      );
    });

    test('returns null for empty bytes and HEIC/HEIF containers', () {
      final heicBytes = Uint8List.fromList([
        0x00, 0x00, 0x00, 0x18,
        0x66, 0x74, 0x79, 0x70, // ftyp
        0x68, 0x65, 0x69, 0x63, // heic
      ]);
      final mif1Bytes = Uint8List.fromList([
        0x00, 0x00, 0x00, 0x18,
        0x66, 0x74, 0x79, 0x70, // ftyp
        0x6D, 0x69, 0x66, 0x31, // mif1
      ]);

      expect(detectSupportedImageExtension(Uint8List(0)), isNull);
      expect(
        detectSupportedImageExtension(heicBytes, fallbackPath: '/tmp/photo.heic'),
        isNull,
      );
      expect(
        detectSupportedImageExtension(mif1Bytes, fallbackPath: '/tmp/photo.bin'),
        isNull,
      );
    });

    test('falls back to file extension when magic bytes are unknown', () {
      final unknown = Uint8List.fromList([0x01, 0x02, 0x03, 0x04]);

      expect(
        detectSupportedImageExtension(unknown, fallbackPath: '/tmp/a.PNG'),
        equals('png'),
      );
      expect(
        detectSupportedImageExtension(unknown, fallbackPath: '/tmp/a.webp'),
        equals('webp'),
      );
      expect(
        detectSupportedImageExtension(unknown, fallbackPath: '/tmp/a.HEIC'),
        isNull,
      );
      expect(
        detectSupportedImageExtension(unknown, fallbackPath: '/tmp/a.unknown'),
        equals('jpg'),
      );
    });
  });
}
