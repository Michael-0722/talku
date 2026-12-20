import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:talku/core/theme/talku_colors.dart';

/// Full-screen image viewer with smooth edge-to-edge pinch and double-tap zoom.
class MediaViewerScreen extends StatefulWidget {
  const MediaViewerScreen({
    super.key,
    this.caption = '',
    this.imageUrl,
  });

  final String caption;
  final String? imageUrl;

  @override
  State<MediaViewerScreen> createState() => _MediaViewerScreenState();
}

class _MediaViewerScreenState extends State<MediaViewerScreen> {
  final _transformController = TransformationController();
  TapDownDetails? _doubleTapDetails;

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  void _handleDoubleTap() {
    if (_transformController.value != Matrix4.identity()) {
      _transformController.value = Matrix4.identity();
      return;
    }
    final pos = _doubleTapDetails?.localPosition ?? Offset.zero;
    const zoom = 2.5;
    _transformController.value = Matrix4.identity()
      ..translateByDouble(-pos.dx * (zoom - 1), -pos.dy * (zoom - 1), 0, 1)
      ..scaleByDouble(zoom, zoom, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.black.withValues(alpha: 0.45),
        foregroundColor: Colors.white,
        shape: const Border(),
        title: Text(
          widget.caption.isEmpty ? 'Photo' : widget.caption,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        ),
      ),
      body: GestureDetector(
        onDoubleTapDown: (details) => _doubleTapDetails = details,
        onDoubleTap: _handleDoubleTap,
        child: InteractiveViewer(
          transformationController: _transformController,
          minScale: 1.0,
          maxScale: 4.5,
          panEnabled: true,
          scaleEnabled: true,
          child: SizedBox.expand(
            child: Center(
              child: widget.imageUrl != null && widget.imageUrl!.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: widget.imageUrl!,
                      fit: BoxFit.contain,
                      width: double.infinity,
                      placeholder: (_, _) => const CircularProgressIndicator(
                        color: TalkuColors.signalMint,
                      ),
                      errorWidget: (_, _, _) => const Icon(
                        Icons.broken_image_outlined,
                        color: TalkuColors.darkMutedInk,
                        size: 64,
                      ),
                    )
                  : Container(
                      width: 300,
                      height: 300,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF0E4D37), Color(0xFF00C46A)],
                        ),
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.photo_outlined,
                          color: Colors.white,
                          size: 72,
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
