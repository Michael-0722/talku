import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:talku/app.dart';
import 'package:talku/services/push_callkit_service.dart';
import 'package:talku/services/supabase_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await SupabaseService.initialize().timeout(const Duration(seconds: 6));
  } catch (e) {
    debugPrint('Talku Supabase init warning: $e');
  }
  runApp(const ProviderScope(child: TalkuApp()));
  // Initialize Firebase asynchronously so startup never hangs without config files.
  unawaited(PushCallkitService.initializeFirebase());
}
