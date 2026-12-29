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

  /// Safely unsubscribes and removes a Realtime channel from the client registry
  /// so reusing the same topic later never collides with a stale channel.
  static Future<void> removeChannel(RealtimeChannel? channel) async {
    if (channel == null || !_initialized) return;
    try {
      await client.removeChannel(channel);
    } catch (_) {
      try {
        await channel.unsubscribe();
      } catch (_) {}
    }
  }
}
