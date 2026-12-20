import 'dart:async';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/features/calls/data/call_repository.dart';
import 'package:talku/features/calls/presentation/call_screen.dart';
import 'package:talku/features/chat/data/chat_repository.dart';
import 'package:talku/features/chat/data/presence_service.dart';
import 'package:talku/features/chat/domain/chat_message.dart';
import 'package:talku/features/chat/presentation/media_viewer_screen.dart';
import 'package:talku/features/chat/presentation/voice_note_widgets.dart';
import 'package:talku/services/supabase_service.dart';

/// 1-on-1 chat screen with Supabase Realtime messages, merged call history,
/// Presence typing indicators, cross-platform photo & voice-note uploads.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    this.partnerId,
    this.partnerName = 'Alex',
    this.isPartnerOnline = true,
  });

  final String? partnerId;
  final String partnerName;
  final bool isPartnerOnline;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _textController = TextEditingController();
  final _scrollController = ScrollController();
  final _chatRepo = ChatRepository();
  final _callRepo = CallRepository();
  final _presenceService = PresenceService();
  final _imagePicker = ImagePicker();
  final _audioRecorder = AudioRecorder();
  final _audioPlayer = AudioPlayer();

  RealtimeChannel? _messagesChannel;
  StreamSubscription<PlayerState>? _playerSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  String? _playingAudioId;
  Duration _audioPosition = Duration.zero;
  Duration _audioDuration = Duration.zero;
  bool _isRecording = false;
  bool _isRecordingPaused = false;
  int _recordSeconds = 0;
  Timer? _recordTimer;
  Timer? _ampTimer;
  final math.Random _rng = math.Random();
  List<double> _liveAmplitudes = List<double>.filled(18, 0.25);
  final List<double> _recordedPeaks = [];
  bool _isPartnerTyping = false;
  bool _isLoading = false;
  bool _isUploadingMedia = false;

  late List<ChatMessage> _messages;

  bool get _isLive => SupabaseService.isReady && widget.partnerId != null;

  @override
  void initState() {
    super.initState();
    _messages = _isLive ? [] : List<ChatMessage>.from(_demoMessages);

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
    }
  }

  Future<void> _initRealtimeChat() async {
    final partnerId = widget.partnerId!;
    final myId = SupabaseService.client.auth.currentUser?.id;
    setState(() => _isLoading = true);
    try {
      final history = await _chatRepo.fetchMessages(partnerId: partnerId);
      final calls = await _callRepo.fetchCallHistory(partnerId: partnerId);
      final callEvents = calls.map((row) {
        final startedRaw = row['started_at'] as String?;
        final endedRaw = row['ended_at'] as String?;
        final started =
            startedRaw != null ? DateTime.tryParse(startedRaw)?.toLocal() : null;
        final ended =
            endedRaw != null ? DateTime.tryParse(endedRaw)?.toLocal() : null;
        final isVideo = row['call_type'] == 'video';
        final status = (row['status'] as String?) ?? 'ended';
        final isMe = row['caller_id'] == myId;
        final timeStr = started != null ? DateFormat.Hm().format(started) : '';
        final typeLabel = isVideo ? 'Video Call' : 'Audio Call';

        String label;
        if (status == 'missed') {
          label = 'Missed $typeLabel';
        } else if (status == 'declined') {
          label = 'Declined $typeLabel';
        } else if (started != null && ended != null) {
          final diff = ended.difference(started);
          final mins = diff.inMinutes.toString().padLeft(2, '0');
          final secs = (diff.inSeconds % 60).toString().padLeft(2, '0');
          label = '$typeLabel · $mins:$secs';
        } else {
          label = typeLabel;
        }

        return ChatMessage(
          id: 'call_${row['id']}',
          isMe: isMe,
          type: ChatMessageType.callEvent,
          text: label,
          durationLabel: status,
          timestamp: timeStr,
          createdAt: started,
        );
      }).toList();

      final combined = [...history, ...callEvents]
        ..sort((a, b) {
          final at = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final bt = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return at.compareTo(bt);
        });

      if (mounted) {
        setState(() => _messages = combined);
        _scrollToBottom();
      }
      await _chatRepo.markConversationRead(partnerId);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }

    _messagesChannel = _chatRepo.subscribeToConversation(
      partnerId: partnerId,
      onInsert: (msg) {
        if (!mounted) return;
        if (_messages.any((m) => m.id == msg.id)) return;
        setState(() => _messages.add(msg));
        _scrollToBottom();
        if (!msg.isMe) {
          _chatRepo.markConversationRead(partnerId);
        }
      },
      onRead: (messageId) {
        if (!mounted) return;
        final idx = _messages.indexWhere((m) => m.id == messageId);
        if (idx == -1) return;
        setState(() {
          _messages[idx] = _messages[idx].copyWith(isRead: true);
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
      text: 'Hey! Free for a quick call in 5?',
      timestamp: '23:41',
    ),
    ChatMessage(
      id: '2',
      isMe: true,
      type: ChatMessageType.text,
      text: 'Yep, just wrapping up! Send me a ring whenever ready.',
      timestamp: '23:42',
    ),
    ChatMessage(
      id: '3',
      isMe: false,
      type: ChatMessageType.audio,
      durationLabel: '0:12',
      timestamp: '23:43',
    ),
    ChatMessage(
      id: '4',
      isMe: false,
      type: ChatMessageType.image,
      text: 'Sunset from the walk earlier',
      timestamp: '23:44',
    ),
    ChatMessage(
      id: '5',
      isMe: true,
      type: ChatMessageType.callEvent,
      text: 'Video Call · 04:18',
      durationLabel: 'ended',
      timestamp: '23:50',
    ),
  ];

  @override
  void dispose() {
    _recordTimer?.cancel();
    _ampTimer?.cancel();
    _messagesChannel?.unsubscribe();
    _presenceService.leaveTyping();
    _playerSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _audioPlayer.dispose();
    _audioRecorder.dispose();
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  String _nowLabel() {
    final now = TimeOfDay.now();
    final h = now.hour.toString().padLeft(2, '0');
    final m = now.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  String _formatSeconds(int total) {
    final m = total ~/ 60;
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _sendText() async {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    _textController.clear();

    if (_isLive) {
      _presenceService.sendTyping(false);
      await _chatRepo.sendTextMessage(
        partnerId: widget.partnerId!,
        content: text,
      );
      if (mounted) setState(() {});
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
        ),
      );
    });
    _scrollToBottom();
  }

  void _startRecordingTimers() {
    _recordTimer?.cancel();
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && !_isRecordingPaused) {
        setState(() => _recordSeconds++);
      }
    });
    _ampTimer?.cancel();
    _ampTimer = Timer.periodic(const Duration(milliseconds: 120), (_) async {
      if (!mounted || !_isRecording || _isRecordingPaused) return;
      double level = 0.25 + _rng.nextDouble() * 0.65;
      if (_isLive) {
        try {
          final amp = await _audioRecorder.getAmplitude();
          if (amp.current.isFinite) {
            level = ((amp.current + 50) / 50).clamp(0.15, 1.0);
          }
        } catch (_) {}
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
        await _chatRepo.sendMediaMessage(
          partnerId: widget.partnerId!,
          bytes: bytes,
          mediaType: 'audio',
          extension: kIsWeb ? 'webm' : 'm4a',
          contentType: kIsWeb ? 'audio/webm' : 'audio/mp4',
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
      final hasPermission = await _audioRecorder.hasPermission();
      if (!hasPermission) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Microphone permission is required.')),
        );
        return;
      }
      if (kIsWeb) {
        await _audioRecorder.start(
          const RecordConfig(encoder: AudioEncoder.opus),
          path: '',
        );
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

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _startCall({required bool isVideo}) async {
    final duration = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => CallScreen(
          partnerId: widget.partnerId,
          partnerName: widget.partnerName,
          isVideo: isVideo,
          isCaller: true,
        ),
      ),
    );
    if (!mounted || duration == null) return;
    final isMissed = duration == 'Missed';
    setState(() {
      _messages.add(
        ChatMessage(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          isMe: true,
          type: ChatMessageType.callEvent,
          text: isMissed
              ? 'Missed ${isVideo ? 'Video' : 'Audio'} Call'
              : '${isVideo ? 'Video' : 'Audio'} Call · $duration',
          durationLabel: isMissed ? 'missed' : 'ended',
          timestamp: _nowLabel(),
          createdAt: DateTime.now(),
        ),
      );
    });
    _scrollToBottom();
  }

  bool get _isCupertino =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        leading: _isCupertino
            ? IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(CupertinoIcons.chevron_back, size: 22),
              )
            : null,
        title: Row(
          children: [
            Stack(
              children: [
                CircleAvatar(
                  radius: 19,
                  backgroundColor: TalkuColors.signalMint,
                  child: Text(
                    widget.partnerName[0].toUpperCase(),
                    style: const TextStyle(
                      color: TalkuColors.darkCanvas,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (widget.isPartnerOnline)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: 11,
                      height: 11,
                      decoration: BoxDecoration(
                        color: TalkuColors.signalMint,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Theme.of(context).colorScheme.surface,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.partnerName,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  _isPartnerTyping
                      ? 'typing...'
                      : (widget.isPartnerOnline ? 'Active now' : 'Offline'),
                  style: TextStyle(
                    fontSize: 12,
                    color: (_isPartnerTyping || widget.isPartnerOnline)
                        ? surface.accentText
                        : surface.mutedText,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Audio Call',
            onPressed: () => _startCall(isVideo: false),
            icon: Icon(
              _isCupertino ? CupertinoIcons.phone : Icons.call_outlined,
              color: surface.accentText,
            ),
          ),
          IconButton(
            tooltip: 'Video Call',
            onPressed: () => _startCall(isVideo: true),
            icon: Icon(
              _isCupertino ? CupertinoIcons.videocam : Icons.videocam_outlined,
              color: surface.accentText,
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          if (_isUploadingMedia)
            const LinearProgressIndicator(
              minHeight: 2,
              color: TalkuColors.signalMint,
            ),
          Expanded(
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(
                      color: TalkuColors.signalMint,
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 16,
                    ),
                    itemCount: _messages.length + 1,
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return Center(
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 14),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: surface.border.withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              _messages.isEmpty ? 'Say hello!' : 'Today',
                              style: TextStyle(
                                fontSize: 12,
                                color: surface.mutedText,
                              ),
                            ),
                          ),
                        );
                      }
                      final msg = _messages[index - 1];
                      final isPlayingThis = _playingAudioId == msg.id;
                      final progress = (isPlayingThis &&
                              _audioDuration.inMilliseconds > 0)
                          ? (_audioPosition.inMilliseconds /
                                  _audioDuration.inMilliseconds)
                              .clamp(0.0, 1.0)
                          : 0.0;
                      return _MessageTile(
                        message: msg,
                        isPlaying: isPlayingThis,
                        audioProgress: progress,
                        onToggleAudio: () => _toggleAudioPlayback(msg),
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
                      );
                    },
                  ),
          ),
          _buildComposer(context, surface),
        ],
      ),
    );
  }

  Widget _buildComposer(BuildContext context, TalkuSurfaceTheme surface) {
    final scheme = Theme.of(context).colorScheme;

    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(
        10,
        8,
        10,
        8 + (bottomInset > 0 ? bottomInset : 4),
      ),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: surface.border, width: 0.5)),
      ),
      child: _isRecording
          ? MessengerRecordingBar(
              elapsedLabel: _formatSeconds(_recordSeconds),
              isPaused: _isRecordingPaused,
              amplitudes: _liveAmplitudes,
              onCancel: _cancelRecording,
              onTogglePause: _togglePauseRecording,
              onSend: _toggleRecording,
            )
          : Row(
              children: [
                IconButton(
                  tooltip: 'Share Photo',
                  onPressed: _isUploadingMedia ? null : _pickAndSendPhoto,
                  icon: Icon(Icons.image_outlined, color: surface.mutedText),
                ),
                Expanded(
                  child: TextField(
                    controller: _textController,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _sendText(),
                    onChanged: (val) {
                      setState(() {});
                      if (_isLive) {
                        _presenceService.sendTyping(val.trim().isNotEmpty);
                      }
                    },
                    decoration: InputDecoration(
                      hintText: 'Message ${widget.partnerName}...',
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide(color: surface.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide(color: surface.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: const BorderSide(
                          color: TalkuColors.signalMint,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (_textController.text.trim().isNotEmpty)
                  SizedBox(
                    width: 44,
                    height: 44,
                    child: FilledButton(
                      onPressed: _sendText,
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        shape: const CircleBorder(),
                      ),
                      child: const Icon(Icons.send_rounded, size: 20),
                    ),
                  )
                else
                  SizedBox(
                    width: 44,
                    height: 44,
                    child: IconButton.filled(
                      tooltip: 'Record Voice Note',
                      onPressed: _isUploadingMedia ? null : _toggleRecording,
                      style: IconButton.styleFrom(
                        backgroundColor: TalkuColors.signalMint,
                        foregroundColor: TalkuColors.darkCanvas,
                      ),
                      icon: const Icon(Icons.mic_none_rounded, size: 20),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _MessageTile extends StatelessWidget {
  const _MessageTile({
    required this.message,
    required this.isPlaying,
    required this.audioProgress,
    required this.onToggleAudio,
    required this.onSeekAudio,
    required this.onOpenImage,
  });

  final ChatMessage message;
  final bool isPlaying;
  final double audioProgress;
  final VoidCallback onToggleAudio;
  final void Function(double fraction) onSeekAudio;
  final VoidCallback onOpenImage;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;

    if (message.type == ChatMessageType.callEvent) {
      final isMissedOrDeclined = message.durationLabel == 'missed' ||
          message.durationLabel == 'declined';
      final isVideo = message.text.toLowerCase().contains('video');
      final color =
          isMissedOrDeclined ? TalkuColors.coralRed : surface.accentText;
      final icon = isMissedOrDeclined
          ? Icons.call_missed_rounded
          : (isVideo
              ? Icons.videocam_outlined
              : (message.isMe
                  ? Icons.call_made_rounded
                  : Icons.call_received_rounded));

      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border.all(
              color: isMissedOrDeclined
                  ? TalkuColors.coralRed.withValues(alpha: 0.4)
                  : surface.border,
            ),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 8),
              Text(
                message.text,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isMissedOrDeclined ? TalkuColors.coralRed : null,
                ),
              ),
              if (message.timestamp.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  '· ${message.timestamp}',
                  style: TextStyle(fontSize: 11, color: surface.mutedText),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final isMe = message.isMe;
    final bubbleBg = isMe ? surface.outgoingBubble : surface.incomingBubble;
    final bubbleText = isMe ? surface.outgoingText : surface.incomingText;
    final audioDuration = message.durationLabel.isNotEmpty
        ? message.durationLabel
        : (message.text.isNotEmpty ? message.text : '0:00');

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment:
                isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Container(
                padding: message.type == ChatMessageType.image
                    ? const EdgeInsets.all(4)
                    : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: bubbleBg,
                  border: isMe ? null : Border.all(color: surface.border),
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(18),
                    topRight: const Radius.circular(18),
                    bottomLeft: Radius.circular(isMe ? 18 : 4),
                    bottomRight: Radius.circular(isMe ? 4 : 18),
                  ),
                ),
                child: switch (message.type) {
                  ChatMessageType.text => Text(
                      message.text,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.35,
                        color: bubbleText,
                      ),
                    ),
                  ChatMessageType.audio => MessengerVoiceBubble(
                      messageId: message.id,
                      isMe: isMe,
                      isPlaying: isPlaying,
                      progress: audioProgress,
                      rawMeta: audioDuration,
                      onTogglePlay: onToggleAudio,
                      onSeek: onSeekAudio,
                    ),
                  ChatMessageType.image => GestureDetector(
                      onTap: onOpenImage,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: message.signedMediaUrl != null &&
                                    message.signedMediaUrl!.isNotEmpty
                                ? ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 230,
                                      maxHeight: 260,
                                      minWidth: 160,
                                      minHeight: 120,
                                    ),
                                    child: CachedNetworkImage(
                                      imageUrl: message.signedMediaUrl!,
                                      fit: BoxFit.cover,
                                      placeholder: (_, _) => Container(
                                        width: 210,
                                        height: 160,
                                        color: surface.border,
                                        child: const Center(
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: TalkuColors.signalMint,
                                          ),
                                        ),
                                      ),
                                      errorWidget: (_, _, _) => Container(
                                        width: 210,
                                        height: 160,
                                        color: surface.border,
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
                          ),
                          if (message.text.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
                              child: Text(
                                message.text,
                                style: TextStyle(
                                  fontSize: 13,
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
              Padding(
                padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      message.timestamp,
                      style: TextStyle(fontSize: 11, color: surface.mutedText),
                    ),
                    if (isMe) ...[
                      const SizedBox(width: 4),
                      Icon(
                        message.isRead
                            ? Icons.done_all_rounded
                            : Icons.done_rounded,
                        size: 14,
                        color: message.isRead
                            ? TalkuColors.signalMint
                            : surface.mutedText,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
