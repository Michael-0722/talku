import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Shared latency budgets, transient retry with exponential backoff + jitter,
/// idempotency helpers, and secret-free structured diagnostics.
abstract final class NetGuard {
  static const Duration readTimeout = Duration(seconds: 10);
  static const Duration writeTimeout = Duration(seconds: 10);
  static const Duration uploadTimeout = Duration(seconds: 25);
  static const Duration hangupTimeout = Duration(seconds: 4);

  static final math.Random _rng = math.Random();

  /// Returns true if [error] is a Postgres unique-key violation (`23505`),
  /// indicating an idempotent retry of a write that already succeeded.
  static bool isDuplicateKey(Object error) {
    return error is PostgrestException && error.code == '23505';
  }

  /// Returns true only for transient failures (timeouts, network/socket drops,
  /// HTTP 408/429/5xx). Never retries permanent 4xx/auth/validation errors.
  static bool isTransient(Object error) {
    if (error is TimeoutException) return true;
    if (error is AuthException || error is StateError || error is ArgumentError) {
      return false;
    }
    if (error is PostgrestException) {
      final code = error.code ?? '';
      // Postgres 22xxx/23xxx/42xxx are client/data/permission errors — never retry.
      if (code.startsWith('22') ||
          code.startsWith('23') ||
          code.startsWith('42') ||
          code == 'PGRST116' ||
          code == 'PGRST301') {
        return false;
      }
      final msg = error.message.toLowerCase();
      return msg.contains('timeout') ||
          msg.contains('502') ||
          msg.contains('503') ||
          msg.contains('504') ||
          msg.contains('429') ||
          msg.contains('network');
    }
    if (error is StorageException) {
      final status = int.tryParse(error.statusCode ?? '');
      if (status != null) {
        return status == 408 || status == 429 || status >= 500;
      }
    }
    final text = error.toString().toLowerCase();
    return text.contains('socketexception') ||
        text.contains('clientexception') ||
        text.contains('failed host lookup') ||
        text.contains('connection closed') ||
        text.contains('connection reset') ||
        text.contains('xmlhttprequest') ||
        text.contains('failed to fetch') ||
        text.contains('timed out');
  }

  /// Runs [action] with a hard [timeout] per attempt and exponential backoff +
  /// jitter for transient errors up to [maxAttempts].
  static Future<T> retryTransient<T>(
    Future<T> Function() action, {
    required String op,
    Duration timeout = readTimeout,
    int maxAttempts = 3,
    String? correlationId,
  }) async {
    final sw = Stopwatch()..start();
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        return await action().timeout(timeout);
      } catch (e) {
        final shouldRetry = attempt < maxAttempts && isTransient(e);
        logOp(
          op,
          id: correlationId,
          state: shouldRetry ? 'retry_$attempt' : 'failed',
          ms: sw.elapsedMilliseconds,
          error: e,
        );
        if (!shouldRetry) rethrow;
        final baseMs = 280 * (1 << (attempt - 1));
        final jitterMs = _rng.nextInt(180);
        await Future<void>.delayed(Duration(milliseconds: baseMs + jitterMs));
      }
    }
    throw StateError('Unreachable retry state for $op');
  }

  /// Structured, secret-free diagnostic log line.
  static void logOp(
    String op, {
    String? id,
    String? state,
    int? ms,
    Object? error,
  }) {
    final parts = <String>[
      'Talku[$op]',
      if (id != null && id.isNotEmpty) 'id=${id.length > 8 ? id.substring(0, 8) : id}',
      if (state != null) 'state=$state',
      if (ms != null) 'ms=$ms',
      if (error != null) 'err=${error.runtimeType}',
    ];
    debugPrint(parts.join(' '));
  }
}
