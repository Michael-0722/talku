import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:talku/core/theme/talku_colors.dart';

/// Interactive circular profile photo editor (pan, zoom, rotate 90°).
/// Exports a clean square 560×560 PNG ready for upload on Web, iOS, and Android.
class AvatarCropDialog extends StatefulWidget {
  const AvatarCropDialog({super.key, required this.imageBytes});

  final Uint8List imageBytes;

  static Future<Uint8List?> show(BuildContext context, Uint8List imageBytes) {
    return showDialog<Uint8List>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AvatarCropDialog(imageBytes: imageBytes),
    );
  }

  @override
  State<AvatarCropDialog> createState() => _AvatarCropDialogState();
}

class _AvatarCropDialogState extends State<AvatarCropDialog> {
  static const double _cropSize = 280.0;
  static const double _minScale = 1.0;
  static const double _maxScale = 3.5;

  final GlobalKey _boundaryKey = GlobalKey();
  final TransformationController _transformController =
      TransformationController();

  double _zoom = 1.0;
  int _quarterTurns = 0;
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _transformController.addListener(_syncZoomFromController);
  }

  @override
  void dispose() {
    _transformController.removeListener(_syncZoomFromController);
    _transformController.dispose();
    super.dispose();
  }

  void _syncZoomFromController() {
    final scale = _transformController.value
        .getMaxScaleOnAxis()
        .clamp(_minScale, _maxScale);
    if ((scale - _zoom).abs() > 0.01 && mounted) {
      setState(() => _zoom = scale);
    }
  }

  void _setZoomFromSlider(double nextScale) {
    final clamped = nextScale.clamp(_minScale, _maxScale);
    final current = _transformController.value.clone();
    final currentScale = current.getMaxScaleOnAxis();
    if (currentScale <= 0) return;

    // Zoom around the center of the crop viewport.
    final ratio = clamped / currentScale;
    const center = _cropSize / 2;
    final matrix = Matrix4.identity()
      ..translateByDouble(center, center, 0, 1)
      ..scaleByDouble(ratio, ratio, 1, 1)
      ..translateByDouble(-center, -center, 0, 1)
      ..multiply(current);

    // Clamp translation so the image doesn't drift off the crop frame.
    final maxOffset = (_cropSize * (clamped - 1)).clamp(0.0, double.infinity);
    final tx = matrix.storage[12].clamp(-maxOffset, 0.0);
    final ty = matrix.storage[13].clamp(-maxOffset, 0.0);
    matrix.storage[12] = tx;
    matrix.storage[13] = ty;

    _transformController.value = matrix;
    setState(() => _zoom = clamped);
  }

  void _rotateRight() {
    setState(() => _quarterTurns = (_quarterTurns + 1) % 4);
  }

  void _reset() {
    _transformController.value = Matrix4.identity();
    setState(() {
      _zoom = 1.0;
      _quarterTurns = 0;
    });
  }

  Future<void> _exportCroppedPng() async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary = _boundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) {
        if (mounted) Navigator.of(context).pop(widget.imageBytes);
        return;
      }
      final image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final pngBytes = byteData?.buffer.asUint8List();
      if (mounted) {
        Navigator.of(context).pop(pngBytes ?? widget.imageBytes);
      }
    } catch (_) {
      if (mounted) {
        Navigator.of(context).pop(widget.imageBytes);
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;
    final scheme = Theme.of(context).colorScheme;

    return Dialog(
      backgroundColor: scheme.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: surface.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Text(
                    'Edit profile photo',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Rotate 90°',
                    visualDensity: VisualDensity.compact,
                    onPressed: _isExporting ? null : _rotateRight,
                    icon: const Icon(Icons.rotate_right_rounded, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Reset',
                    visualDensity: VisualDensity.compact,
                    onPressed: _isExporting ? null : _reset,
                    icon: const Icon(Icons.refresh_rounded, size: 19),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Square crop viewport with live circular guide overlay
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  width: _cropSize,
                  height: _cropSize,
                  child: Stack(
                    children: [
                      // Captured area (without dark guide mask)
                      RepaintBoundary(
                        key: _boundaryKey,
                        child: Container(
                          width: _cropSize,
                          height: _cropSize,
                          color: TalkuColors.darkCanvas,
                          child: InteractiveViewer(
                            transformationController: _transformController,
                            minScale: _minScale,
                            maxScale: _maxScale,
                            panEnabled: true,
                            scaleEnabled: true,
                            child: SizedBox(
                              width: _cropSize,
                              height: _cropSize,
                              child: Transform.rotate(
                                angle: _quarterTurns * (math.pi / 2),
                                child: Image.memory(
                                  widget.imageBytes,
                                  width: _cropSize,
                                  height: _cropSize,
                                  fit: BoxFit.cover,
                                  filterQuality: FilterQuality.medium,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),

                      // Non-interactive circular preview mask
                      IgnorePointer(
                        child: CustomPaint(
                          size: const Size(_cropSize, _cropSize),
                          painter: _CircularCropGuidePainter(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Zoom slider (ideal for desktop mouse & precise touch adjustments)
              Row(
                children: [
                  Icon(
                    Icons.zoom_out_rounded,
                    size: 18,
                    color: surface.mutedText,
                  ),
                  Expanded(
                    child: Slider(
                      value: _zoom,
                      min: _minScale,
                      max: _maxScale,
                      activeColor: scheme.primary,
                      onChanged: _isExporting ? null : _setZoomFromSlider,
                    ),
                  ),
                  Icon(
                    Icons.zoom_in_rounded,
                    size: 18,
                    color: surface.mutedText,
                  ),
                ],
              ),
              Text(
                'Drag to reposition · Pinch or slide to zoom',
                style: TextStyle(fontSize: 12, color: surface.mutedText),
              ),
              const SizedBox(height: 16),

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isExporting
                          ? null
                          : () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _isExporting ? null : _exportCroppedPng,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                      ),
                      child: _isExporting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('Save Photo'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CircularCropGuidePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 4;

    final scrimPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addOval(Rect.fromCircle(center: center, radius: radius))
      ..fillType = PathFillType.evenOdd;

    canvas.drawPath(
      scrimPath,
      Paint()..color = Colors.black.withValues(alpha: 0.56),
    );

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
