import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/core/widgets/talku_avatar.dart';
import 'package:talku/features/chat/domain/chat_message.dart';
import 'package:talku/features/chat/presentation/media_viewer_screen.dart';
import 'package:talku/features/chat/presentation/voice_note_widgets.dart';

/// Messenger-inspired Chat Info & Customize Chat screen for a 1-on-1 conversation.
class ChatInfoScreen extends StatefulWidget {
  const ChatInfoScreen({
    super.key,
    required this.partnerName,
    required this.isPartnerOnline,
    required this.messages,
    required this.themeColor,
    required this.quickEmoji,
    required this.isMuted,
    required this.onThemeChanged,
    required this.onEmojiChanged,
    required this.onNicknameChanged,
    required this.onMuteChanged,
    required this.onStartCall,
  });

  final String partnerName;
  final bool isPartnerOnline;
  final List<ChatMessage> messages;
  final Color themeColor;
  final String quickEmoji;
  final bool isMuted;
  final void Function(Color color) onThemeChanged;
  final void Function(String emoji) onEmojiChanged;
  final void Function(String nickname) onNicknameChanged;
  final void Function(bool muted) onMuteChanged;
  final void Function({required bool isVideo}) onStartCall;

  @override
  State<ChatInfoScreen> createState() => _ChatInfoScreenState();
}

class _ChatInfoScreenState extends State<ChatInfoScreen> {
  late Color _themeColor = widget.themeColor;
  late String _quickEmoji = widget.quickEmoji;
  late String _nickname = widget.partnerName;
  late bool _isMuted = widget.isMuted;

  bool _customizeExpanded = true;
  bool _mediaExpanded = true;
  bool _callsExpanded = false;

  static const _themeOptions = <({String name, Color color})>[
    (name: 'Emerald', color: TalkuColors.deepEmerald),
    (name: 'Blue', color: Color(0xFF1B74E4)),
    (name: 'Rose', color: Color(0xFFD83B6A)),
    (name: 'Indigo', color: Color(0xFF5B53D6)),
    (name: 'Slate', color: Color(0xFF3A4450)),
  ];

  static const _emojiOptions = ['👍', '❤️', '😂', '🔥', '🥰', '🎉', '✨', '🤝'];

  bool get _isCupertino =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<void> _pickTheme() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Choose Chat Theme',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 16,
                  runSpacing: 14,
                  children: [
                    for (final opt in _themeOptions)
                      GestureDetector(
                        onTap: () {
                          setState(() => _themeColor = opt.color);
                          widget.onThemeChanged(opt.color);
                          Navigator.of(context).pop();
                        },
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: opt.color,
                                shape: BoxShape.circle,
                                border: _themeColor == opt.color
                                    ? Border.all(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurface,
                                        width: 3,
                                      )
                                    : null,
                              ),
                              child: _themeColor == opt.color
                                  ? const Icon(
                                      Icons.check_rounded,
                                      color: Colors.white,
                                    )
                                  : null,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              opt.name,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _pickEmoji() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Quick Reaction Emoji',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final e in _emojiOptions)
                      InkWell(
                        onTap: () {
                          setState(() => _quickEmoji = e);
                          widget.onEmojiChanged(e);
                          Navigator.of(context).pop();
                        },
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          width: 52,
                          height: 52,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _quickEmoji == e
                                ? _themeColor.withValues(alpha: 0.2)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(e, style: const TextStyle(fontSize: 26)),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _editNickname() async {
    final controller = TextEditingController(text: _nickname);
    final result = _isCupertino
        ? await showCupertinoDialog<String>(
            context: context,
            builder: (context) => CupertinoAlertDialog(
              title: const Text('Edit Nickname'),
              content: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: CupertinoTextField(
                  controller: controller,
                  autofocus: true,
                  placeholder: 'Nickname',
                ),
              ),
              actions: [
                CupertinoDialogAction(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                CupertinoDialogAction(
                  isDefaultAction: true,
                  onPressed: () =>
                      Navigator.of(context).pop(controller.text.trim()),
                  child: const Text('Save'),
                ),
              ],
            ),
          )
        : await showDialog<String>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Edit Nickname'),
              content: TextField(
                controller: controller,
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Nickname'),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () =>
                      Navigator.of(context).pop(controller.text.trim()),
                  child: const Text('Save'),
                ),
              ],
            ),
          );
    controller.dispose();
    if (result != null && result.isNotEmpty) {
      setState(() => _nickname = result);
      widget.onNicknameChanged(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;
    final scheme = Theme.of(context).colorScheme;
    final mediaItems = widget.messages
        .where((m) => m.type == ChatMessageType.image)
        .toList();
    final voiceItems = widget.messages
        .where((m) => m.type == ChatMessageType.audio)
        .toList();
    final callItems = widget.messages
        .where((m) => m.type == ChatMessageType.callEvent)
        .toList()
        .reversed
        .toList();

    return Scaffold(
      appBar: AppBar(
        leading: _isCupertino
            ? IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(CupertinoIcons.chevron_back, size: 22),
              )
            : null,
        title: const Text('Chat Info'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 36),
        children: [
          // Centered Partner Hero
          Center(
            child: Column(
              children: [
                TalkuAvatar(
                  name: _nickname,
                  radius: 42,
                  isOnline: widget.isPartnerOnline,
                  showOnlineDot: true,
                ),
                const SizedBox(height: 12),
                Text(
                  _nickname,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  widget.isPartnerOnline ? 'Active now' : 'Offline',
                  style: TextStyle(fontSize: 13, color: surface.mutedText),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),
          // 3 Quick-Action Circles
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _QuickAction(
                icon: _isCupertino ? CupertinoIcons.phone : Icons.call_outlined,
                label: 'Audio',
                onTap: () {
                  Navigator.of(context).pop();
                  widget.onStartCall(isVideo: false);
                },
              ),
              _QuickAction(
                icon: _isCupertino
                    ? CupertinoIcons.videocam
                    : Icons.videocam_outlined,
                label: 'Video',
                onTap: () {
                  Navigator.of(context).pop();
                  widget.onStartCall(isVideo: true);
                },
              ),
              _QuickAction(
                icon: _isMuted
                    ? Icons.notifications_off_outlined
                    : Icons.notifications_none_rounded,
                label: _isMuted ? 'Unmute' : 'Mute',
                onTap: () {
                  setState(() => _isMuted = !_isMuted);
                  widget.onMuteChanged(_isMuted);
                },
              ),
            ],
          ),

          const SizedBox(height: 24),
          // Customize chat accordion
          _SectionHeader(
            title: 'Customize chat',
            expanded: _customizeExpanded,
            onTap: () =>
                setState(() => _customizeExpanded = !_customizeExpanded),
          ),
          if (_customizeExpanded) ...[
            _InfoRow(
              leading: CircleAvatar(radius: 13, backgroundColor: _themeColor),
              title: 'Change theme',
              onTap: _pickTheme,
            ),
            _InfoRow(
              leading: Text(_quickEmoji, style: const TextStyle(fontSize: 22)),
              title: 'Change emoji',
              onTap: _pickEmoji,
            ),
            _InfoRow(
              leading: const Icon(Icons.text_fields_rounded, size: 22),
              title: 'Edit nickname',
              trailing: _nickname,
              onTap: _editNickname,
            ),
          ],

          const SizedBox(height: 12),
          // Media & files accordion
          _SectionHeader(
            title: 'Media & files',
            expanded: _mediaExpanded,
            onTap: () => setState(() => _mediaExpanded = !_mediaExpanded),
          ),
          if (_mediaExpanded) ...[
            if (mediaItems.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Text(
                  'No photos shared yet',
                  style: TextStyle(fontSize: 13, color: surface.mutedText),
                ),
              )
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                itemCount: mediaItems.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                ),
                itemBuilder: (context, index) {
                  final item = mediaItems[index];
                  return GestureDetector(
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => MediaViewerScreen(
                            caption: item.text,
                            imageUrl: item.signedMediaUrl,
                          ),
                        ),
                      );
                    },
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: item.signedMediaUrl != null &&
                              item.signedMediaUrl!.isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: item.signedMediaUrl!,
                              fit: BoxFit.cover,
                            )
                          : Container(
                              color: surface.border,
                              child: const Icon(Icons.photo_outlined),
                            ),
                    ),
                  );
                },
              ),
            _InfoRow(
              leading: const Icon(Icons.graphic_eq_rounded, size: 22),
              title: 'Voice notes',
              trailing: '${voiceItems.length}',
              onTap: voiceItems.isEmpty
                  ? null
                  : () {
                      showModalBottomSheet<void>(
                        context: context,
                        backgroundColor: scheme.surface,
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(24),
                          ),
                        ),
                        builder: (_) => SafeArea(
                          child: ListView(
                            shrinkWrap: true,
                            padding: const EdgeInsets.all(20),
                            children: [
                              const Text(
                                'Voice Notes',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 12),
                              for (final v in voiceItems)
                                ListTile(
                                  leading: const Icon(
                                    Icons.mic_none_rounded,
                                    color: TalkuColors.signalMint,
                                  ),
                                  title: Text(
                                    v.isMe ? 'You' : _nickname,
                                    style: const TextStyle(fontSize: 14),
                                  ),
                                  subtitle: Text(v.timestamp),
                                  trailing: Text(
                                    VoiceNoteMeta.parse(
                                      v.text.isNotEmpty ? v.text : v.durationLabel,
                                    ).durationLabel,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
            ),
          ],

          const SizedBox(height: 12),
          // Call history accordion
          _SectionHeader(
            title: 'Call history (${callItems.length})',
            expanded: _callsExpanded,
            onTap: () => setState(() => _callsExpanded = !_callsExpanded),
          ),
          if (_callsExpanded) ...[
            if (callItems.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Text(
                  'No calls yet',
                  style: TextStyle(fontSize: 13, color: surface.mutedText),
                ),
              )
            else
              for (final c in callItems)
                ListTile(
                  dense: true,
                  leading: Icon(
                    (c.durationLabel == 'missed' ||
                            c.durationLabel == 'declined')
                        ? Icons.call_missed_rounded
                        : Icons.call_rounded,
                    size: 20,
                    color: (c.durationLabel == 'missed' ||
                            c.durationLabel == 'declined')
                        ? TalkuColors.coralRed
                        : _themeColor,
                  ),
                  title: Text(c.text, style: const TextStyle(fontSize: 14)),
                  trailing: Text(
                    c.timestamp,
                    style: TextStyle(fontSize: 12, color: surface.mutedText),
                  ),
                ),
          ],
        ],
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: surface.subtleSurface,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 20),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(fontSize: 12, color: surface.mutedText),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.expanded,
    required this.onTap,
  });

  final String title;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            Icon(
              expanded
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              color: surface.mutedText,
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.leading,
    required this.title,
    this.trailing,
    this.onTap,
  });

  final Widget leading;
  final String title;
  final String? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;

    return ListTile(
      onTap: onTap,
      dense: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: SizedBox(width: 28, child: Center(child: leading)),
      title: Text(title, style: const TextStyle(fontSize: 14)),
      trailing: trailing != null
          ? Text(
              trailing!,
              style: TextStyle(fontSize: 13, color: surface.mutedText),
            )
          : null,
    );
  }
}
