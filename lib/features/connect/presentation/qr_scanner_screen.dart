import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/core/widgets/talku_qr_code.dart';

/// Talku full-bleed back-camera QR scanner with corner reticle,
/// inline Flash toggle, "My QR" modal sheet, and "Photos" gallery scan.
class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({
    super.key,
    this.myName = 'You',
    this.myInviteCode = 'TALKU-8492',
  });

  final String myName;
  final String myInviteCode;

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen> {
  final MobileScannerController _controller = MobileScannerController(
    facing: CameraFacing.back,
    formats: const [BarcodeFormat.qrCode],
  );
  final _imagePicker = ImagePicker();
  bool _hasScanned = false;
  bool _torchOn = false;
  bool _analyzingImage = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_hasScanned) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw != null && raw.isNotEmpty) {
        _hasScanned = true;
        Navigator.of(context).pop(raw);
        return;
      }
    }
  }

  Future<void> _toggleTorch() async {
    try {
      await _controller.toggleTorch();
      if (mounted) setState(() => _torchOn = !_torchOn);
    } catch (_) {}
  }

  Future<void> _scanFromPhotos() async {
    if (_analyzingImage) return;
    final picked = await _imagePicker.pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) return;

    if (kIsWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Scanning from photos works on iOS and Android.'),
        ),
      );
      return;
    }

    setState(() => _analyzingImage = true);
    try {
      final capture = await _controller.analyzeImage(picked.path);
      final raw = capture?.barcodes
          .map((b) => b.rawValue?.trim())
          .firstWhere((v) => v != null && v.isNotEmpty, orElse: () => null);
      if (!mounted) return;
      if (raw != null) {
        _hasScanned = true;
        Navigator.of(context).pop(raw);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No QR code found in that image')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not read QR code from photo')),
        );
      }
    } finally {
      if (mounted) setState(() => _analyzingImage = false);
    }
  }

  void _showMyQrSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: TalkuColors.darkSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                widget.myName,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  color: TalkuColors.darkPrimaryInk,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Scan to add me on Talku',
                style: TextStyle(
                  fontSize: 13,
                  color: TalkuColors.darkMutedInk,
                ),
              ),
              const SizedBox(height: 18),
              TalkuQrCode(
                data: widget.myInviteCode,
                size: 196,
              ),
              const SizedBox(height: 14),
              Text(
                widget.myInviteCode,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.0,
                  color: TalkuColors.darkMutedInk,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: widget.myInviteCode),
                      );
                      Navigator.of(sheetContext).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Code copied')),
                      );
                    },
                    icon: const Icon(
                      Icons.copy_rounded,
                      size: 17,
                      color: TalkuColors.signalMint,
                    ),
                    label: const Text(
                      'Copy code',
                      style: TextStyle(color: TalkuColors.signalMint),
                    ),
                  ),
                  const SizedBox(width: 10),
                  TextButton(
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    child: const Text(
                      'Close',
                      style: TextStyle(color: TalkuColors.darkMutedInk),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.videocam_off_outlined,
                      size: 42,
                      color: TalkuColors.darkMutedInk,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      error.errorDetails?.message ??
                          'Could not access the back camera.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        color: TalkuColors.darkPrimaryInk,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Talku minimal corner-bracket viewfinder reticle
          IgnorePointer(
            child: Center(
              child: SizedBox(
                width: 232,
                height: 232,
                child: CustomPaint(
                  painter: _CornerReticlePainter(
                    color: Colors.white.withValues(alpha: 0.88),
                  ),
                ),
              ),
            ),
          ),

          if (_analyzingImage)
            Container(
              color: Colors.black.withValues(alpha: 0.45),
              child: const Center(
                child: CircularProgressIndicator(
                  color: TalkuColors.signalMint,
                  strokeWidth: 2.5,
                ),
              ),
            ),

          // Minimal top bar: < QR Code   [Flash]
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.55),
                    Colors.transparent,
                  ],
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 6, 8, 18),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(
                          CupertinoIcons.chevron_back,
                          size: 24,
                          color: Colors.white,
                        ),
                      ),
                      const Text(
                        'QR Code',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: _toggleTorch,
                        icon: Icon(
                          _torchOn
                              ? Icons.flash_on_rounded
                              : Icons.flash_off_rounded,
                          size: 22,
                          color:
                              _torchOn ? TalkuColors.signalMint : Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Bottom floating actions: My QR (left) & Photos (right)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.6),
                    Colors.transparent,
                  ],
                ),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(32, 24, 32, 26),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _ScannerActionButton(
                        icon: Icons.qr_code_2_rounded,
                        label: 'My QR',
                        onTap: _showMyQrSheet,
                      ),
                      _ScannerActionButton(
                        icon: Icons.photo_library_outlined,
                        label: 'Photos',
                        onTap: _scanFromPhotos,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScannerActionButton extends StatelessWidget {
  const _ScannerActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: TalkuColors.darkSurface.withValues(alpha: 0.78),
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              size: 24,
              color: TalkuColors.signalMint,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _CornerReticlePainter extends CustomPainter {
  const _CornerReticlePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const len = 30.0;
    const r = 18.0;
    final w = size.width;
    final h = size.height;

    final path = Path()
      // Top-left
      ..moveTo(0, len)
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..lineTo(len, 0)
      // Top-right
      ..moveTo(w - len, 0)
      ..lineTo(w - r, 0)
      ..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, len)
      // Bottom-left
      ..moveTo(0, h - len)
      ..lineTo(0, h - r)
      ..quadraticBezierTo(0, h, r, h)
      ..lineTo(len, h)
      // Bottom-right
      ..moveTo(w - len, h)
      ..lineTo(w - r, h)
      ..quadraticBezierTo(w, h, w, h - r)
      ..lineTo(w, h - len);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _CornerReticlePainter old) =>
      old.color != color;
}
