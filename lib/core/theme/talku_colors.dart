import 'package:flutter/material.dart';

/// Brand and semantic color tokens for Talku.
abstract final class TalkuColors {
  static const Color signalMint = Color(0xFF00C46A);
  static const Color deepEmerald = Color(0xFF008A4B);
  static const Color pineCharcoal = Color(0xFF0D2621);
  static const Color sageSlate = Color(0xFF5A706A);
  static const Color coralRed = Color(0xFFE5484D);
  static const Color warmAmber = Color(0xFFF5A623);
  static const Color blushPink = Color(0xFFFF8FA3);

  // Light surfaces
  static const Color lightCanvas = Color(0xFFF7FAF8);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightBorder = Color(0xFFE4ECE8);
  static const Color lightOutgoingBubble = Color(0xFFDCFCEB);

  // Dark surfaces (Midnight Pine)
  static const Color darkCanvas = Color(0xFF081412);
  static const Color darkSurface = Color(0xFF10221E);
  static const Color darkBorder = Color(0xFF1E3832);
  static const Color darkIncomingBubble = Color(0xFF162C27);
  static const Color darkOutgoingBubble = Color(0xFF0E4D37);
  static const Color darkPrimaryInk = Color(0xFFEEF6F3);
  static const Color darkOutgoingInk = Color(0xFFF2FBF7);
  static const Color darkMutedInk = Color(0xFF8BA69E);
}

/// Theme extension for chat bubbles and subtle surface borders.
@immutable
class TalkuSurfaceTheme extends ThemeExtension<TalkuSurfaceTheme> {
  const TalkuSurfaceTheme({
    required this.incomingBubble,
    required this.incomingText,
    required this.outgoingBubble,
    required this.outgoingText,
    required this.border,
    required this.mutedText,
    required this.accentText,
  });

  final Color incomingBubble;
  final Color incomingText;
  final Color outgoingBubble;
  final Color outgoingText;
  final Color border;
  final Color mutedText;
  final Color accentText;

  static const light = TalkuSurfaceTheme(
    incomingBubble: TalkuColors.lightSurface,
    incomingText: TalkuColors.pineCharcoal,
    outgoingBubble: TalkuColors.lightOutgoingBubble,
    outgoingText: TalkuColors.pineCharcoal,
    border: TalkuColors.lightBorder,
    mutedText: TalkuColors.sageSlate,
    accentText: TalkuColors.deepEmerald,
  );

  static const dark = TalkuSurfaceTheme(
    incomingBubble: TalkuColors.darkIncomingBubble,
    incomingText: TalkuColors.darkPrimaryInk,
    outgoingBubble: TalkuColors.darkOutgoingBubble,
    outgoingText: TalkuColors.darkOutgoingInk,
    border: TalkuColors.darkBorder,
    mutedText: TalkuColors.darkMutedInk,
    accentText: TalkuColors.signalMint,
  );

  @override
  TalkuSurfaceTheme copyWith({
    Color? incomingBubble,
    Color? incomingText,
    Color? outgoingBubble,
    Color? outgoingText,
    Color? border,
    Color? mutedText,
    Color? accentText,
  }) {
    return TalkuSurfaceTheme(
      incomingBubble: incomingBubble ?? this.incomingBubble,
      incomingText: incomingText ?? this.incomingText,
      outgoingBubble: outgoingBubble ?? this.outgoingBubble,
      outgoingText: outgoingText ?? this.outgoingText,
      border: border ?? this.border,
      mutedText: mutedText ?? this.mutedText,
      accentText: accentText ?? this.accentText,
    );
  }

  @override
  TalkuSurfaceTheme lerp(ThemeExtension<TalkuSurfaceTheme>? other, double t) {
    if (other is! TalkuSurfaceTheme) return this;
    return TalkuSurfaceTheme(
      incomingBubble: Color.lerp(incomingBubble, other.incomingBubble, t)!,
      incomingText: Color.lerp(incomingText, other.incomingText, t)!,
      outgoingBubble: Color.lerp(outgoingBubble, other.outgoingBubble, t)!,
      outgoingText: Color.lerp(outgoingText, other.outgoingText, t)!,
      border: Color.lerp(border, other.border, t)!,
      mutedText: Color.lerp(mutedText, other.mutedText, t)!,
      accentText: Color.lerp(accentText, other.accentText, t)!,
    );
  }
}
