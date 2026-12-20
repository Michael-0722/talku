import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:talku/core/theme/talku_colors.dart';

/// Displays the Happy Wink Talku icon and optional "Talku" wordmark.
class TalkuLogo extends StatelessWidget {
  const TalkuLogo({
    super.key,
    this.iconSize = 68,
    this.showWordmark = true,
  });

  final double iconSize;
  final bool showWordmark;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SvgPicture.asset(
          'assets/icons/talku_icon.svg',
          width: iconSize,
          height: iconSize,
          semanticsLabel: 'Talku logo',
        ),
        if (showWordmark) ...[
          const SizedBox(height: 12),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'Talk',
                  style: TextStyle(color: onSurface),
                ),
                const TextSpan(
                  text: 'u',
                  style: TextStyle(color: TalkuColors.signalMint),
                ),
              ],
            ),
            style: const TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            ),
          ),
        ],
      ],
    );
  }
}
