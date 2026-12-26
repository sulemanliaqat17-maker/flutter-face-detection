import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

/// Camera-frame decoding shared by verification and registration.
///
/// The two screens used to carry independent copies of this code. One honoured
/// the plane's row stride, the other did not, and registration also derived the
/// rotation from `physicalSize` instead of [DeviceOrientation]. On a handset
/// whose HAL pads frame rows, that produced a sheared enrollment crop and a
/// face that never matched at verification time.
class FaceBox {
  final int left;
  final int top;
  final int width;
  final int height;

  const FaceBox(this.left, this.top, this.width, this.height);

  int get right => left + width;
  int get bottom => top + height;
}

/// One camera frame flattened to plain buffers, so the same decode can run in
/// an isolate. Carries the rotation with it: the pixels are useless without it.
class FrameBuffer {
  final List<Uint8List> planes;
  final List<int> strides;
  /// Bytes between adjacent pixels per plane (2 for semi-planar YUV_420_888).
  final List<int> pixelStrides;
  final int width;
  final int height;
  final int rotation;
  final bool bgra;

  const FrameBuffer({
    required this.planes,
    required this.strides,
    this.pixelStrides = const [],
    required this.width,
    required this.height,
    required this.rotation,
    required this.bgra,
  });

  factory FrameBuffer.of(CameraImage image, int rotation) => FrameBuffer(
        planes: image.planes.map((p) => p.bytes).toList(growable: false),
        strides: image.planes.map((p) => p.bytesPerRow).toList(growable: false),
        pixelStrides: image.planes.map((p) => p.bytesPerPixel ?? 1).toList(growable: false),
        width: image.width,
        height: image.height,
        rotation: rotation,
        bgra: image.format.group == ImageFormatGroup.bgra8888,
      );
}

/// Clockwise rotation that turns the sensor frame upright, the same value
/// handed to ML Kit as [InputImageRotation].
int uprightRotationDegrees(
    CameraDescription camera, DeviceOrientation orientation) {
  const offsets = {
    DeviceOrientation.portraitUp: 0,
    DeviceOrientation.landscapeLeft: 90,
    DeviceOrientation.portraitDown: 180,
    DeviceOrientation.landscapeRight: 270,
  };
  final offset = offsets[orientation] ?? 0;
  final sensor = camera.sensorOrientation;
  return camera.lensDirection == CameraLensDirection.front
      ? (sensor + offset) % 360
      : (sensor - offset + 360) % 360;
}

/// Rotation to hand ML Kit and the decoder for this frame.
///
/// camera_avfoundation delivers iOS buffers in the sensor orientation whatever
/// the phone is doing, so the device offset is an Android-only correction.
/// Applying it on iOS as well double-rotates a phone held in landscape, which
/// is exactly how the two screens used to disagree.
int cameraRotationDegrees(
    CameraDescription camera, DeviceOrientation orientation) {
  if (Platform.isIOS) return _normalize(camera.sensorOrientation);
  return uprightRotationDegrees(camera, orientation);
}

/// Size of the frame after the rotation is applied.
({int width, int height}) uprightFrameSize(int width, int height, int rotation) {
  final rot = _normalize(rotation);
  return rot == 90 || rot == 270
      ? (width: height, height: width)
      : (width: width, height: height);
}

/// Detector box grown by [padX]/[padY] fractions, moved back inside the frame
/// and shrunk to the frame only when it is larger than the frame itself.
///
/// Keeping the whole padded box inside the frame matters: trimming one edge
/// shifts the face towards the tensor edge, a framing the models were not
/// trained on.
/// Square crop of side [scale] x the larger box side, centred on the face and
/// shifted (not padded) to stay inside the frame. Slot 2 is trained on this
/// 4x view, which keeps screen borders, app windows and hands in the input.
FaceBox wideFaceBox(FaceBox box, int frameWidth, int frameHeight, double scale) {
  final double side = (box.width > box.height ? box.width : box.height) * scale;
  final int s = side.clamp(1, (frameWidth < frameHeight ? frameWidth : frameHeight).toDouble()).toInt();
  final double cx = box.left + box.width / 2, cy = box.top + box.height / 2;
  final int left = (cx - s / 2).clamp(0, (frameWidth - s).toDouble()).toInt();
  final int top = (cy - s / 2).clamp(0, (frameHeight - s).toDouble()).toInt();
  return FaceBox(left, top, s, s);
}

FaceBox paddedFaceBox(
  FaceBox box,
  int frameWidth,
  int frameHeight,
  double padX,
  double padY,
) {
  final paddingX = (box.width * padX).toInt();
  final paddingY = (box.height * padY).toInt();
  var left = box.left - paddingX;
  var right = box.right + paddingX;
  var top = box.top - paddingY;
  var bottom = box.bottom + paddingY;

  if (right - left > frameWidth) {
    left = 0;
    right = frameWidth;
  } else {
    if (left < 0) {
      right -= left;
      left = 0;
    }
    if (right > frameWidth) {
      left -= right - frameWidth;
      right = frameWidth;
    }
  }
  if (bottom - top > frameHeight) {
    top = 0;
    bottom = frameHeight;
  } else {
    if (top < 0) {
      bottom -= top;
      top = 0;
    }
    if (bottom > frameHeight) {
      top -= bottom - frameHeight;
      bottom = frameHeight;
    }
  }
  return FaceBox(left, top, right - left, bottom - top);
}

/// Decodes the upright rectangle [rect] of one camera frame.
///
/// Only the requested pixels are converted, so a 720p stream costs the face
/// box, not the whole sensor frame. Returns an RGB image of exactly the
/// clamped rectangle size.
img.Image decodeUprightRect(
    CameraImage image, int rotationDegrees, FaceBox rect,
    {FaceLevel? level}) {
  return decodeRect(FrameBuffer.of(image, rotationDegrees), rect, level: level);
}

/// In-plane rotation that levels the eyes, about the face centre, in upright
/// frame coordinates. Built from the eye line: angle = atan2(dy, dx) of
/// (right eye - left eye) in image coordinates (y down); every output pixel is
/// sampled from the source position rotated back by that angle, so the crop
/// the models see is upright however the phone is tilted. Pixels that would
/// fall outside the frame repeat the nearest edge.
class FaceLevel {
  FaceLevel(double angleDegrees, this.cx, this.cy)
      : cosA = math.cos(angleDegrees * math.pi / 180.0),
        sinA = math.sin(angleDegrees * math.pi / 180.0);
  final double cosA;
  final double sinA;
  final double cx;
  final double cy;
}

/// Full upright frame, for diagnostics and saved sample frames.
img.Image decodeUprightFrame(
    CameraImage image, int rotationDegrees) {
  final buf = FrameBuffer.of(image, rotationDegrees);
  final size = uprightFrameSize(buf.width, buf.height, rotationDegrees);
  return decodeRect(buf, FaceBox(0, 0, size.width, size.height));
}

/// Top-level entry point, so a whole frame can be decoded with `compute`.
img.Image decodeRect(FrameBuffer buf, FaceBox rect, {FaceLevel? level}) {
  final rot = _normalize(buf.rotation);
  final size = uprightFrameSize(buf.width, buf.height, rot);
  final r = _clampRect(rect, size.width, size.height);
  final out = img.Image(r.width, r.height);
  final _Src src = _Src(level, size.width, size.height);

  if (buf.bgra) {
    _decodeBgra(buf, rot, r, out, src);
  } else if (buf.planes.length == 1) {
    _decodeNv21(buf, rot, r, out, src);
  } else {
    _decodeYuv420(buf, rot, r, out, src);
  }
  return out;
}

/// Maps an output (upright) pixel to the upright source pixel it samples.
class _Src {
  _Src(this.level, this.w, this.h);
  final FaceLevel? level;
  final int w;
  final int h;
  int su = 0;
  int sv = 0;
  void at(int u, int v) {
    final FaceLevel? l = level;
    if (l == null) {
      su = u;
      sv = v;
      return;
    }
    final double du = u - l.cx, dv = v - l.cy;
    final double x = l.cosA * du - l.sinA * dv + l.cx;
    final double y = l.sinA * du + l.cosA * dv + l.cy;
    su = x.round().clamp(0, w - 1);
    sv = y.round().clamp(0, h - 1);
  }
}

/// `compute` entry point: a record is sendable, so a frame can be handed to a
/// worker isolate as a single argument.
img.Image decodeFrameRect(({FrameBuffer buffer, FaceBox rect}) job) =>
    decodeRect(job.buffer, job.rect);
int _normalize(int degrees) => ((degrees % 360) + 360) % 360;

FaceBox _clampRect(FaceBox rect, int width, int height) {
  final left = math.max(0, math.min(rect.left, width - 1));
  final top = math.max(0, math.min(rect.top, height - 1));
  final right = math.max(left + 1, math.min(rect.right, width));
  final bottom = math.max(top + 1, math.min(rect.bottom, height));
  return FaceBox(left, top, right - left, bottom - top);
}

/// NV21 row pitch: the reported stride when the buffer really holds padded
/// rows, otherwise the packed width.
int _nv21Stride(FrameBuffer buf) {
  final stride = buf.strides.first;
  final bytes = buf.planes.first;
  if (stride < buf.width) return buf.width;
  if (bytes.length <
      stride * buf.height + stride * (buf.height ~/ 2)) {
    return buf.width;
  }
  return stride;
}

({int x, int y}) _rawFromUpright(
  int u,
  int v,
  int rot,
  int rawWidth,
  int rawHeight,
) {
  switch (rot) {
    case 90:
      return (x: v, y: rawHeight - 1 - u);
    case 180:
      return (x: rawWidth - 1 - u, y: rawHeight - 1 - v);
    case 270:
      return (x: rawWidth - 1 - v, y: u);
    default:
      return (x: u, y: v);
  }
}

void _putYuv(
  img.Image out,
  int u,
  int v,
  FaceBox rect,
  int yValue,
  int uValue,
  int vValue,
) {
  final r = yValue + 1.402 * (vValue - 128);
  final g = yValue - 0.344136 * (uValue - 128) - 0.714136 * (vValue - 128);
  final b = yValue + 1.772 * (uValue - 128);
  out.setPixelRgba(
    u - rect.left,
    v - rect.top,
    r.clamp(0, 255).toInt(),
    g.clamp(0, 255).toInt(),
    b.clamp(0, 255).toInt(),
  );
}

void _decodeNv21(FrameBuffer buf, int rot, FaceBox rect, img.Image out, _Src src) {
  final bytes = buf.planes.first;
  final stride = _nv21Stride(buf);
  final rawWidth = buf.width;
  final rawHeight = buf.height;
  final uvBase = stride * rawHeight;

  for (var v = rect.top; v < rect.bottom; v++) {
    for (var u = rect.left; u < rect.right; u++) {
      src.at(u, v);
      final raw = _rawFromUpright(src.su, src.sv, rot, rawWidth, rawHeight);
      final x = raw.x;
      final y = raw.y;
      if (x < 0 || y < 0 || x >= rawWidth || y >= rawHeight) continue;
      final yValue = bytes[y * stride + x];
      final uvIndex = uvBase + (y >> 1) * stride + (x & ~1);
      final vValue = uvIndex < bytes.length ? bytes[uvIndex] : 128;
      final uValue = uvIndex + 1 < bytes.length ? bytes[uvIndex + 1] : 128;
      _putYuv(out, u, v, rect, yValue, uValue, vValue);
    }
  }
}

/// Three-plane YUV 420, the fallback some devices report instead of NV21.
void _decodeYuv420(FrameBuffer buf, int rot, FaceBox rect, img.Image out, _Src src) {
  final yPlane = buf.planes[0];
  final uPlane = buf.planes[1];
  final vPlane = buf.planes[2];
  final rawWidth = buf.width;
  final rawHeight = buf.height;
  final yStride = buf.strides[0] >= rawWidth ? buf.strides[0] : rawWidth;
  final cWidth = (rawWidth + 1) ~/ 2;
  final uStride = buf.strides[1] >= cWidth ? buf.strides[1] : cWidth;
  final vStride = buf.strides[2] >= cWidth ? buf.strides[2] : cWidth;
  final uPx = buf.pixelStrides.length > 1 ? buf.pixelStrides[1] : 1;
  final vPx = buf.pixelStrides.length > 2 ? buf.pixelStrides[2] : 1;

  for (var v = rect.top; v < rect.bottom; v++) {
    for (var u = rect.left; u < rect.right; u++) {
      src.at(u, v);
      final raw = _rawFromUpright(src.su, src.sv, rot, rawWidth, rawHeight);
      final x = raw.x;
      final y = raw.y;
      if (x < 0 || y < 0 || x >= rawWidth || y >= rawHeight) continue;
      final yValue = yPlane[y * yStride + x];
      final uValue = uPlane[(y >> 1) * uStride + (x >> 1) * uPx];
      final vValue = vPlane[(y >> 1) * vStride + (x >> 1) * vPx];
      _putYuv(out, u, v, rect, yValue, uValue, vValue);
    }
  }
}

/// iOS BGRA, four bytes per pixel.
void _decodeBgra(FrameBuffer buf, int rot, FaceBox rect, img.Image out, _Src src) {
  final bytes = buf.planes.first;
  final rawWidth = buf.width;
  final rawHeight = buf.height;
  final packed = rawWidth * 4;
  final stride = buf.strides.first >= packed ? buf.strides.first : packed;

  for (var v = rect.top; v < rect.bottom; v++) {
    for (var u = rect.left; u < rect.right; u++) {
      src.at(u, v);
      final raw = _rawFromUpright(src.su, src.sv, rot, rawWidth, rawHeight);
      final x = raw.x;
      final y = raw.y;
      if (x < 0 || y < 0 || x >= rawWidth || y >= rawHeight) continue;
      final i = y * stride + x * 4;
      if (i + 2 >= bytes.length) continue;
      out.setPixelRgba(
        u - rect.left,
        v - rect.top,
        bytes[i + 2],
        bytes[i + 1],
        bytes[i],
      );
    }
  }
}
