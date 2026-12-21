import 'package:flutter/material.dart';

/// App-wide theme mode controller allowing live switching between
/// System, Light, and Dark appearances inside Profile → Preferences.
class ThemeController extends ChangeNotifier {
  ThemeController._();

  static final ThemeController instance = ThemeController._();

  ThemeMode _mode = ThemeMode.system;

  ThemeMode get mode => _mode;

  void setMode(ThemeMode mode) {
    if (_mode == mode) return;
    _mode = mode;
    notifyListeners();
  }
}
