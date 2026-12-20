import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/core/config/env_config.dart';

/// Central accessor for the initialized Supabase client.
abstract final class SupabaseService {
  static bool _initialized = false;

  static bool get isReady => _initialized;

  static SupabaseClient get client => Supabase.instance.client;

  static Future<void> initialize() async {
    if (_initialized || !EnvConfig.isSupabaseConfigured) return;
    await Supabase.initialize(
      url: EnvConfig.supabaseUrl,
      anonKey: EnvConfig.supabaseAnonKey,
    );
    _initialized = true;
  }
}
