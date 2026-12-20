import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/services/supabase_service.dart';

/// Handles Supabase authentication (Sign In, Create Account, Sign Out).
class AuthRepository {
  SupabaseClient get _client => SupabaseService.client;

  User? get currentUser =>
      SupabaseService.isReady ? _client.auth.currentUser : null;

  Stream<AuthState> get authStateChanges => _client.auth.onAuthStateChange;

  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) {
    return _client.auth.signInWithPassword(email: email, password: password);
  }

  Future<AuthResponse> signUp({
    required String displayName,
    required String email,
    required String password,
  }) {
    return _client.auth.signUp(
      email: email,
      password: password,
      data: {'display_name': displayName},
    );
  }

  Future<void> signOut() async {
    if (!SupabaseService.isReady) return;
    await _client.auth.signOut();
  }
}
