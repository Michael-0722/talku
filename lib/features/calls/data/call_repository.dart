import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/core/utils/net_guard.dart';
import 'package:talku/services/push_callkit_service.dart';
import 'package:talku/services/supabase_service.dart';

/// Persists call records and lifecycle transitions in `public.calls`.
class CallRepository {
  String? get _myId =>
      SupabaseService.isReady ? SupabaseService.client.auth.currentUser?.id : null;

  /// Inserts a new call row in `ringing` state and returns its generated UUID.
  Future<String?> createCall({
    required String calleeId,
    required bool isVideo,
  }) async {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return null;

    final row = await SupabaseService.client
        .from('calls')
        .insert({
          'caller_id': myId,
          'callee_id': calleeId,
          'call_type': isVideo ? 'video' : 'audio',
          'status': 'ringing',
        })
        .select('id')
        .single()
        .timeout(NetGuard.writeTimeout);

    return row['id'] as String;
  }

  /// Updates the status of a call row (`active`, `ended`, `missed`, `declined`).
  Future<void> updateCallStatus({
    required String callId,
    required String status,
  }) async {
    if (!SupabaseService.isReady) return;
    final payload = <String, dynamic>{'status': status};
    if (status == 'ended' || status == 'missed' || status == 'declined') {
      payload['ended_at'] = DateTime.now().toUtc().toIso8601String();
    }

    try {
      await SupabaseService.client
          .from('calls')
          .update(payload)
          .eq('id', callId)
          .timeout(NetGuard.hangupTimeout);
    } catch (e) {
      NetGuard.logOp('calls.updateStatus', id: callId, state: status, error: e);
    }
  }

  /// Fetches call history between the current user and [partnerId].
  Future<List<Map<String, dynamic>>> fetchCallHistory({
    required String partnerId,
    int limit = 30,
  }) async {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return [];

    final rows = await SupabaseService.client
        .from('calls')
        .select()
        .or(
          'and(caller_id.eq.$myId,callee_id.eq.$partnerId),'
          'and(caller_id.eq.$partnerId,callee_id.eq.$myId)',
        )
        .order('started_at', ascending: false)
        .limit(limit)
        .timeout(NetGuard.readTimeout);

    return List<Map<String, dynamic>>.from(rows.reversed);
  }

  /// Watches all inserts and status updates for calls between the current user
  /// and [partnerId] so chat timelines update live during and after calls.
  RealtimeChannel? subscribeToPartnerCalls({
    required String partnerId,
    required void Function() onChanged,
  }) {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return null;

    final pair = [myId, partnerId]..sort();
    return SupabaseService.client
        .channel('calls:${pair[0]}_${pair[1]}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'calls',
          callback: (payload) {
            final row = payload.newRecord.isNotEmpty
                ? payload.newRecord
                : payload.oldRecord;
            final caller = row['caller_id'] as String?;
            final callee = row['callee_id'] as String?;
            final belongs = (caller == myId && callee == partnerId) ||
                (caller == partnerId && callee == myId);
            if (belongs) onChanged();
          },
        )
        .subscribe();
  }

  /// Watches status updates for a specific call (e.g. callee declining or hanging up).
  /// Pass a distinct [subscriberTag] when multiple widgets listen to the same call
  /// so disposing one does not unsubscribe the other.
  RealtimeChannel? subscribeCallStatus({
    required String callId,
    required void Function(String status) onStatusChanged,
    String subscriberTag = 'default',
  }) {
    if (!SupabaseService.isReady) return null;

    return SupabaseService.client
        .channel('call-status:$callId:$subscriberTag')
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'calls',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: callId,
          ),
          callback: (payload) {
            final row = payload.newRecord;
            if (row['id'] != callId) return;
            final status = row['status'] as String?;
            if (status != null) onStatusChanged(status);
          },
        )
        .subscribe();
  }

  /// Listens via Supabase Realtime for incoming `ringing` calls addressed to the current user.
  RealtimeChannel? subscribeIncomingCalls({
    required void Function(IncomingCallData call) onIncomingCall,
  }) {
    final myId = _myId;
    if (!SupabaseService.isReady || myId == null) return null;

    return SupabaseService.client
        .channel('incoming-calls:$myId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'calls',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'callee_id',
            value: myId,
          ),
          callback: (payload) async {
            final row = payload.newRecord;
            if (row['callee_id'] != myId || row['status'] != 'ringing') return;

            final callerId = (row['caller_id'] as String?) ?? '';
            String callerName = 'Friend';
            try {
              final profile = await SupabaseService.client
                  .from('profiles')
                  .select('display_name')
                  .eq('id', callerId)
                  .maybeSingle();
              if (profile != null && profile['display_name'] != null) {
                callerName = profile['display_name'] as String;
              }
            } catch (_) {}

            onIncomingCall(
              IncomingCallData(
                callId: (row['id'] as String?) ?? '',
                callerId: callerId,
                callerName: callerName,
                isVideo: row['call_type'] == 'video',
              ),
            );
          },
        )
        .subscribe();
  }
}
