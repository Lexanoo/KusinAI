// Frames a profile photo in a circle: drag to move it, pinch or use the slider to make it bigger
// or smaller. Saves what's inside the circle as a 512px square PNG.

import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme.dart';

/// Opens the editor on [bytes]. Returns the framed PNG, or null if the cook cancelled.
Future<Uint8List?> editProfilePhoto(BuildContext context, Uint8List bytes) =>
    Navigator.of(context).push<Uint8List>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => _PhotoEditor(bytes)));

const _outputSize = 512;
const _maxZoom = 5.0;

class _PhotoEditor extends StatefulWidget {
  const _PhotoEditor(this.bytes);
  final Uint8List bytes;

  @override
  State<_PhotoEditor> createState() => _PhotoEditorState();
}

class _PhotoEditorState extends State<_PhotoEditor> {
  ui.Image? _image;
  bool _failed = false;
  bool _saving = false;

  /// 1 = the photo just covers the circle.
  double _zoom = 1;

  /// The photo's centre relative to the circle's centre, in screen pixels.
  Offset _offset = Offset.zero;

  /// The circle's diameter on screen, set by layout.
  double _diameter = 300;

  double _startZoom = 1;
  Offset _startOffset = Offset.zero;
  Offset _startFocal = Offset.zero;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  Future<void> _decode() async {
    try {
      // Big camera photos are shrunk to 1600px on the long side; plenty for a 512px avatar
      final codec = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(widget.bytes),
        getTargetSize: (w, h) => w >= h ? ui.TargetImageSize(width: min(w, 1600)) : ui.TargetImageSize(height: min(h, 1600)),
      );
      final frame = await codec.getNextFrame();
      if (mounted) setState(() => _image = frame.image);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  /// Screen pixels per photo pixel.
  double _scale(ui.Image img, double zoom) => _diameter / min(img.width, img.height) * zoom;

  /// Keeps the circle fully covered by the photo.
  Offset _clamp(Offset o, double zoom) {
    final img = _image!;
    final s = _scale(img, zoom);
    final maxX = (img.width * s - _diameter) / 2;
    final maxY = (img.height * s - _diameter) / 2;
    return Offset(o.dx.clamp(-maxX, maxX), o.dy.clamp(-maxY, maxY));
  }

  void _onScaleStart(ScaleStartDetails d, Offset center) {
    _startZoom = _zoom;
    _startOffset = _offset;
    _startFocal = d.localFocalPoint - center;
  }

  void _onScaleUpdate(ScaleUpdateDetails d, Offset center) {
    final img = _image;
    if (img == null) return;
    final zoom = (_startZoom * d.scale).clamp(1.0, _maxZoom);
    // The point of the photo that was under the fingers stays under them
    final photoPoint = (_startFocal - _startOffset) / _scale(img, _startZoom);
    final focal = d.localFocalPoint - center;
    setState(() {
      _zoom = zoom;
      _offset = _clamp(focal - photoPoint * _scale(img, zoom), zoom);
    });
  }

  void _setZoom(double zoom) {
    if (_image == null) return;
    setState(() {
      _offset = _clamp(_offset * (zoom / _zoom), zoom);
      _zoom = zoom;
    });
  }

  void _reset() => setState(() {
        _zoom = 1;
        _offset = Offset.zero;
      });

  Future<void> _save() async {
    final img = _image;
    if (img == null || _saving) return;
    setState(() => _saving = true);
    try {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.scale(_outputSize / _diameter);
      _paintPhoto(canvas, img, Offset(_diameter / 2, _diameter / 2) + _offset, _scale(img, _zoom));
      final out = await recorder.endRecording().toImage(_outputSize, _outputSize);
      final png = await out.toByteData(format: ui.ImageByteFormat.png);
      out.dispose();
      if (png == null) throw Exception('encode');
      if (mounted) Navigator.of(context).pop(png.buffer.asUint8List());
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text("Couldn't save that photo. Try again.")));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final img = _image;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      // A Scaffold (not bare Material) so "Couldn't save" shows here, not hidden behind this screen
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Column(children: [
          // Cancel · title · Save
          Padding(
            padding: EdgeInsets.fromLTRB(8, pad.top + 6, 8, 6),
            child: Row(children: [
              TextButton(onPressed: () => Navigator.of(context).pop(), child: Text('Cancel', style: ts(15, color: Colors.white70))),
              Expanded(child: Text('Move and scale', textAlign: TextAlign.center, style: ts(16, weight: FontWeight.w600, color: Colors.white))),
              TextButton(
                onPressed: img == null || _saving ? null : _save,
                child: _saving
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Text('Save', style: ts(15, weight: FontWeight.w700, color: img == null ? Colors.white30 : Brand.accentBright)),
              ),
            ]),
          ),
          Expanded(
            child: LayoutBuilder(builder: (context, box) {
              final diameter = min(min(box.maxWidth - 48, box.maxHeight - 48), 360.0);
              if (diameter != _diameter && img != null) {
                // Keep the framing when the screen size changes (rotation, window resize)
                final ratio = diameter / _diameter;
                _diameter = diameter;
                _offset = _clamp(_offset * ratio, _zoom);
              }
              _diameter = diameter;
              final center = Offset(box.maxWidth / 2, box.maxHeight / 2);
              if (_failed) return Center(child: Text("Couldn't open that photo.", style: ts(14, color: Colors.white70)));
              if (img == null) return const Center(child: CircularProgressIndicator(color: Colors.white));
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onScaleStart: (d) => _onScaleStart(d, center),
                onScaleUpdate: (d) => _onScaleUpdate(d, center),
                onDoubleTap: _reset,
                child: Listener(
                  // Mouse wheel / trackpad zoom on desktop
                  onPointerSignal: (e) {
                    if (e is PointerScrollEvent) _setZoom((_zoom * (e.scrollDelta.dy > 0 ? 0.9 : 1.1)).clamp(1.0, _maxZoom));
                  },
                  // Clipped so a zoomed-in photo can't spill over the top bar and the slider
                  child: ClipRect(
                    child: CustomPaint(
                      size: Size(box.maxWidth, box.maxHeight),
                      painter: _EditorPainter(image: img, center: center + _offset, scale: _scale(img, _zoom), circleCenter: center, diameter: diameter),
                    ),
                  ),
                ),
              );
            }),
          ),
          // Size slider
          Padding(
            padding: EdgeInsets.fromLTRB(20, 8, 20, 12 + pad.bottom),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                const Icon(LucideIcons.zoomOut, size: 18, color: Colors.white70),
                Expanded(
                  child: Slider(
                    value: _zoom,
                    min: 1,
                    max: _maxZoom,
                    activeColor: Brand.accentBright,
                    inactiveColor: Colors.white24,
                    onChanged: img == null ? null : _setZoom,
                  ),
                ),
                const Icon(LucideIcons.zoomIn, size: 18, color: Colors.white70),
              ]),
              Text('Drag to move · pinch or slide to resize · double-tap to reset', textAlign: TextAlign.center, style: ts(12, color: Colors.white54)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Draws [img] centred on [center] at [scale] screen pixels per photo pixel.
void _paintPhoto(Canvas canvas, ui.Image img, Offset center, double scale) {
  final w = img.width * scale, h = img.height * scale;
  canvas.drawImageRect(
    img,
    Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
    Rect.fromCenter(center: center, width: w, height: h),
    Paint()..filterQuality = FilterQuality.high,
  );
}

class _EditorPainter extends CustomPainter {
  const _EditorPainter({required this.image, required this.center, required this.scale, required this.circleCenter, required this.diameter});

  final ui.Image image;
  final Offset center;
  final double scale;
  final Offset circleCenter;
  final double diameter;

  @override
  void paint(Canvas canvas, Size size) {
    _paintPhoto(canvas, image, center, scale);
    final circle = Rect.fromCircle(center: circleCenter, radius: diameter / 2);
    // Dim everything outside the circle
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addOval(circle),
      Paint()..color = Colors.black.withValues(alpha: 0.62),
    );
    canvas.drawOval(circle, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.white.withValues(alpha: 0.9));
  }

  @override
  bool shouldRepaint(_EditorPainter old) => old.image != image || old.center != center || old.scale != scale || old.circleCenter != circleCenter || old.diameter != diameter;
}
