/// Compile-time environment configuration.
/// Values can be overridden via `--dart-define-from-file=.env`.
abstract final class EnvConfig {
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://vemakvrtgyeakbxdjykg.supabase.co',
  );
  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_UYnjq7u9_ON1yzutvIcq0Q__qtfI--V',
  );

  static const String stunUrl = String.fromEnvironment(
    'STUN_URL',
    defaultValue: 'stun:stun.l.google.com:19302',
  );

  static const String turnUrl = String.fromEnvironment(
    'TURN_URL',
    defaultValue: 'turn:a.relay.metered.ca:80',
  );
  static const String turnUsername = String.fromEnvironment(
    'TURN_USERNAME',
    defaultValue: 'openrelayproject',
  );
  static const String turnCredential = String.fromEnvironment(
    'TURN_CREDENTIAL',
    defaultValue: 'openrelayproject',
  );

  static bool get isSupabaseConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
