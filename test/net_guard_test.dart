import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/core/utils/net_guard.dart';
import 'package:talku/features/chat/data/chat_repository.dart';
import 'package:talku/features/chat/domain/chat_friend.dart';
import 'package:flutter/material.dart';

void main() {
  group('NetGuard resilience', () {
    test('retries transient TimeoutException and succeeds', () async {
      var attempts = 0;
      final result = await NetGuard.retryTransient(
        () async {
          attempts++;
          if (attempts < 3) {
            throw TimeoutException('simulated network hang');
          }
          return 'ok';
        },
        op: 'test.transient',
        maxAttempts: 3,
      );
      expect(result, 'ok');
      expect(attempts, 3);
    });

    test('never retries permanent AuthException or 23505 constraint error', () async {
      var authAttempts = 0;
      await expectLater(
        () => NetGuard.retryTransient(
          () async {
            authAttempts++;
            throw const AuthException('Invalid login credentials');
          },
          op: 'test.auth',
          maxAttempts: 3,
        ),
        throwsA(isA<AuthException>()),
      );
      expect(authAttempts, 1);

      var dupAttempts = 0;
      const dupErr = PostgrestException(message: 'duplicate key', code: '23505');
      expect(NetGuard.isDuplicateKey(dupErr), isTrue);
      await expectLater(
        () => NetGuard.retryTransient(
          () async {
            dupAttempts++;
            throw dupErr;
          },
          op: 'test.dup',
          maxAttempts: 3,
        ),
        throwsA(isA<PostgrestException>()),
      );
      expect(dupAttempts, 1);
    });
  });

  group('ChatRepository local-first caches & drafts', () {
    tearDown(ChatRepository.clearCache);

    test('persists drafts and inbox cache and clears cleanly on sign-out', () {
      ChatRepository.setDraft('friend-1', 'Half typed message');
      expect(ChatRepository.getDraft('friend-1'), 'Half typed message');

      ChatRepository.setCachedInbox(const [
        ChatFriend(
          id: 'friend-1',
          name: 'Anna',
          handle: '',
          avatarColor: Colors.green,
          isOnline: true,
          lastMessage: 'Hello',
          lastTime: 'Now',
          unreadCount: 1,
        ),
      ]);
      expect(ChatRepository.getCachedInbox()?.length, 1);

      ChatRepository.clearCache();
      expect(ChatRepository.getDraft('friend-1'), '');
      expect(ChatRepository.getCachedInbox(), isNull);
    });
  });
}
