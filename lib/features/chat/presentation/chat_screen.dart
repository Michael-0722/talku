import 'dart:async';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/core/widgets/talku_avatar.dart';
import 'package:talku/features/calls/data/call_repository.dart';
import 'package:talku/features/calls/presentation/active_call_overlay.dart';
import 'package:talku/features/chat/data/chat_repository.dart';
import 'package:talku/features/chat/data/chat_sound_service.dart';
import 'package:talku/features/chat/data/presence_service.dart';
import 'package:talku/features/chat/domain/chat_message.dart';
import 'package:talku/features/chat/presentation/chat_info_screen.dart';
import 'package:talku/features/chat/presentation/emoji_picker_panel.dart';
import 'package:talku/features/chat/presentation/media_viewer_screen.dart';
import 'package:talku/features/chat/presentation/voice_note_widgets.dart';
import 'package:talku/services/supabase_service.dart';

/// 1-on-1 chat screen with clustered message rhythm, live theme tinting,
/// structured reply quotes, floating reaction badges, and P2P calls.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    this.partnerId,
    this.partnerName = 'Alex',
    this.isPartnerOnline = true,
    this.showBackButton = true,
  });

  final String? partnerId;
  final String partnerName;
  final bool isPartnerOnline;
  final bool showBackButton;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final _textController = TextEditingController();
  final _scrollController = ScrollController();
  late final FocusNode _composerFocusNode;
  final _chatRepo = ChatRepository();
  final _soundService = ChatSoundService();
  final _callRepo = CallRepository();
  final _presenceService = PresenceService();
  final _imagePicker = ImagePicker();
  final _audioRecorder = AudioRecorder();
  final _audioPlayer = AudioPlayer();

  RealtimeChannel? _messagesChannel;
  RealtimeChannel? _callsChannel;
  RealtimeChannel? _reactionsChannel;
  RealtimeChannel? _settingsChannel;
  bool _showEmojiPicker = false;
  StreamSubscription<PlayerState>? _playerSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  String? _playingAudioId;
  Duration _audioPosition = Duration.zero;
  Duration _audioDuration = Duration.zero;
  bool _isRecording = false;
  bool _isRecordingPaused = false;
  bool _webRecordingUsedAac = false;
  int _recordSeconds = 0;
  Timer? _recordTimer;
  Timer? _ampTimer;
  final math.Random _rng = math.Random();
  List<double> _liveAmplitudes = List<double>.filled(18, 0.25);
  final List<double> _recordedPeaks = [];
  bool _isPartnerTyping = false;
  int _lastDraftLength = 0;
  bool _isLoading = false;
  bool _isUploadingMedia = false;
  String? _loadError;
  Color _chatThemeColor = TalkuColors.deepEmerald;
  String _quickEmoji = '👍';
  bool _isMuted = false;
  late String _partnerDisplayName = widget.partnerName;
  ChatMessage? _selectedMessage;
  ChatMessage? _replyingTo;
  final Map<String, String> _reactions = {};
  static const List<String> _reactionEmojis = [
    '❤️',
    '😂',
    '🔥',
    '👍',
    '😮',
    '😢',
  ];

  late List<ChatMessage> _messages;

  bool get _isLive => SupabaseService.isReady && widget.partnerId != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _composerFocusNode = FocusNode(onKeyEvent: _handleComposerKeyEvent);
    _messages = _isLive ? [] : List<ChatMessage>.from(_demoMessages);
    if (widget.partnerId != null) {
      final savedDraft = ChatRepository.getDraft(widget.partnerId!);
      if (savedDraft.isNotEmpty) {
        _textController.text = savedDraft;
      }
      final cachedCustom =
          ChatRepository.getCachedCustomization(widget.partnerId!);
      if (cachedCustom != null) {
        _applyCustomization(cachedCustom);
      }
      final cachedReactions =
          ChatRepository.getCachedReactions(widget.partnerId!);
      if (cachedReactions != null) {
        _reactions.addAll(cachedReactions);
      }
    }
    _textController.addListener(_persistDraft);

    _playerSub = _audioPlayer.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed && mounted) {
        setState(() {
          _playingAudioId = null;
          _audioPosition = Duration.zero;
        });
      }
    });
    _positionSub = _audioPlayer.positionStream.listen((pos) {
      if (mounted && _playingAudioId != null) {
        setState(() => _audioPosition = pos);
      }
    });
    _durationSub = _audioPlayer.durationStream.listen((dur) {
      if (mounted && dur != null) {
        setState(() => _audioDuration = dur);
      }
    });

    if (_isLive) {
      _initRealtimeChat();
    } else {
      _jumpToBottom();
    }
  }

  ChatMessage _mapCallRowToMessage(Map<String, dynamic> row, String? myId) {
    final startedRaw = row['started_at'] as String?;
    final endedRaw = row['ended_at'] as String?;
    final started =
        startedRaw != null ? DateTime.tryParse(startedRaw)?.toLocal() : null;
    final ended =
        endedRaw != null ? DateTime.tryParse(endedRaw)?.toLocal() : null;
    final isVideo = row['call_type'] == 'video';
    final status = (row['status'] as String?) ?? 'ended';
    final isMe = row['caller_id'] == myId;
    final timeStr = started != null ? DateFormat('h:mm a').format(started) : '';
    final typeWord = isVideo ? 'video' : 'audio';
    final dirWord = isMe ? 'Outgoing' : 'Incoming';

    String label;
    if (status == 'ringing') {
      label = isMe ? 'Calling ($typeWord)...' : 'Incoming $typeWord call...';
    } else if (status == 'active') {
      label = 'Ongoing $typeWord call';
    } else if (status == 'missed') {
      label = 'Missed $typeWord call';
    } else if (status == 'declined') {
      label = 'Declined $typeWord call';
    } else if (started != null && ended != null) {
      label =
          '$dirWord $typeWord call ended · ${_formatHumanCallDuration(ended.difference(started))}';
    } else {
      label = '$dirWord $typeWord call ended';
    }

    final sortTime = (ended != null &&
            (status == 'ended' || status == 'missed' || status == 'declined'))
        ? ended
        : started;

    return ChatMessage(
      id: 'call_${row['id']}',
      isMe: isMe,
      type: ChatMessageType.callEvent,
      text: label,
      durationLabel: status,
      timestamp: timeStr,
      createdAt: sortTime,
    );
  }

  Future<void> _refreshCallHistory() async {
    if (!_isLive) return;
    final partnerId = widget.partnerId!;
    final myId = SupabaseService.client.auth.currentUser?.id;
    try {
      final calls = await _callRepo.fetchCallHistory(partnerId: partnerId);
      if (!mounted) return;
      final callEvents =
          calls.map((row) => _mapCallRowToMessage(row, myId)).toList();
      final nonCallMessages = _messages
          .where((m) => m.type != ChatMessageType.callEvent)
          .toList();
      final combined = [...nonCallMessages, ...callEvents]
        ..sort((a, b) {
          final at = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final bt = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return at.compareTo(bt);
        });
      setState(() => _messages = combined);
      ChatRepository.setCachedMessages(partnerId, combined);
      _scrollToBottom();
    } catch (_) {}
  }

  KeyEventResult _handleComposerKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final isEnter = event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!isEnter) return KeyEventResult.ignored;
    // Shift+Enter inserts a newline; plain Enter sends immediately (desktop/web).
    if (HardwareKeyboard.instance.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    if (_textController.text.trim().isNotEmpty) {
      unawaited(_sendText());
    }
    return KeyEventResult.handled;
  }

  void _insertEmoji(String emoji) {
    final text = _textController.text;
    final sel = _textController.selection;
    final start = sel.isValid && sel.start >= 0 ? sel.start : text.length;
    final end = sel.isValid && sel.end >= 0 ? sel.end : text.length;
    final updated = text.replaceRange(start, end, emoji);
    _textController.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
    setState(() {});
  }

  void _applyCustomization(ConversationCustomization custom) {
    if (custom.themeColorValue != null) {
      _chatThemeColor = Color(custom.themeColorValue!);
    }
    if (custom.quickEmoji != null && custom.quickEmoji!.isNotEmpty) {
      _quickEmoji = custom.quickEmoji!;
    }
    if (custom.nickname != null && custom.nickname!.trim().isNotEmpty) {
      _partnerDisplayName = custom.nickname!.trim();
    }
    _isMuted = custom.isMuted;
  }

  void _toggleReaction(ChatMessage msg, String emoji) {
    final existing = _reactions[msg.id];
    final next = existing == emoji ? null : emoji;
    setState(() {
      if (next == null) {
        _reactions.remove(msg.id);
      } else {
        _reactions[msg.id] = next;
      }
      _selectedMessage = null;
    });
    if (_isLive && widget.partnerId != null) {
      ChatRepository.setCachedReactions(widget.partnerId!, _reactions);
      if (msg.type != ChatMessageType.callEvent) {
        unawaited(
          _chatRepo.setMessageReaction(messageId: msg.id, emoji: next),
        );
      }
    }
  }

  void _persistDraft() {
    final partnerId = widget.partnerId;
    if (partnerId == null) return;
    ChatRepository.setDraft(partnerId, _textController.text);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _isLive) {
      unawaited(_syncHistory(silent: true));
    }
  }

  Future<void> _syncHistory({bool silent = false}) async {
    final partnerId = widget.partnerId;
    if (!_isLive || partnerId == null) return;
    final myId = SupabaseService.client.auth.currentUser?.id;
    if (!silent && _messages.isEmpty) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }
    try {
      final results = await Future.wait<dynamic>([
        _chatRepo.fetchMessages(partnerId: partnerId),
        _callRepo.fetchCallHistory(partnerId: partnerId),
        _chatRepo.fetchCustomization(partnerId),
      ]);
      final history = results[0] as List<ChatMessage>;
      final calls = results[1] as List<Map<String, dynamic>>;
      final custom = results[2] as ConversationCustomization;
      final msgIds = history.map((m) => m.id).toList();
      final reactions = await _chatRepo.fetchReactions(partnerId, msgIds);
      final callEvents =
          calls.map((row) => _mapCallRowToMessage(row, myId)).toList();

      // Preserve any local unsent/failed optimistic messages not yet on server.
      final serverIds = history.map((m) => m.id).toSet();
      final pendingLocal = _messages.where(
        (m) =>
            m.deliveryStatus != MessageDeliveryStatus.sent &&
            !serverIds.contains(m.id),
      );

      final combined = [...history, ...pendingLocal, ...callEvents]
        ..sort((a, b) {
          final at = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final bt = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return at.compareTo(bt);
        });

      ChatRepository.setCachedMessages(partnerId, combined);
      if (mounted) {
        setState(() {
          _messages = combined;
          _loadError = null;
          _applyCustomization(custom);
          _reactions
            ..clear()
            ..addAll(reactions);
        });
        if (!silent) _jumpToBottom();
      }
      await _chatRepo.markConversationRead(partnerId);
    } catch (_) {
      if (mounted && _messages.isEmpty) {
        setState(() => _loadError = 'Could not load messages. Tap to retry.');
      }
    } finally {
      if (mounted && !silent) setState(() => _isLoading = false);
    }
  }

  Future<void> _initRealtimeChat() async {
    final partnerId = widget.partnerId!;
    final cached = ChatRepository.getCachedMessages(partnerId);
    if (cached != null && cached.isNotEmpty) {
      // Stale-while-revalidate: render cached chat immediately with zero spinner.
      setState(() {
        _messages = cached;
        _isLoading = false;
      });
      _jumpToBottom();
    }
    await _syncHistory(silent: cached != null && cached.isNotEmpty);

    if (!mounted) return;

    _messagesChannel = _chatRepo.subscribeToConversation(
      partnerId: partnerId,
      onInsert: (msg) {
        if (!mounted) return;
        final existingIdx = _messages.indexWhere((m) => m.id == msg.id);
        if (existingIdx != -1) {
          // Deterministically reconcile optimistic sending/failed item with server row.
          setState(() {
            _messages[existingIdx] = msg.copyWith(
              deliveryStatus: MessageDeliveryStatus.sent,
            );
          });
          ChatRepository.setCachedMessages(partnerId, _messages);
          return;
        }
        setState(() => _messages.add(msg));
        ChatRepository.setCachedMessages(partnerId, _messages);
        _scrollToBottom();
        if (!msg.isMe) {
          if (!_isMuted) unawaited(_soundService.playReceive());
          _chatRepo.markConversationRead(partnerId);
        }
      },
      onRead: (messageId) {
        if (!mounted) return;
        final idx = _messages.indexWhere((m) => m.id == messageId);
        if (idx == -1) return;
        final wasUnread = !_messages[idx].isRead;
        setState(() {
          _messages[idx] = _messages[idx].copyWith(isRead: true);
        });
        ChatRepository.setCachedMessages(partnerId, _messages);
        if (wasUnread) {
          unawaited(_soundService.playSeen());
        }
      },
      onDelete: (messageId) {
        if (!mounted) return;
        final before = _messages.length;
        setState(() {
          _messages.removeWhere((m) => m.id == messageId);
        });
        if (_messages.length != before) {
          ChatRepository.setCachedMessages(partnerId, _messages);
        }
      },
    );

    _callsChannel = _callRepo.subscribeToPartnerCalls(
      partnerId: partnerId,
      onChanged: _refreshCallHistory,
    );

    _reactionsChannel = _chatRepo.subscribeToReactions(
      partnerId: partnerId,
      isTrackedMessage: (msgId) => _messages.any((m) => m.id == msgId),
      onChanged: (msgId, emoji) {
        if (!mounted) return;
        setState(() {
          if (emoji == null || emoji.isEmpty) {
            _reactions.remove(msgId);
          } else {
            _reactions[msgId] = emoji;
          }
        });
        ChatRepository.setCachedReactions(partnerId, _reactions);
      },
    );

    _settingsChannel = _chatRepo.subscribeToSharedSettings(
      partnerId: partnerId,
      onChanged: (colorVal, emoji) {
        if (!mounted) return;
        setState(() {
          if (colorVal != null) _chatThemeColor = Color(colorVal);
          if (emoji != null && emoji.isNotEmpty) _quickEmoji = emoji;
        });
      },
    );

    _presenceService.joinTypingChannel(
      partnerId: partnerId,
      onPartnerTyping: (typing) {
        if (mounted) setState(() => _isPartnerTyping = typing);
      },
    );
  }

  static const List<ChatMessage> _demoMessages = [
    ChatMessage(
      id: '1',
      isMe: false,
      type: ChatMessageType.text,
      text: 'Hey! Just got home from work.',
      timestamp: '9:35 PM',
    ),
    ChatMessage(
      id: '2',
      isMe: false,
      type: ChatMessageType.text,
      text: 'Free for a quick call tonight?',
      timestamp: '9:35 PM',
    ),
    ChatMessage(
      id: '3',
      isMe: true,
      type: ChatMessageType.text,
      text: 'Yep, give me two minutes',
      timestamp: '9:36 PM',
    ),
    ChatMessage(
      id: '4',
      isMe: true,
      type: ChatMessageType.audio,
      durationLabel: '0:08',
      timestamp: '9:36 PM',
    ),
    ChatMessage(
      id: '5',
      isMe: true,
      type: ChatMessageType.callEvent,
      text: 'Outgoing audio call ended · 4m 12s',
      durationLabel: 'ended',
      timestamp: '9:41 PM',
    ),
  ];

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _textController.removeListener(_persistDraft);
    _recordTimer?.cancel();
    _ampTimer?.cancel();
    unawaited(SupabaseService.removeChannel(_messagesChannel));
    unawaited(SupabaseService.removeChannel(_callsChannel));
    unawaited(SupabaseService.removeChannel(_reactionsChannel));
    unawaited(SupabaseService.removeChannel(_settingsChannel));
    _messagesChannel = null;
    _callsChannel = null;
    _reactionsChannel = null;
    _settingsChannel = null;
    unawaited(_presenceService.leaveTyping());
    _playerSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _audioPlayer.dispose();
    _audioRecorder.dispose();
    unawaited(_soundService.dispose());
    _composerFocusNode.dispose();
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  String _nowLabel() => DateFormat('h:mm a').format(DateTime.now());

  static String _formatHumanCallDuration(Duration diff) {
    final mins = diff.inMinutes;
    final secs = diff.inSeconds % 60;
    if (mins > 0) {
      return secs > 0 ? '${mins}m ${secs}s' : '${mins}m';
    }
    return '${secs}s';
  }

  static String _humanizeMmSs(String raw) {
    final parts = raw.split(':');
    if (parts.length == 2) {
      final mins = int.tryParse(parts[0]) ?? 0;
      final secs = int.tryParse(parts[1]) ?? 0;
      if (mins > 0) {
        return secs > 0 ? '${mins}m ${secs}s' : '${mins}m';
      }
      return '${secs}s';
    }
    return raw;
  }

  String _dateSeparatorLabel(ChatMessage msg) {
    final dt = msg.createdAt;
    if (dt == null) {
      return msg.timestamp.isNotEmpty ? 'Today, ${msg.timestamp}' : 'Today';
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final msgDay = DateTime(dt.year, dt.month, dt.day);
    final diffDays = today.difference(msgDay).inDays;
    final timePart = DateFormat('h:mm a').format(dt);

    if (diffDays <= 0) return 'Today, $timePart';
    if (diffDays == 1) return 'Yesterday, $timePart';
    if (dt.year == now.year) return '${DateFormat('MMM d').format(dt)}, $timePart';
    return '${DateFormat('MMM d, y').format(dt)}, $timePart';
  }

  bool _hasLongTimeGap(DateTime? a, DateTime? b) {
    if (a == null || b == null) return false;
    return b.difference(a).inMinutes.abs() >= 60;
  }

  bool _isSameCalendarDay(DateTime? a, DateTime? b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  String _formatSeconds(int total) {
    final m = total ~/ 60;
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _sendLiteralText(String rawText) async {
    final raw = rawText.trim();
    if (raw.isEmpty) return;

    final replyPreview = _replyingTo;
    String cleanQuote = '';
    if (replyPreview != null) {
      cleanQuote = replyPreview.type == ChatMessageType.image
          ? 'Photo'
          : (replyPreview.type == ChatMessageType.audio
              ? 'Voice note'
              : _extractBodyText(replyPreview.text));
    }
    final text = cleanQuote.isNotEmpty ? '↩ "$cleanQuote"\n$raw' : raw;
    setState(() => _replyingTo = null);
    unawaited(_soundService.playSend());

    if (_isLive) {
      _presenceService.sendTyping(false);
      final partnerId = widget.partnerId!;
      final optimistic = ChatMessage(
        id: _chatRepo.newMessageId(),
        isMe: true,
        type: ChatMessageType.text,
        text: text,
        isRead: false,
        timestamp: _nowLabel(),
        createdAt: DateTime.now(),
        deliveryStatus: MessageDeliveryStatus.sending,
      );
      setState(() => _messages.add(optimistic));
      ChatRepository.setCachedMessages(partnerId, _messages);
      _scrollToBottom();
      await _deliverTextMessage(optimistic);
      return;
    }

    setState(() {
      _messages.add(
        ChatMessage(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          isMe: true,
          type: ChatMessageType.text,
          text: text,
          timestamp: _nowLabel(),
          createdAt: DateTime.now(),
        ),
      );
    });
    _scrollToBottom();
  }

  Future<void> _deliverTextMessage(ChatMessage optimistic) async {
    final partnerId = widget.partnerId;
    if (partnerId == null) return;
    try {
      await _chatRepo.sendTextMessage(
        partnerId: partnerId,
        content: optimistic.text,
        messageId: optimistic.id,
      );
      if (!mounted) return;
      final idx = _messages.indexWhere((m) => m.id == optimistic.id);
      if (idx != -1 &&
          _messages[idx].deliveryStatus != MessageDeliveryStatus.sent) {
        setState(() {
          _messages[idx] = _messages[idx].copyWith(
            deliveryStatus: MessageDeliveryStatus.sent,
          );
        });
        ChatRepository.setCachedMessages(partnerId, _messages);
      }
    } catch (_) {
      if (!mounted) return;
      final idx = _messages.indexWhere((m) => m.id == optimistic.id);
      if (idx != -1) {
        setState(() {
          _messages[idx] = _messages[idx].copyWith(
            deliveryStatus: MessageDeliveryStatus.failed,
          );
        });
        ChatRepository.setCachedMessages(partnerId, _messages);
      }
    }
  }

  Future<void> _retryFailedMessage(ChatMessage msg) async {
    if (msg.deliveryStatus != MessageDeliveryStatus.failed) return;
    final idx = _messages.indexWhere((m) => m.id == msg.id);
    if (idx == -1) return;
    setState(() {
      _messages[idx] = _messages[idx].copyWith(
        deliveryStatus: MessageDeliveryStatus.sending,
      );
    });
    await _deliverTextMessage(_messages[idx]);
  }

  Future<void> _sendText() async {
    final raw = _textController.text.trim();
    if (raw.isEmpty) return;
    _textController.clear();
    await _sendLiteralText(raw);
  }

  static String _extractBodyText(String raw) {
    if (!raw.startsWith('↩ "')) return raw;
    final newlineIdx = raw.indexOf('"\n');
    if (newlineIdx == -1) return raw;
    return raw.substring(newlineIdx + 2);
  }

  Future<void> _unsendSelected() async {
    final msg = _selectedMessage;
    if (msg == null) return;
    setState(() {
      _selectedMessage = null;
      _messages.removeWhere((m) => m.id == msg.id);
    });
    if (_isLive && widget.partnerId != null) {
      ChatRepository.setCachedMessages(widget.partnerId!, _messages);
    }
    if (_isLive && msg.isMe && msg.type != ChatMessageType.callEvent) {
      try {
        await _chatRepo.deleteMessage(msg.id);
      } catch (_) {}
    }
  }

  void _startRecordingTimers() {
    _recordTimer?.cancel();
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && !_isRecordingPaused) {
        setState(() => _recordSeconds++);
      }
    });
    _ampTimer?.cancel();
    _ampTimer = Timer.periodic(const Duration(milliseconds: 60), (_) async {
      if (!mounted || !_isRecording || _isRecordingPaused) return;
      double level = 0.08;
      if (_isLive) {
        try {
          final amp = await _audioRecorder.getAmplitude();
          if (amp.current.isFinite) {
            final norm = ((amp.current + 42) / 38).clamp(0.0, 1.0);
            level = math.pow(norm, 1.35).toDouble().clamp(0.08, 1.0);
          }
        } catch (_) {}
      } else {
        level = 0.2 + _rng.nextDouble() * 0.7;
      }
      if (!mounted) return;
      _recordedPeaks.add(level);
      setState(() {
        _liveAmplitudes = [..._liveAmplitudes.skip(1), level];
      });
    });
  }

  Future<void> _togglePauseRecording() async {
    final nextPaused = !_isRecordingPaused;
    if (_isLive) {
      try {
        if (nextPaused) {
          await _audioRecorder.pause();
        } else {
          await _audioRecorder.resume();
        }
      } catch (_) {}
    }
    if (mounted) {
      setState(() => _isRecordingPaused = nextPaused);
    }
  }

  Future<void> _cancelRecording() async {
    _recordTimer?.cancel();
    _ampTimer?.cancel();
    if (_isLive) {
      try {
        await _audioRecorder.cancel();
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _isRecording = false;
        _isRecordingPaused = false;
        _recordSeconds = 0;
        _liveAmplitudes = List<double>.filled(18, 0.25);
        _recordedPeaks.clear();
      });
    }
  }

  Future<void> _toggleRecording() async {
    if (!_isLive) {
      if (_isRecording) {
        _recordTimer?.cancel();
        _ampTimer?.cancel();
        final label = _formatSeconds(_recordSeconds);
        setState(() {
          _isRecording = false;
          _isRecordingPaused = false;
          _recordSeconds = 0;
          _liveAmplitudes = List<double>.filled(18, 0.25);
          _messages.add(
            ChatMessage(
              id: DateTime.now().microsecondsSinceEpoch.toString(),
              isMe: true,
              type: ChatMessageType.audio,
              durationLabel: label,
              timestamp: _nowLabel(),
              createdAt: DateTime.now(),
            ),
          );
        });
        _scrollToBottom();
      } else {
        setState(() {
          _isRecording = true;
          _isRecordingPaused = false;
          _recordSeconds = 0;
          _liveAmplitudes = List<double>.filled(18, 0.25);
        });
        _startRecordingTimers();
      }
      return;
    }

    if (_isRecording) {
      _recordTimer?.cancel();
      _ampTimer?.cancel();
      final durationLabel = _formatSeconds(_recordSeconds);
      final encodedMeta = VoiceNoteMeta.encode(
        durationLabel,
        _recordedPeaks.isEmpty ? [0.25, 0.5, 0.35, 0.6] : _recordedPeaks,
      );
      final path = await _audioRecorder.stop();
      setState(() {
        _isRecording = false;
        _isRecordingPaused = false;
        _recordSeconds = 0;
        _liveAmplitudes = List<double>.filled(18, 0.25);
        _recordedPeaks.clear();
      });
      if (path == null) return;

      setState(() => _isUploadingMedia = true);
      try {
        final bytes = await XFile(path).readAsBytes();
        final useWebm = kIsWeb && !_webRecordingUsedAac;
        await _chatRepo.sendMediaMessage(
          partnerId: widget.partnerId!,
          bytes: bytes,
          mediaType: 'audio',
          extension: useWebm ? 'webm' : 'm4a',
          contentType: useWebm ? 'audio/webm' : 'audio/mp4',
          content: encodedMeta,
        );
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to send voice note: $e')),
          );
        }
      } finally {
        if (mounted) setState(() => _isUploadingMedia = false);
      }
    } else {
      try {
        final hasPermission = await _audioRecorder.hasPermission();
        if (!hasPermission) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Microphone permission is required.')),
          );
          return;
        }
        if (kIsWeb) {
          // Safari/iOS WebKit may not support opus/webm; fall back to AAC/mp4.
          _webRecordingUsedAac = false;
          try {
            await _audioRecorder.start(
              const RecordConfig(encoder: AudioEncoder.opus),
              path: '',
            );
          } catch (_) {
            _webRecordingUsedAac = true;
            await _audioRecorder.start(
              const RecordConfig(encoder: AudioEncoder.aacLc),
              path: '',
            );
          }
        } else {
          final dir = await getTemporaryDirectory();
          final outPath =
              '${dir.path}/talku_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
          await _audioRecorder.start(
            const RecordConfig(encoder: AudioEncoder.aacLc),
            path: outPath,
          );
        }
        if (mounted) {
          setState(() {
            _isRecording = true;
            _isRecordingPaused = false;
            _recordSeconds = 0;
            _liveAmplitudes = List<double>.filled(18, 0.25);
            _recordedPeaks.clear();
          });
          _startRecordingTimers();
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not start voice recording: $e')),
          );
        }
      }
    }
  }

  Future<void> _pickAndSendPhoto() async {
    if (!_isLive) {
      setState(() {
        _messages.add(
          ChatMessage(
            id: DateTime.now().microsecondsSinceEpoch.toString(),
            isMe: true,
            type: ChatMessageType.image,
            text: 'Photo shared',
            timestamp: _nowLabel(),
            createdAt: DateTime.now(),
          ),
        );
      });
      _scrollToBottom();
      return;
    }

    final picked = await _imagePicker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 78,
      maxWidth: 1440,
    );
    if (picked == null) return;

    setState(() => _isUploadingMedia = true);
    try {
      final bytes = await picked.readAsBytes();
      final ext = picked.name.contains('.')
          ? picked.name.split('.').last.toLowerCase()
          : 'jpg';
      final contentType = ext == 'png' ? 'image/png' : 'image/jpeg';
      await _chatRepo.sendMediaMessage(
        partnerId: widget.partnerId!,
        bytes: bytes,
        mediaType: 'image',
        extension: ext,
        contentType: contentType,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send photo: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploadingMedia = false);
    }
  }

  Future<void> _toggleAudioPlayback(ChatMessage msg) async {
    if (_playingAudioId == msg.id) {
      await _audioPlayer.stop();
      setState(() {
        _playingAudioId = null;
        _audioPosition = Duration.zero;
      });
      return;
    }

    setState(() {
      _playingAudioId = msg.id;
      _audioPosition = Duration.zero;
      _audioDuration = Duration.zero;
    });
    if (msg.signedMediaUrl != null && msg.signedMediaUrl!.isNotEmpty) {
      try {
        await _audioPlayer.stop();
        await _audioPlayer.setUrl(msg.signedMediaUrl!);
        await _audioPlayer.play();
      } catch (e) {
        if (mounted) {
          setState(() => _playingAudioId = null);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not play voice note: $e')),
          );
        }
      }
    }
  }

  Future<void> _seekAudio(ChatMessage msg, double fraction) async {
    if (_playingAudioId != msg.id || _audioDuration.inMilliseconds == 0) return;
    final target = Duration(
      milliseconds: (_audioDuration.inMilliseconds * fraction).round(),
    );
    await _audioPlayer.seek(target);
  }

  void _jumpToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.jumpTo(0.0);
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _startCall({required bool isVideo}) {
    ActiveCallController.instance.startCall(
      ActiveCallSession(
        partnerId: widget.partnerId,
        partnerName: _partnerDisplayName,
        isVideo: isVideo,
        isCaller: true,
        onEnded: (duration) {
          if (!mounted) return;
          if (_isLive) {
            unawaited(_refreshCallHistory());
            return;
          }
          final isMissed = duration == 'Missed';
          final typeWord = isVideo ? 'video' : 'audio';
          setState(() {
            _messages.add(
              ChatMessage(
                id: DateTime.now().microsecondsSinceEpoch.toString(),
                isMe: true,
                type: ChatMessageType.callEvent,
                text: isMissed
                    ? 'Missed $typeWord call'
                    : 'Outgoing $typeWord call ended · ${_humanizeMmSs(duration)}',
                durationLabel: isMissed ? 'missed' : 'ended',
                timestamp: _nowLabel(),
                createdAt: DateTime.now(),
              ),
            );
          });
          _scrollToBottom();
        },
      ),
    );
  }

  bool get _isCupertino =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  void _openChatInfo() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatInfoScreen(
          partnerName: _partnerDisplayName,
          isPartnerOnline: widget.isPartnerOnline,
          messages: _messages,
          themeColor: _chatThemeColor,
          quickEmoji: _quickEmoji,
          isMuted: _isMuted,
          onThemeChanged: (c) {
            setState(() => _chatThemeColor = c);
            if (_isLive && widget.partnerId != null) {
              unawaited(
                _chatRepo.saveSharedSettings(
                  partnerId: widget.partnerId!,
                  themeColorValue: c.toARGB32(),
                  quickEmoji: _quickEmoji,
                ),
              );
            }
          },
          onEmojiChanged: (e) {
            setState(() => _quickEmoji = e);
            if (_isLive && widget.partnerId != null) {
              unawaited(
                _chatRepo.saveSharedSettings(
                  partnerId: widget.partnerId!,
                  themeColorValue: _chatThemeColor.toARGB32(),
                  quickEmoji: e,
                ),
              );
            }
          },
          onNicknameChanged: (n) {
            setState(() => _partnerDisplayName = n);
            if (_isLive && widget.partnerId != null) {
              unawaited(
                _chatRepo.savePersonalPrefs(
                  partnerId: widget.partnerId!,
                  nickname: n,
                  isMuted: _isMuted,
                ),
              );
            }
          },
          onMuteChanged: (m) {
            setState(() => _isMuted = m);
            if (_isLive && widget.partnerId != null) {
              unawaited(
                _chatRepo.savePersonalPrefs(
                  partnerId: widget.partnerId!,
                  nickname: _partnerDisplayName,
                  isMuted: m,
                ),
              );
            }
          },
          onStartCall: _startCall,
        ),
      ),
    );
  }

  bool _canCluster(ChatMessage? a, ChatMessage? b) {
    if (a == null || b == null) return false;
    if (a.type == ChatMessageType.callEvent ||
        b.type == ChatMessageType.callEvent) {
      return false;
    }
    if (a.isMe != b.isMe) return false;
    if (!_isSameCalendarDay(a.createdAt, b.createdAt)) return false;
    if (a.createdAt != null && b.createdAt != null) {
      if (b.createdAt!.difference(a.createdAt!).inMinutes.abs() > 5) {
        return false;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;
    final scheme = Theme.of(context).colorScheme;
    final isCustomTheme = _chatThemeColor != TalkuColors.deepEmerald;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 56,
        automaticallyImplyLeading: false,
        leadingWidth: widget.showBackButton ? 42 : 0,
        titleSpacing: widget.showBackButton ? 0 : 16,
        shape: Border(bottom: BorderSide(color: surface.border, width: 1)),
        leading: widget.showBackButton
            ? IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(CupertinoIcons.chevron_back, size: 21),
              )
            : null,
        title: InkWell(
          onTap: _openChatInfo,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Row(
              children: [
                TalkuAvatar(
                  name: _partnerDisplayName,
                  radius: 18,
                  isOnline: widget.isPartnerOnline,
                  showOnlineDot: true,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _partnerDisplayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                        ),
                      ),
                      Text(
                        _isPartnerTyping
                            ? 'typing...'
                            : (widget.isPartnerOnline
                                ? 'Active now'
                                : 'Offline'),
                        style: TextStyle(
                          fontSize: 12,
                          color: _isPartnerTyping
                              ? surface.accentText
                              : surface.mutedText,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Audio Call',
            onPressed: () => _startCall(isVideo: false),
            icon: Icon(
              _isCupertino ? CupertinoIcons.phone : Icons.phone_outlined,
              color: isCustomTheme ? _chatThemeColor : scheme.onSurface,
              size: 21,
            ),
          ),
          IconButton(
            tooltip: 'Video Call',
            onPressed: () => _startCall(isVideo: true),
            icon: Icon(
              _isCupertino ? CupertinoIcons.videocam : Icons.videocam_outlined,
              color: isCustomTheme ? _chatThemeColor : scheme.onSurface,
              size: 23,
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Column(
        children: [
          if (_isUploadingMedia)
            LinearProgressIndicator(
              minHeight: 2,
              color: _chatThemeColor,
            ),
          Expanded(
            child: _isLoading
                ? Center(
                    child: CircularProgressIndicator(
                      color: _chatThemeColor,
                    ),
                  )
                : _messages.isEmpty
                    ? Center(
                        child: _loadError != null
                            ? Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _loadError!,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      color: surface.mutedText,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  TextButton(
                                    onPressed: () => _syncHistory(),
                                    child: const Text('Retry'),
                                  ),
                                ],
                              )
                            : Text(
                                'No messages yet',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: surface.mutedText,
                                ),
                              ),
                      )
                    : GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: _selectedMessage != null
                            ? () => setState(() => _selectedMessage = null)
                            : null,
                        child: ListView.builder(
                          controller: _scrollController,
                          reverse: true,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: EdgeInsets.symmetric(
                            horizontal:
                                MediaQuery.sizeOf(context).width >= 900
                                    ? 24
                                    : 14,
                            vertical: 16,
                          ),
                          itemCount: _messages.length,
                          itemBuilder: (context, index) {
                            final msgIndex = _messages.length - 1 - index;
                            final msg = _messages[msgIndex];
                            final prev =
                                msgIndex > 0 ? _messages[msgIndex - 1] : null;
                            final next = msgIndex < _messages.length - 1
                                ? _messages[msgIndex + 1]
                                : null;
                            final showDateHeader = prev == null ||
                                !_isSameCalendarDay(
                                  prev.createdAt,
                                  msg.createdAt,
                                ) ||
                                _hasLongTimeGap(prev.createdAt, msg.createdAt);
                            final hasSamePrev =
                                !showDateHeader && _canCluster(prev, msg);
                            final nextStartsNewDate = next != null &&
                                (!_isSameCalendarDay(
                                      msg.createdAt,
                                      next.createdAt,
                                    ) ||
                                    _hasLongTimeGap(
                                      msg.createdAt,
                                      next.createdAt,
                                    ));
                            final hasSameNext =
                                !nextStartsNewDate && _canCluster(msg, next);
                            final isPlayingThis = _playingAudioId == msg.id;
                            final progress = (isPlayingThis &&
                                    _audioDuration.inMilliseconds > 0)
                                ? (_audioPosition.inMilliseconds /
                                        _audioDuration.inMilliseconds)
                                    .clamp(0.0, 1.0)
                                : 0.0;

                            final tile = GestureDetector(
                              onLongPress: msg.type == ChatMessageType.callEvent
                                  ? null
                                  : () {
                                      HapticFeedback.mediumImpact();
                                      setState(() {
                                        _selectedMessage =
                                            _selectedMessage?.id == msg.id
                                                ? null
                                                : msg;
                                      });
                                    },
                              child: Column(
                                crossAxisAlignment: msg.isMe
                                    ? CrossAxisAlignment.end
                                    : CrossAxisAlignment.start,
                                children: [
                                  if (_selectedMessage?.id == msg.id)
                                    Container(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.surface,
                                        borderRadius: BorderRadius.circular(26),
                                        border: Border.all(
                                          color: surface.border,
                                          width: 0.75,
                                        ),
                                        boxShadow: surface.cardShadow,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          for (final emoji in _reactionEmojis)
                                            InkWell(
                                              onTap: () =>
                                                  _toggleReaction(msg, emoji),
                                              borderRadius:
                                                  BorderRadius.circular(18),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                child: Text(
                                                  emoji,
                                                  style: const TextStyle(
                                                    fontSize: 22,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  _MessageTile(
                                    message: msg,
                                    themeColor: _chatThemeColor,
                                    hasSamePrev: hasSamePrev,
                                    hasSameNext: hasSameNext,
                                    isPlaying: isPlayingThis,
                                    audioProgress: progress,
                                    reactionEmoji: _reactions[msg.id],
                                    onRetry:
                                        msg.deliveryStatus ==
                                                MessageDeliveryStatus.failed
                                            ? () => _retryFailedMessage(msg)
                                            : null,
                                    onToggleAudio: () =>
                                        _toggleAudioPlayback(msg),
                                    onSeekAudio: (f) => _seekAudio(msg, f),
                                    onOpenImage: () {
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => MediaViewerScreen(
                                            caption: msg.text,
                                            imageUrl: msg.signedMediaUrl,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            );
                            if (!showDateHeader) return tile;
                            return Column(
                              children: [
                                Padding(
                                  padding: EdgeInsets.only(
                                    top: msgIndex == 0 ? 2 : 14,
                                    bottom: 14,
                                  ),
                                  child: Center(
                                    child: Text(
                                      _dateSeparatorLabel(msg),
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: surface.mutedText,
                                      ),
                                    ),
                                  ),
                                ),
                                tile,
                              ],
                            );
                          },
                        ),
                      ),
          ),
          _buildComposer(context, surface),
          if (_showEmojiPicker && !_isRecording && _selectedMessage == null)
            EmojiPickerPanel(
              accentColor: _chatThemeColor,
              onEmojiSelected: _insertEmoji,
            ),
        ],
      ),
    );
  }

  Widget _buildComposer(BuildContext context, TalkuSurfaceTheme surface) {
    final scheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final actionFg = _chatThemeColor.computeLuminance() > 0.36
        ? TalkuColors.darkCanvas
        : Colors.white;

    return Container(
      padding: EdgeInsets.fromLTRB(
        8,
        8,
        10,
        8 + (bottomInset > 0 ? bottomInset : 4),
      ),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: surface.border, width: 1)),
      ),
      child: _selectedMessage != null
          ? Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _BottomActionItem(
                  icon: Icons.reply_rounded,
                  label: 'Reply',
                  onTap: () {
                    setState(() {
                      _replyingTo = _selectedMessage;
                      _selectedMessage = null;
                    });
                  },
                ),
                if (_selectedMessage!.type == ChatMessageType.text)
                  _BottomActionItem(
                    icon: Icons.copy_rounded,
                    label: 'Copy',
                    onTap: () {
                      Clipboard.setData(
                        ClipboardData(
                          text: _extractBodyText(_selectedMessage!.text),
                        ),
                      );
                      setState(() => _selectedMessage = null);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Message copied')),
                      );
                    },
                  ),
                if (_selectedMessage!.isMe)
                  _BottomActionItem(
                    icon: Icons.delete_outline_rounded,
                    label: 'Unsend',
                    color: TalkuColors.coralRed,
                    onTap: _unsendSelected,
                  ),
                _BottomActionItem(
                  icon: Icons.close_rounded,
                  label: 'Cancel',
                  onTap: () => setState(() => _selectedMessage = null),
                ),
              ],
            )
          : _isRecording
              ? MessengerRecordingBar(
                  elapsedLabel: _formatSeconds(_recordSeconds),
                  isPaused: _isRecordingPaused,
                  amplitudes: _liveAmplitudes,
                  accentColor: _chatThemeColor,
                  onCancel: _cancelRecording,
                  onTogglePause: _togglePauseRecording,
                  onSend: _toggleRecording,
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_replyingTo != null)
                      Container(
                        margin: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: surface.subtleSurface,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.reply_rounded,
                              size: 16,
                              color: _chatThemeColor,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _replyingTo!.text.isEmpty
                                    ? 'Replying to media'
                                    : 'Replying to "${_extractBodyText(_replyingTo!.text)}"',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: () => setState(() => _replyingTo = null),
                              borderRadius: BorderRadius.circular(12),
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 16,
                                  color: surface.mutedText,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    Row(
                      children: [
                        SizedBox(
                          width: 38,
                          height: 38,
                          child: IconButton(
                            tooltip: 'Attach Photo',
                            padding: EdgeInsets.zero,
                            onPressed:
                                _isUploadingMedia ? null : _pickAndSendPhoto,
                            icon: SvgPicture.string(
                              '''<svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M21.44 11.05l-9.19 9.19a6 6 0 0 1-8.49-8.49l9.19-9.19a4 4 0 0 1 5.66 5.66l-9.2 9.19a2 2 0 0 1-2.83-2.83l8.49-8.48"/></svg>''',
                              width: 21,
                              height: 21,
                              colorFilter: ColorFilter.mode(
                                surface.mutedText,
                                BlendMode.srcIn,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 38,
                          height: 38,
                          child: IconButton(
                            tooltip: 'Record Voice Note',
                            padding: EdgeInsets.zero,
                            onPressed: _isUploadingMedia
                                ? null
                                : () {
                                    if (_showEmojiPicker) {
                                      setState(() => _showEmojiPicker = false);
                                    }
                                    _toggleRecording();
                                  },
                            icon: Icon(
                              Icons.mic_none_rounded,
                              size: 22,
                              color: surface.mutedText,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 36,
                          height: 38,
                          child: IconButton(
                            tooltip: 'Emoji',
                            padding: EdgeInsets.zero,
                            onPressed: () {
                              setState(
                                () => _showEmojiPicker = !_showEmojiPicker,
                              );
                            },
                            icon: Icon(
                              _showEmojiPicker
                                  ? Icons.keyboard_alt_outlined
                                  : Icons.sentiment_satisfied_alt_rounded,
                              size: 21,
                              color: _showEmojiPicker
                                  ? _chatThemeColor
                                  : surface.mutedText,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: TextField(
                            controller: _textController,
                            focusNode: _composerFocusNode,
                            keyboardType: TextInputType.multiline,
                            minLines: 1,
                            maxLines: 5,
                            textInputAction: kIsWeb
                                ? TextInputAction.newline
                                : TextInputAction.send,
                            onSubmitted: (_) => _sendText(),
                            onTap: () {
                              if (_showEmojiPicker) {
                                setState(() => _showEmojiPicker = false);
                              }
                            },
                            style: const TextStyle(fontSize: 14.5),
                            onChanged: (val) {
                              if (val.length > _lastDraftLength) {
                                unawaited(_soundService.playTyping());
                              }
                              _lastDraftLength = val.length;
                              setState(() {});
                              if (_isLive) {
                                _presenceService.sendTyping(
                                  val.trim().isNotEmpty,
                                );
                              }
                            },
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: 'Message',
                              hintStyle: TextStyle(
                                fontSize: 14.5,
                                color: surface.mutedText,
                              ),
                              fillColor: surface.subtleSurface,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(22),
                                borderSide: BorderSide.none,
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(22),
                                borderSide: BorderSide.none,
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(22),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (_textController.text.trim().isNotEmpty)
                          SizedBox(
                            width: 38,
                            height: 38,
                            child: FilledButton(
                              onPressed: _sendText,
                              style: FilledButton.styleFrom(
                                backgroundColor: _chatThemeColor,
                                foregroundColor: actionFg,
                                padding: EdgeInsets.zero,
                                shape: const CircleBorder(),
                              ),
                              child: const Icon(Icons.send_rounded, size: 18),
                            ),
                          )
                        else
                          SizedBox(
                            width: 38,
                            height: 38,
                            child: IconButton(
                              tooltip: 'Send $_quickEmoji',
                              padding: EdgeInsets.zero,
                              onPressed: () => _sendLiteralText(_quickEmoji),
                              icon: Text(
                                _quickEmoji,
                                style: const TextStyle(fontSize: 21),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
    );
  }
}

class _BottomActionItem extends StatelessWidget {
  const _BottomActionItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final effectiveColor = color ?? Theme.of(context).colorScheme.onSurface;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: effectiveColor),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: effectiveColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageTile extends StatelessWidget {
  const _MessageTile({
    required this.message,
    required this.themeColor,
    required this.hasSamePrev,
    required this.hasSameNext,
    required this.isPlaying,
    required this.audioProgress,
    required this.onToggleAudio,
    required this.onSeekAudio,
    required this.onOpenImage,
    this.onRetry,
    this.reactionEmoji,
  });

  final ChatMessage message;
  final Color themeColor;
  final bool hasSamePrev;
  final bool hasSameNext;
  final bool isPlaying;
  final double audioProgress;
  final VoidCallback onToggleAudio;
  final void Function(double fraction) onSeekAudio;
  final VoidCallback onOpenImage;
  final VoidCallback? onRetry;
  final String? reactionEmoji;

  (String?, String) _splitReply(String raw) {
    if (!raw.startsWith('↩ "')) return (null, raw);
    final idx = raw.indexOf('"\n');
    if (idx == -1) return (null, raw);
    return (raw.substring(3, idx), raw.substring(idx + 2));
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (message.type == ChatMessageType.callEvent) {
      final isMissedOrDeclined = message.durationLabel == 'missed' ||
          message.durationLabel == 'declined';
      final isVideo = message.text.toLowerCase().contains('video');
      final color =
          isMissedOrDeclined ? TalkuColors.coralRed : surface.mutedText;
      final icon = isMissedOrDeclined
          ? Icons.phone_missed_outlined
          : (isVideo ? Icons.videocam_outlined : Icons.phone_outlined);

      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  message.text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w400,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final isMe = message.isMe;
    final isCustomTheme = themeColor != TalkuColors.deepEmerald;

    final Color bubbleBg;
    final Color bubbleText;
    if (!isMe) {
      bubbleBg = surface.incomingBubble;
      bubbleText = surface.incomingText;
    } else if (!isCustomTheme) {
      bubbleBg = surface.outgoingBubble;
      bubbleText = surface.outgoingText;
    } else {
      bubbleBg = themeColor;
      bubbleText = themeColor.computeLuminance() > 0.42
          ? TalkuColors.pineCharcoal
          : Colors.white;
    }

    final audioDuration = message.durationLabel.isNotEmpty
        ? message.durationLabel
        : (message.text.isNotEmpty ? message.text : '0:00');

    // Messenger / iMessage adaptive cluster corner radii
    const full = Radius.circular(20);
    const tight = Radius.circular(5);
    final radius = isMe
        ? BorderRadius.only(
            topLeft: full,
            bottomLeft: full,
            topRight: hasSamePrev ? tight : full,
            bottomRight: hasSameNext ? tight : full,
          )
        : BorderRadius.only(
            topRight: full,
            bottomRight: full,
            topLeft: hasSamePrev ? tight : full,
            bottomLeft: hasSameNext ? tight : full,
          );

    final (quotedText, bodyText) = _splitReply(message.text);
    final showFooter = !hasSameNext;

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: math.min(MediaQuery.sizeOf(context).width * 0.76, 520.0),
        ),
        child: Container(
          margin: EdgeInsets.only(bottom: hasSameNext ? 3 : 12),
          child: Column(
            crossAxisAlignment:
                isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    clipBehavior: message.type == ChatMessageType.image
                        ? Clip.antiAlias
                        : Clip.none,
                    padding: message.type == ChatMessageType.image
                        ? EdgeInsets.zero
                        : const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                    decoration: BoxDecoration(
                      color: message.type == ChatMessageType.image &&
                              message.text.isEmpty
                          ? Colors.transparent
                          : bubbleBg,
                      borderRadius: radius,
                    ),
                    child: switch (message.type) {
                      ChatMessageType.text => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (quotedText != null)
                              Container(
                                margin: const EdgeInsets.only(bottom: 6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: (isDark ? Colors.black : Colors.white)
                                      .withValues(alpha: isDark ? 0.22 : 0.55),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.reply_rounded,
                                      size: 13,
                                      color: bubbleText.withValues(alpha: 0.7),
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        quotedText,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: bubbleText.withValues(
                                            alpha: 0.78,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            kIsWeb
                                ? SelectableText(
                                    bodyText,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      height: 1.38,
                                      color: bubbleText,
                                    ),
                                  )
                                : Text(
                                    bodyText,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      height: 1.38,
                                      color: bubbleText,
                                    ),
                                  ),
                          ],
                        ),
                      ChatMessageType.audio => MessengerVoiceBubble(
                          messageId: message.id,
                          isMe: isMe,
                          isPlaying: isPlaying,
                          progress: audioProgress,
                          rawMeta: audioDuration,
                          accentColor: themeColor,
                          foregroundColor: bubbleText,
                          onTogglePlay: onToggleAudio,
                          onSeek: onSeekAudio,
                        ),
                      ChatMessageType.image => GestureDetector(
                          onTap: onOpenImage,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              message.signedMediaUrl != null &&
                                      message.signedMediaUrl!.isNotEmpty
                                  ? ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 260,
                                        maxHeight: 280,
                                        minWidth: 160,
                                        minHeight: 120,
                                      ),
                                      child: CachedNetworkImage(
                                        imageUrl: message.signedMediaUrl!,
                                        fit: BoxFit.cover,
                                        placeholder: (_, _) => Container(
                                          width: 210,
                                          height: 160,
                                          color: surface.subtleSurface,
                                          child: Center(
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: themeColor,
                                            ),
                                          ),
                                        ),
                                        errorWidget: (_, _, _) => Container(
                                          width: 210,
                                          height: 160,
                                          color: surface.subtleSurface,
                                          child: const Icon(
                                            Icons.broken_image_outlined,
                                          ),
                                        ),
                                      ),
                                    )
                                  : Container(
                                      width: 210,
                                      height: 140,
                                      decoration: const BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: [
                                            Color(0xFF0E4D37),
                                            Color(0xFF00C46A),
                                          ],
                                        ),
                                      ),
                                      child: const Center(
                                        child: Icon(
                                          Icons.photo_outlined,
                                          color: Colors.white,
                                          size: 40,
                                        ),
                                      ),
                                    ),
                              if (message.text.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    8,
                                    12,
                                    8,
                                  ),
                                  child: Text(
                                    message.text,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      color: bubbleText,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ChatMessageType.callEvent => const SizedBox.shrink(),
                    },
                  ),
                  if (reactionEmoji != null)
                    Positioned(
                      bottom: -11,
                      right: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: surface.border,
                            width: 1,
                          ),
                        ),
                        child: Text(
                          reactionEmoji!,
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ),
                ],
              ),
              if (reactionEmoji != null) const SizedBox(height: 11),
              if (message.deliveryStatus == MessageDeliveryStatus.failed)
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
                  child: GestureDetector(
                    onTap: onRetry,
                    child: const Text(
                      "Couldn't send · Tap to retry",
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: TalkuColors.coralRed,
                      ),
                    ),
                  ),
                )
              else if (message.deliveryStatus == MessageDeliveryStatus.sending)
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
                  child: Text(
                    'Sending...',
                    style: TextStyle(
                      fontSize: 11,
                      color: surface.mutedText,
                    ),
                  ),
                )
              else if (showFooter && message.timestamp.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
                  child: Text(
                    isMe
                        ? '${message.timestamp} · ${message.isRead ? 'Read' : 'Sent'}'
                        : message.timestamp,
                    style: TextStyle(
                      fontSize: 11,
                      color: surface.mutedText,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
