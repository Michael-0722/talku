import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/core/utils/permissions_helper.dart';
import 'package:talku/features/profile/data/profile_repository.dart';
import 'package:talku/services/supabase_service.dart';

/// Clean, full-screen Profile & Settings page with live permission checks
/// and one-tap Invite Code copying.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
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
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _profileRepo = ProfileRepository();
  late String _name = widget.initialName;
  late String _bio = widget.initialBio;
  String _inviteCode = 'TALKU-8492';
  PermissionsSnapshot _permissions = const PermissionsSnapshot(
    microphone: PermissionStatus.granted,
    camera: PermissionStatus.granted,
    notifications: PermissionStatus.granted,
  );

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final perms = await PermissionsHelper.checkAll();
    if (mounted) setState(() => _permissions = perms);

    if (SupabaseService.isReady) {
      final profile = await _profileRepo.getMyProfile();
      if (mounted && profile != null) {
        setState(() {
          _name = profile.displayName;
          _bio = profile.bio;
          if (profile.inviteCode.isNotEmpty) {
            _inviteCode = profile.inviteCode;
          }
        });
      }
    }
  }

  Future<void> _requestPermission(Permission permission) async {
    await PermissionsHelper.requestOrOpenSettings(permission);
    final updated = await PermissionsHelper.checkAll();
    if (mounted) setState(() => _permissions = updated);
  }

  bool get _isCupertino =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<void> _editField({
    required String title,
    required String currentValue,
    required void Function(String value) onSaved,
  }) async {
    final controller = TextEditingController(text: currentValue);
    final result = _isCupertino
        ? await showCupertinoDialog<String>(
            context: context,
            builder: (context) => CupertinoAlertDialog(
              title: Text(title),
              content: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: CupertinoTextField(
                  controller: controller,
                  autofocus: true,
                  placeholder: title,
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
              title: Text(title),
              content: TextField(
                controller: controller,
                autofocus: true,
                decoration: InputDecoration(hintText: title),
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
      setState(() => onSaved(result));
      widget.onSave(_name, _bio);
      await _profileRepo.updateProfile(displayName: _name, bio: _bio);
    }
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
        children: [
          Center(
            child: Column(
              children: [
                Stack(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: TalkuColors.signalMint,
                          width: 2.5,
                        ),
                      ),
                      child: CircleAvatar(
                        radius: 42,
                        backgroundColor: TalkuColors.signalMint,
                        child: Text(
                          _name.isNotEmpty ? _name[0].toUpperCase() : 'Y',
                          style: const TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w700,
                            color: TalkuColors.darkCanvas,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: scheme.surface,
                          shape: BoxShape.circle,
                          border: Border.all(color: surface.border),
                        ),
                        child: Icon(
                          Icons.camera_alt_outlined,
                          size: 16,
                          color: surface.accentText,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  _name,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: TalkuColors.signalMint.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircleAvatar(
                        radius: 4,
                        backgroundColor: TalkuColors.signalMint,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _bio,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: surface.accentText,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          _SectionLabel(label: 'Account', color: surface.mutedText),
          const SizedBox(height: 8),
          _SettingsGroup(
            surface: surface,
            children: [
              _SettingsTile(
                icon: Icons.person_outline_rounded,
                title: 'Display Name',
                trailingText: _name,
                onTap: () => _editField(
                  title: 'Display Name',
                  currentValue: _name,
                  onSaved: (v) => _name = v,
                ),
              ),
              _SettingsTile(
                icon: Icons.chat_bubble_outline_rounded,
                title: 'Status',
                trailingText: _bio,
                onTap: () => _editField(
                  title: 'Status',
                  currentValue: _bio,
                  onSaved: (v) => _bio = v,
                ),
              ),
              _SettingsTile(
                icon: Icons.qr_code_rounded,
                title: 'Invite Code',
                trailingText: _inviteCode,
                trailingColor: surface.accentText,
                onTap: () {
                  Clipboard.setData(ClipboardData(text: _inviteCode));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Invite code copied!')),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 22),
          _SectionLabel(label: 'Calls & Permissions', color: surface.mutedText),
          const SizedBox(height: 8),
          _SettingsGroup(
            surface: surface,
            children: [
              _SettingsTile(
                icon: Icons.mic_none_rounded,
                title: 'Microphone',
                trailingText: PermissionsSnapshot.labelFor(
                  _permissions.microphone,
                ),
                trailingColor: _permissions.microphone.isGranted
                    ? surface.accentText
                    : TalkuColors.warmAmber,
                onTap: () => _requestPermission(Permission.microphone),
              ),
              _SettingsTile(
                icon: Icons.videocam_outlined,
                title: 'Camera',
                trailingText: PermissionsSnapshot.labelFor(_permissions.camera),
                trailingColor: _permissions.camera.isGranted
                    ? surface.accentText
                    : TalkuColors.warmAmber,
                onTap: () => _requestPermission(Permission.camera),
              ),
              _SettingsTile(
                icon: Icons.notifications_none_rounded,
                title: 'Notifications',
                trailingText: PermissionsSnapshot.labelFor(
                  _permissions.notifications,
                ),
                trailingColor: _permissions.notifications.isGranted
                    ? surface.accentText
                    : TalkuColors.warmAmber,
                onTap: () => _requestPermission(Permission.notification),
              ),
            ],
          ),
          const SizedBox(height: 28),
          FilledButton.tonalIcon(
            onPressed: () {
              Navigator.of(context).pop();
              widget.onSignOut();
            },
            style: FilledButton.styleFrom(
              backgroundColor: TalkuColors.coralRed.withValues(alpha: 0.12),
              foregroundColor: TalkuColors.coralRed,
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: const Text(
              'Sign Out',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
          color: color,
        ),
      ),
    );
  }
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.surface, required this.children});

  final TalkuSurfaceTheme surface;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: surface.border),
      ),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            children[i],
            if (i < children.length - 1)
              Divider(indent: 50, color: surface.border),
          ],
        ],
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.trailingText,
    this.trailingColor,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String trailingText;
  final Color? trailingColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;

    return ListTile(
      onTap: onTap,
      leading: Icon(icon, size: 20, color: surface.mutedText),
      title: Text(title, style: const TextStyle(fontSize: 14)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            trailingText,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: trailingColor ?? surface.mutedText,
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 18, color: surface.mutedText),
          ],
        ],
      ),
    );
  }
}
