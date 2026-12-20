import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:talku/core/theme/talku_colors.dart';

/// Material 3 Light & Dark themes for Talku.
abstract final class TalkuTheme {
  static ThemeData get light {
    const scheme = ColorScheme.light(
      primary: TalkuColors.signalMint,
      onPrimary: TalkuColors.darkCanvas,
      secondary: TalkuColors.deepEmerald,
      onSecondary: Colors.white,
      surface: TalkuColors.lightSurface,
      onSurface: TalkuColors.pineCharcoal,
      error: TalkuColors.coralRed,
      onError: Colors.white,
      outline: TalkuColors.lightBorder,
    );

    return _baseTheme(
      scheme: scheme,
      scaffoldBg: TalkuColors.lightCanvas,
      surfaceExtension: TalkuSurfaceTheme.light,
      mutedInk: TalkuColors.sageSlate,
      border: TalkuColors.lightBorder,
    );
  }

  static ThemeData get dark {
    const scheme = ColorScheme.dark(
      primary: TalkuColors.signalMint,
      onPrimary: TalkuColors.darkCanvas,
      secondary: TalkuColors.signalMint,
      onSecondary: TalkuColors.darkCanvas,
      surface: TalkuColors.darkSurface,
      onSurface: TalkuColors.darkPrimaryInk,
      error: TalkuColors.coralRed,
      onError: Colors.white,
      outline: TalkuColors.darkBorder,
    );

    return _baseTheme(
      scheme: scheme,
      scaffoldBg: TalkuColors.darkCanvas,
      surfaceExtension: TalkuSurfaceTheme.dark,
      mutedInk: TalkuColors.darkMutedInk,
      border: TalkuColors.darkBorder,
    );
  }

  static ThemeData _baseTheme({
    required ColorScheme scheme,
    required Color scaffoldBg,
    required TalkuSurfaceTheme surfaceExtension,
    required Color mutedInk,
    required Color border,
  }) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBg,
      extensions: [surfaceExtension],
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        shape: Border(bottom: BorderSide(color: border, width: 0.5)),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 0.5, space: 0.5),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        hintStyle: TextStyle(color: mutedInk),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: TalkuColors.signalMint, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: TalkuColors.signalMint,
          foregroundColor: TalkuColors.darkCanvas,
          minimumSize: const Size.fromHeight(50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
