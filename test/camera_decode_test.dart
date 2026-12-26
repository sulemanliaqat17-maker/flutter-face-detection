import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:face_detection_app/utils/camera_decode.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// 8x6 NV21 frame: luma is a unique value per pixel, chroma neutral.
Uint8List nv21({required int stride, int width = 8, int height = 6}) {
  final bytes =
      Uint8List(stride * height + stride * (height ~/ 2));
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      bytes[y * stride + x] = (y * width + x) * 3 + 10;
    }
    for (var x = width; x < stride; x++) {
      bytes[y * stride + x] = 1; // padding must never be read as image
    }
  }
  for (var y = 0; y < height ~/ 2; y++) {
    for (var x = 0; x < stride; x++) {
      bytes[stride * height + y * stride + x] = 128;
    }
  }
  return bytes;
}

CameraImage frame(Uint8List bytes, {int width = 8, int height = 6, int stride = 8}) =>
    CameraImage.fromPlatformInterface(CameraImageData(
      width: width,
      height: height,
      format: const CameraImageFormat(ImageFormatGroup.nv21, raw: 17),
      planes: [
        CameraImagePlane(bytes: bytes, bytesPerRow: stride, bytesPerPixel: 1)
      ],
    ));

/// Reference: decode packed rows, then rotate with the image package. The
/// rectangle decoder must agree with this for every rotation.
img.Image reference(Uint8List bytes, int rot, {int width = 8, int height = 6, int stride = 8}) {
  final raw = img.Image(width, height);
  final uvBase = stride * height;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final yv = bytes[y * stride + x];
      final uv = uvBase + (y >> 1) * stride + (x & ~1);
      final v = bytes[uv], u = bytes[uv + 1];
      raw.setPixelRgba(
        x,
        y,
        (yv + 1.402 * (v - 128)).clamp(0, 255).toInt(),
        (yv - 0.344136 * (u - 128) - 0.714136 * (v - 128)).clamp(0, 255).toInt(),
        (yv + 1.772 * (u - 128)).clamp(0, 255).toInt(),
      );
    }
  }
  return rot == 0 ? raw : img.copyRotate(raw, rot == 270 ? -90 : rot);
}

void main() {
  group('decodeUprightRect', () {
    for (final rot in [0, 90, 180, 270]) {
      test('matches decode-then-rotate for rotation $rot', () {
        final f = frame(nv21(stride: 8));
        final got = decodeUprightRect(
            f, rot, FaceBox(0, 0, rot == 90 || rot == 270 ? 6 : 8, rot == 90 || rot == 270 ? 8 : 6));
        final want = reference(nv21(stride: 8), rot);
        expect(got.width, want.width);
        expect(got.height, want.height);
        for (var y = 0; y < want.height; y++) {
          for (var x = 0; x < want.width; x++) {
            expect(got.getPixel(x, y), want.getPixel(x, y),
                reason: 'pixel ($x,$y) at rotation $rot');
          }
        }
      });

      test('sub-rectangle equals a crop of the full decode at $rot', () {
        final full = decodeUprightFrame(frame(nv21(stride: 8)), rot);
        final uprightW = full.width, uprightH = full.height;
        const left = 1, top = 1, w = 3, h = 4;
        expect(left + w, lessThanOrEqualTo(uprightW));
        expect(top + h, lessThanOrEqualTo(uprightH));
        final part =
            decodeUprightRect(frame(nv21(stride: 8)), rot, const FaceBox(left, top, w, h));
        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            expect(part.getPixel(x, y), full.getPixel(left + x, top + y));
          }
        }
      });
    }

    test('padded row stride does not shear the frame', () {
      final packed = decodeUprightFrame(frame(nv21(stride: 8)), 0);
      final padded =
          decodeUprightFrame(frame(nv21(stride: 12), stride: 12), 0);
      for (var y = 0; y < 6; y++) {
        for (var x = 0; x < 8; x++) {
          expect(padded.getPixel(x, y), packed.getPixel(x, y));
        }
      }
    });

    test('falls back to the packed width when the buffer is too short', () {
      // Some HALs report a padded pitch for a buffer that is actually packed.
      final claimed = frame(nv21(stride: 8), stride: 12);
      final got = decodeUprightFrame(claimed, 0);
      final want = decodeUprightFrame(frame(nv21(stride: 8)), 0);
      for (var y = 0; y < 6; y++) {
        for (var x = 0; x < 8; x++) {
          expect(got.getPixel(x, y), want.getPixel(x, y));
        }
      }
    });
  });

  group('paddedFaceBox', () {
    test('applies training padding', () {
      const box = FaceBox(100, 100, 100, 100);
      final app = paddedFaceBox(box, 720, 1280, 0.20, 0.30);
      expect([app.left, app.top, app.width, app.height], [80, 70, 140, 160]);
    });

    test('moves the padded box inside the frame instead of trimming it', () {
      const box = FaceBox(0, 0, 100, 100);
      final padded = paddedFaceBox(box, 720, 1280, 0.20, 0.30);
      expect([padded.left, padded.top, padded.width, padded.height],
          [0, 0, 140, 160]);
    });

    test('uses the whole frame when the padded box is larger', () {
      const box = FaceBox(10, 10, 700, 700);
      final padded = paddedFaceBox(box, 720, 1280, 0.20, 0.30);
      expect([padded.left, padded.width], [0, 720]);
    });
  });

  group('bgRA (iOS)', () {
    test('keeps channel order and honours rotation', () {
      final got0 = decodeUprightRect(bgra(), 0, const FaceBox(0, 0, 8, 6));
      // R = 20x, G = 30y, B = 7 in the source frame.
      expect(img.getRed(got0.getPixel(3, 1)), 60);
      expect(img.getGreen(got0.getPixel(3, 1)), 30);
      expect(img.getBlue(got0.getPixel(3, 1)), 7);

      // 90 degrees clockwise: upright (u,v) is raw (x=v, y=height-1-u).
      final got90 = decodeUprightRect(bgra(), 90, const FaceBox(0, 0, 6, 8));
      expect(got90.width, 6);
      expect(got90.height, 8);
      final corner = got90.getPixel(1, 5);
      expect(img.getRed(corner), 100);
      expect(img.getGreen(corner), 120);
      expect(img.getBlue(corner), 7);
    });
  });
}

/// 8x6 BGRA frame with a unique (R,G,B) per pixel and a padded 40-byte row.
CameraImage bgra({int width = 8, int height = 6, int stride = 40}) {
  final bytes = Uint8List(stride * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = y * stride + x * 4;
      bytes[i] = 7; // B
      bytes[i + 1] = y * 30; // G
      bytes[i + 2] = x * 20; // R
      bytes[i + 3] = 255; // A
    }
  }
  return CameraImage.fromPlatformInterface(CameraImageData(
    width: width,
    height: height,
    format: const CameraImageFormat(ImageFormatGroup.bgra8888, raw: 1111970369),
    planes: [CameraImagePlane(bytes: bytes, bytesPerRow: stride, bytesPerPixel: 4)],
  ));
}
