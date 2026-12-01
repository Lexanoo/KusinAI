// The kitchen camera for Gemini Live: the back camera's preview on screen, and about one small JPEG a
// second for Gemini to look at ("luto na ba 'to?"). Frames are converted on a background isolate.

import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

class KitchenCamera {
  KitchenCamera({required this.onFrame, this.every = const Duration(milliseconds: 1000)});

  /// A JPEG of what the camera sees, about 512 px on its long side.
  final void Function(Uint8List jpeg) onFrame;
  final Duration every;

  CameraController? _controller;
  CameraController? get controller => _controller;

  Timer? _tick;
  bool _want = false;
  bool _busy = false;
  bool _closed = false;

  /// Opens the back camera and starts sending frames. Throws [CameraException] (e.g. permission denied).
  Future<CameraController> open() async {
    final cameras = await availableCameras();
    if (cameras.isEmpty) throw CameraException('no-camera', 'This phone has no camera.');
    final back = cameras.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cameras.first);
    final c = CameraController(
      back,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
    );
    await c.initialize();
    if (_closed) {
      await c.dispose();
      throw CameraException('closed', 'Closed while opening.');
    }
    _controller = c;
    final rotation = Platform.isAndroid ? back.sensorOrientation : 0;
    await c.startImageStream((frame) => _onFrame(frame, rotation));
    _tick = Timer.periodic(every, (_) => _want = true);
    _want = true;
    return c;
  }

  void _onFrame(CameraImage frame, int rotation) {
    if (!_want || _busy || _closed) return;
    _want = false;
    _busy = true;
    final p = frame.planes.first;
    final job = (
      bytes: Uint8List.fromList(p.bytes),
      width: frame.width,
      height: frame.height,
      stride: p.bytesPerRow,
      bgra: frame.format.group == ImageFormatGroup.bgra8888,
      rotation: rotation,
    );
    // compute sends only the frame; an Isolate.run closure here would also capture this camera
    compute(frameToJpeg, job).then((jpeg) {
      if (!_closed && jpeg != null) onFrame(jpeg);
    }).catchError((Object _) {}).whenComplete(() => _busy = false);
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _tick?.cancel();
    final c = _controller;
    _controller = null;
    if (c == null) return;
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
    } catch (_) {}
    await c.dispose();
  }
}

typedef FrameJob = ({Uint8List bytes, int width, int height, int stride, bool bgra, int rotation});

/// A camera frame (NV21 from Android, BGRA from iOS) as an upright JPEG about [maxSide] px on its
/// long side, or null if the frame can't be read.
Uint8List? frameToJpeg(FrameJob f, {int maxSide = 512}) {
  final step = (((f.width > f.height ? f.width : f.height) + maxSide - 1) ~/ maxSide).clamp(1, 16);
  final w = f.width ~/ step;
  final h = f.height ~/ step;
  if (w == 0 || h == 0) return null;
  final out = img.Image(width: w, height: h);
  final b = f.bytes;
  if (f.bgra) {
    if (b.length < f.stride * f.height) return null;
    for (var y = 0; y < h; y++) {
      final row = y * step * f.stride;
      for (var x = 0; x < w; x++) {
        final i = row + x * step * 4;
        out.setPixelRgb(x, y, b[i + 2], b[i + 1], b[i]);
      }
    }
  } else {
    // NV21: the Y plane, then interleaved V/U at half resolution
    final uvStart = f.stride * f.height;
    if (b.length < uvStart + f.stride * (f.height ~/ 2)) return null;
    for (var y = 0; y < h; y++) {
      final sy = y * step;
      for (var x = 0; x < w; x++) {
        final sx = x * step;
        final yy = b[sy * f.stride + sx];
        final uv = uvStart + (sy >> 1) * f.stride + (sx & ~1);
        final v = b[uv] - 128;
        final u = b[uv + 1] - 128;
        out.setPixelRgb(
          x,
          y,
          (yy + 1.402 * v).round().clamp(0, 255),
          (yy - 0.344 * u - 0.714 * v).round().clamp(0, 255),
          (yy + 1.772 * u).round().clamp(0, 255),
        );
      }
    }
  }
  final upright = f.rotation == 0 ? out : img.copyRotate(out, angle: f.rotation);
  return img.encodeJpg(upright, quality: 70);
}
