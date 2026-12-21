import 'package:flutter/material.dart';

/// Restrained, human-crafted color tokens:
/// 90% neutral paper/carbon surfaces, 10% Talku Emerald accent.
abstract final class TalkuColors {
  // Brand & semantic accents
  static const Color signalMint = Color(0xFF00B862);
  static const Color deepEmerald = Color(0xFF008F4C);
  static const Color pineCharcoal = Color(0xFF111315);
  static const Color sageSlate = Color(0xFF6E747C);
  static const Color coralRed = Color(0xFFE04646);
  static const Color warmAmber = Color(0xFFD9901A);
  static const Color blushPink = Color(0xFFFF8FA3);

  // Light surfaces (Pure paper white + cool stone)
  static const Color lightCanvas = Color(0xFFFFFFFF);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSubtleSurface = Color(0xFFF2F4F6);
  static const Color lightBorder = Color(0xFFE7EAEE);
  static const Color lightOutgoingBubble = Color(0xFF008F4C);

  // Dark surfaces (True carbon graphite, zero swamp-green tint)
  static const Color darkCanvas = Color(0xFF0E1012);
  static const Color darkSurface = Color(0xFF14171A);
  static const Color darkSubtleSurface = Color(0xFF1C2024);
  static const Color darkBorder = Color(0xFF252A30);
  static const Color darkIncomingBubble = Color(0xFF1C2024);
  static const Color darkOutgoingBubble = Color(0xFF008F4C);
  static const Color darkPrimaryInk = Color(0xFFF3F4F6);
  static const Color darkOutgoingInk = Color(0xFFFFFFFF);
  static const Color darkMutedInk = Color(0xFF8C939D);
}

/// Theme extension for chat bubbles and neutral surface tokens.
@immutable
class TalkuSurfaceTheme extends ThemeExtension<TalkuSurfaceTheme> {
  const TalkuSurfaceTheme({
    required this.incomingBubble,
    required this.incomingText,
    required this.outgoingBubble,
    required this.outgoingText,
    required this.subtleSurface,
    required this.border,
    required this.mutedText,
    required this.accentText,
    required this.cardShadow,
  });

  final Color incomingBubble;
  final Color incomingText;
  final Color outgoingBubble;
  final Color outgoingText;
  final Color subtleSurface;
  final Color border;
  final Color mutedText;
  final Color accentText;
  final List<BoxShadow> cardShadow;

  static const light = TalkuSurfaceTheme(
    incomingBubble: TalkuColors.lightSubtleSurface,
    incomingText: TalkuColors.pineCharcoal,
    outgoingBubble: TalkuColors.lightOutgoingBubble,
    outgoingText: Colors.white,
    subtleSurface: TalkuColors.lightSubtleSurface,
    border: TalkuColors.lightBorder,
    mutedText: TalkuColors.sageSlate,
    accentText: TalkuColors.deepEmerald,
    cardShadow: [
      BoxShadow(
        color: Color(0x12000000),
        offset: Offset(0, 4),
        blurRadius: 14,
      ),
    ],
  );

  static const dark = TalkuSurfaceTheme(
    incomingBubble: TalkuColors.darkIncomingBubble,
    incomingText: TalkuColors.darkPrimaryInk,
    outgoingBubble: TalkuColors.darkOutgoingBubble,
    outgoingText: TalkuColors.darkOutgoingInk,
    subtleSurface: TalkuColors.darkSubtleSurface,
    border: TalkuColors.darkBorder,
    mutedText: TalkuColors.darkMutedInk,
    accentText: TalkuColors.signalMint,
    cardShadow: [
      BoxShadow(
        color: Color(0x40000000),
        offset: Offset(0, 6),
        blurRadius: 18,
      ),
    ],
  );

  @override
  TalkuSurfaceTheme copyWith({
    Color? incomingBubble,
    Color? incomingText,
    Color? outgoingBubble,
    Color? outgoingText,
    Color? subtleSurface,
    Color? border,
    Color? mutedText,
    Color? accentText,
    List<BoxShadow>? cardShadow,
  }) {
    return TalkuSurfaceTheme(
      incomingBubble: incomingBubble ?? this.incomingBubble,
      incomingText: incomingText ?? this.incomingText,
      outgoingBubble: outgoingBubble ?? this.outgoingBubble,
      outgoingText: outgoingText ?? this.outgoingText,
      subtleSurface: subtleSurface ?? this.subtleSurface,
      border: border ?? this.border,
      mutedText: mutedText ?? this.mutedText,
      accentText: accentText ?? this.accentText,
      cardShadow: cardShadow ?? this.cardShadow,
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
      subtleSurface: Color.lerp(subtleSurface, other.subtleSurface, t)!,
      border: Color.lerp(border, other.border, t)!,
      mutedText: Color.lerp(mutedText, other.mutedText, t)!,
      accentText: Color.lerp(accentText, other.accentText, t)!,
      cardShadow: t < 0.5 ? cardShadow : other.cardShadow,
    );
  }
}
