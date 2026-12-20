import 'package:flutter/material.dart';
import 'package:talku/core/theme/talku_colors.dart';

/// Improved profile & settings bottom sheet with editable name, bio,
/// permission status, and sign out.
class ProfileSheet extends StatefulWidget {
  const ProfileSheet({
    super.key,
    required this.initialName,
    required this.initialBio,
    required this.onSave,
    required this.onSignOut,
  });

  final String initialName;
  final String initialBio;
  final void Function(String name, String bio) onSave;
  final VoidCallback onSignOut;

  @override
  State<ProfileSheet> createState() => _ProfileSheetState();
}

class _ProfileSheetState extends State<ProfileSheet> {
  late final _nameController = TextEditingController(text: widget.initialName);
  late final _bioController = TextEditingController(text: widget.initialBio);

  @override
  void dispose() {
    _nameController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  void _save() {
    final name = _nameController.text.trim();
    final bio = _bioController.text.trim();
    if (name.isEmpty) return;
    widget.onSave(name, bio.isEmpty ? 'Available for calls' : bio);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        16,
        24,
        24 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: surface.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Stack(
                children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: TalkuColors.signalMint,
                    child: Text(
                      widget.initialName.isNotEmpty
                          ? widget.initialName[0].toUpperCase()
                          : 'Y',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: TalkuColors.darkCanvas,
                      ),
                    ),
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        shape: BoxShape.circle,
                        border: Border.all(color: surface.border),
                      ),
                      child: Icon(
                        Icons.camera_alt_outlined,
                        size: 13,
                        color: surface.accentText,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.initialName,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      widget.initialBio,
                      style: TextStyle(fontSize: 13, color: surface.accentText),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _nameController,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Display Name'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _bioController,
            decoration: const InputDecoration(labelText: 'Status / Bio'),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _save,
            child: const Text('Save Profile'),
          ),
          const SizedBox(height: 16),
          const _PermissionRow(
            icon: Icons.mic_none_rounded,
            label: 'Microphone',
            status: 'Ready',
          ),
          const _PermissionRow(
            icon: Icons.videocam_outlined,
            label: 'Camera',
            status: 'Ready',
          ),
          const _PermissionRow(
            icon: Icons.notifications_none_rounded,
            label: 'Background Call Alerts',
            status: 'Ready',
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: widget.onSignOut,
            style: OutlinedButton.styleFrom(
              foregroundColor: TalkuColors.coralRed,
              side: const BorderSide(color: TalkuColors.coralRed),
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: const Text('Sign Out'),
          ),
        ],
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({
    required this.icon,
    required this.label,
    required this.status,
  });

  final IconData icon;
  final String label;
  final String status;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 20, color: surface.mutedText),
          const SizedBox(width: 12),
          Expanded(child: Text(label, style: const TextStyle(fontSize: 14))),
          Text(
            status,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: surface.accentText,
            ),
          ),
        ],
      ),
    );
  }
}
