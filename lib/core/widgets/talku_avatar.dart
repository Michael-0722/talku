import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:talku/core/theme/talku_colors.dart';

/// Quiet, matte avatar matching real messaging apps:
/// warm editorial matte fills, crisp single-letter initial, optional online dot.
class TalkuAvatar extends StatelessWidget {
  const TalkuAvatar({
    super.key,
    required this.name,
    this.radius = 22,
    this.imageUrl,
    this.accentOverride,
    this.isOnline = false,
    this.showOnlineDot = false,
    this.showStoryRing = false,
    this.dotBorderColor,
  });

  final String name;
  final double radius;
  final String? imageUrl;
  final Color? accentOverride;
  final bool isOnline;
  final bool showOnlineDot;
  final bool showStoryRing;
  final Color? dotBorderColor;

  // Editorial matte avatar tones: (Light bg, Light fg, Dark bg, Dark fg)
  static const List<(Color, Color, Color, Color)> _matteTones = [
    // Moss
    (Color(0xFFDFF0E8), Color(0xFF19593B), Color(0xFF233830), Color(0xFFCBE6DA)),
    // Slate
    (Color(0xFFE5E9EF), Color(0xFF364152), Color(0xFF2B333C), Color(0xFFDCE3EC)),
    // Plum
    (Color(0xFFEFE6F4), Color(0xFF553468), Color(0xFF362C3A), Color(0xFFE5D7EC)),
    // Navy
    (Color(0xFFE4EAF5), Color(0xFF2B446E), Color(0xFF273142), Color(0xFFD5E0F2)),
    // Ochre
    (Color(0xFFF2ECDF), Color(0xFF5E4B24), Color(0xFF3A3326), Color(0xFFEAE0CC)),
  ];

  String get _initial {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '?';
    return trimmed[0].toUpperCase();
  }

  (Color, Color) _resolveMatte(bool isDark) {
    if (accentOverride != null) {
      final base = accentOverride!;
      return (
        base.withValues(alpha: isDark ? 0.24 : 0.15),
        isDark ? Colors.white : TalkuColors.pineCharcoal,
      );
    }
    final hash = name.codeUnits.fold<int>(0, (acc, c) => acc + c);
    final tone = _matteTones[hash % _matteTones.length];
    return isDark ? (tone.$3, tone.$4) : (tone.$1, tone.$2);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final (bgColor, fgColor) = _resolveMatte(isDark);
    final diameter = radius * 2;
    final bgForDot =
        dotBorderColor ?? Theme.of(context).scaffoldBackgroundColor;

    final fallbackInitial = Center(
      child: Text(
        _initial,
        style: TextStyle(
          color: fgColor,
          fontSize: radius * 0.68,
          fontWeight: FontWeight.w600,
          height: 1.0,
        ),
      ),
    );

    final core = Container(
      width: diameter,
      height: diameter,
      decoration: BoxDecoration(
        color: bgColor,
        shape: BoxShape.circle,
      ),
      clipBehavior: Clip.antiAlias,
      child: (imageUrl != null && imageUrl!.isNotEmpty)
          ? CachedNetworkImage(
              imageUrl: imageUrl!,
              fit: BoxFit.cover,
              placeholder: (_, _) => fallbackInitial,
              errorWidget: (_, _, _) => fallbackInitial,
            )
          : fallbackInitial,
    );

    if (!showOnlineDot || !isOnline) return core;

    final dotSize = (radius * 0.48).clamp(10.0, 13.0);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        core,
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: dotSize,
            height: dotSize,
            decoration: BoxDecoration(
              color: TalkuColors.signalMint,
              shape: BoxShape.circle,
              border: Border.all(color: bgForDot, width: 2.3),
            ),
          ),
        ),
      ],
    );
  }
}
