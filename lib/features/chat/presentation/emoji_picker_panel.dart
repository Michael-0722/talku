import 'package:flutter/material.dart';
import 'package:talku/core/theme/talku_colors.dart';

/// Restrained, fast inline emoji picker for desktop web and mobile chat composers.
class EmojiPickerPanel extends StatefulWidget {
  const EmojiPickerPanel({
    super.key,
    required this.onEmojiSelected,
    required this.accentColor,
  });

  final void Function(String emoji) onEmojiSelected;
  final Color accentColor;

  @override
  State<EmojiPickerPanel> createState() => _EmojiPickerPanelState();
}

class _EmojiPickerPanelState extends State<EmojiPickerPanel> {
  int _categoryIndex = 0;

  static const _categories =
      <({IconData icon, String label, List<String> items})>[
    (
      icon: Icons.sentiment_satisfied_outlined,
      label: 'Smileys',
      items: [
        '😀', '😃', '😄', '😁', '😆', '😅', '😂', '🤣',
        '😊', '😇', '🙂', '😉', '😍', '🥰', '😘', '😋',
        '😜', '🤪', '🤨', '🧐', '🤓', '😎', '🤩', '🥳',
        '😏', '😒', '😞', '😔', '😟', '😕', '🙁', '😢',
        '😭', '😤', '😠', '😡', '🤯', '😳', '🥵', '🥶',
        '😱', '😨', '🤗', '🤔', '🤭', '🤫', '🤥', '😴',
      ],
    ),
    (
      icon: Icons.front_hand_outlined,
      label: 'Gestures',
      items: [
        '👍', '👎', '👌', '✌️', '🤞', '🤟', '🤘', '🤙',
        '👋', '🤚', '🖐️', '✋', '👏', '🙌', '👐', '🤲',
        '🤝', '🙏', '💪', '🫶', '🫡', '🫰', '👀', '🫵',
      ],
    ),
    (
      icon: Icons.favorite_border_rounded,
      label: 'Hearts',
      items: [
        '❤️', '🧡', '💛', '💚', '💙', '💜', '🖤', '🤍',
        '💔', '❣️', '💕', '💞', '💓', '💗', '💖', '💘',
        '🔥', '✨', '⭐', '🌟', '💫', '🎉', '🎊', '🎈',
        '🏆', '🥇', '💯', '✅', '❌', '⚡', '🌈', '☀️',
      ],
    ),
    (
      icon: Icons.local_cafe_outlined,
      label: 'Everyday',
      items: [
        '☕', '🧋', '🍵', '🍕', '🍔', '🍟', '🍜', '🍣',
        '🍰', '🎂', '🍦', '🍩', '🎵', '🎶', '🎧', '🎮',
        '📱', '💻', '📷', '📞', '✈️', '🚗', '🏠', '🌙',
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;
    final scheme = Theme.of(context).colorScheme;
    final current = _categories[_categoryIndex];

    return Container(
      height: 224,
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: surface.border, width: 1)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Row(
              children: [
                for (var i = 0; i < _categories.length; i++) ...[
                  InkWell(
                    onTap: () => setState(() => _categoryIndex = i),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _categoryIndex == i
                            ? surface.subtleSurface
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        _categories[i].icon,
                        size: 18,
                        color: _categoryIndex == i
                            ? widget.accentColor
                            : surface.mutedText,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                const Spacer(),
                Text(
                  current.label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: surface.mutedText,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 46,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
              ),
              itemCount: current.items.length,
              itemBuilder: (context, index) {
                final emoji = current.items[index];
                return InkWell(
                  onTap: () => widget.onEmojiSelected(emoji),
                  borderRadius: BorderRadius.circular(10),
                  child: Center(
                    child: Text(
                      emoji,
                      style: const TextStyle(fontSize: 23),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
