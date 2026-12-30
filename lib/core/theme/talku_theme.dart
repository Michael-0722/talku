import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:talku/core/theme/talku_colors.dart';

/// Restrained native Light & Dark themes for Talku.
abstract final class TalkuTheme {
  static ThemeData get light {
    const scheme = ColorScheme.light(
      primary: TalkuColors.deepEmerald,
      onPrimary: Colors.white,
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
      subtleFill: TalkuColors.lightSubtleSurface,
    );
  }

  static ThemeData get dark {
    const scheme = ColorScheme.dark(
      primary: TalkuColors.signalMint,
      onPrimary: Color(0xFF08140E),
      secondary: TalkuColors.signalMint,
      onSecondary: Color(0xFF08140E),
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
      subtleFill: TalkuColors.darkSubtleSurface,
    );
  }

  static ThemeData _baseTheme({
    required ColorScheme scheme,
    required Color scaffoldBg,
    required TalkuSurfaceTheme surfaceExtension,
    required Color mutedInk,
    required Color border,
    required Color subtleFill,
  }) {
    final textColor = scheme.onSurface;

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBg,
      splashFactory: kIsWeb ? NoSplash.splashFactory : null,
      hoverColor: textColor.withValues(alpha: 0.045),
      highlightColor: textColor.withValues(alpha: 0.06),
      focusColor: scheme.primary.withValues(alpha: 0.10),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: scheme.primary,
        selectionColor: scheme.primary.withValues(alpha: 0.20),
        selectionHandleColor: scheme.primary,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(5),
        radius: const Radius.circular(999),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.dragged)) {
            return mutedInk.withValues(alpha: 0.45);
          }
          return border;
        }),
      ),
      extensions: [surfaceExtension],
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        },
      ),
      textTheme: TextTheme(
        headlineMedium: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          color: textColor,
        ),
        titleLarge: TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
          color: textColor,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.15,
          color: textColor,
        ),
        bodyLarge: TextStyle(
          fontSize: 15,
          height: 1.38,
          color: textColor,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          height: 1.36,
          color: textColor,
        ),
        labelLarge: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: textColor,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          height: 1.3,
          color: mutedInk,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBg,
        foregroundColor: textColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.25,
          color: textColor,
        ),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 0.5, space: 0.5),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF1F2328),
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: subtleFill,
        hintStyle: TextStyle(color: mutedInk, fontSize: 15),
        labelStyle: TextStyle(color: mutedInk, fontSize: 14),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.primary, width: 1.2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: TalkuColors.coralRed, width: 1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: TalkuColors.coralRed, width: 1.2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          minimumSize: const Size(64, 48),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textColor,
          side: BorderSide(color: border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
