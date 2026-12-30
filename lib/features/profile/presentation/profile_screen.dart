import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/core/theme/theme_controller.dart';
import 'package:talku/core/widgets/talku_avatar.dart';
import 'package:talku/core/widgets/talku_qr_code.dart';
import 'package:talku/features/profile/data/profile_repository.dart';
import 'package:talku/features/profile/presentation/avatar_crop_dialog.dart';
import 'package:talku/services/supabase_service.dart';

/// Restrained, native-feeling Profile & Settings screen:
/// profile picture upload, scannable QR code, active status toggle, and sign out.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.initialName,
    required this.initialBio,
    required this.onSave,
    required this.onSignOut,
    this.initialAvatarUrl,
    this.initialActiveStatus = true,
    this.onAvatarChanged,
    this.onActiveStatusChanged,
    this.isEmbedded = false,
  });

  final String initialName;
  final String initialBio;
  final String? initialAvatarUrl;
  final bool initialActiveStatus;
  final void Function(String name, String bio) onSave;
  final void Function(String? avatarUrl)? onAvatarChanged;
  final void Function(bool enabled)? onActiveStatusChanged;
  final VoidCallback onSignOut;
  final bool isEmbedded;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _profileRepo = ProfileRepository();
  final _imagePicker = ImagePicker();
  late String _name = widget.initialName;
  late String _bio = widget.initialBio;
  late String? _avatarUrl = widget.initialAvatarUrl;
  late bool _isActiveStatusOn = widget.initialActiveStatus;
  bool _isUploadingAvatar = false;
  String _inviteCode = 'TALKU-8492';

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    if (!SupabaseService.isReady) return;
    final profile = await _profileRepo.getMyProfile();
    if (mounted && profile != null) {
      setState(() {
        _name = profile.displayName;
        _bio = profile.bio;
        if (profile.avatarUrl != null && profile.avatarUrl!.isNotEmpty) {
          _avatarUrl = profile.avatarUrl;
        }
        if (profile.inviteCode.isNotEmpty) {
          _inviteCode = profile.inviteCode;
        }
      });
    }
  }

  bool get _isCupertino =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<void> _pickAndUploadAvatar() async {
    final picked = await _imagePicker.pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) return;

    final rawBytes = await picked.readAsBytes();
    if (!mounted) return;

    // Open interactive circular crop/zoom/rotate editor before uploading.
    final croppedBytes = await AvatarCropDialog.show(context, rawBytes);
    if (croppedBytes == null || !mounted) return;

    setState(() => _isUploadingAvatar = true);
    try {
      if (SupabaseService.isReady) {
        final signedUrl = await _profileRepo.uploadAvatar(
          bytes: croppedBytes,
          extension: 'png',
          contentType: 'image/png',
        );
        if (mounted && signedUrl != null) {
          setState(() => _avatarUrl = signedUrl);
          widget.onAvatarChanged?.call(signedUrl);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Profile photo updated')),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Connect Supabase to upload photos')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not update profile photo. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploadingAvatar = false);
    }
  }

  void _showQrDialog() {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;
    final scheme = Theme.of(context).colorScheme;

    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: surface.border),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _name,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Scan to add me on Talku',
                style: TextStyle(fontSize: 13, color: surface.mutedText),
              ),
              const SizedBox(height: 18),
              TalkuQrCode(
                data: _inviteCode,
                size: 196,
              ),
              const SizedBox(height: 14),
              Text(
                _inviteCode,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.0,
                  color: surface.mutedText,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: _inviteCode));
                      Navigator.of(dialogContext).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Code copied')),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 17),
                    label: const Text('Copy code'),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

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
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.isEmbedded,
        leading: !widget.isEmbedded && _isCupertino
            ? IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(CupertinoIcons.chevron_back, size: 22),
              )
            : null,
        title: const Text('Profile'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 36),
        children: [
          Center(
            child: Column(
              children: [
                GestureDetector(
                  onTap: _isUploadingAvatar ? null : _pickAndUploadAvatar,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      TalkuAvatar(
                        name: _name,
                        radius: 44,
                        imageUrl: _avatarUrl,
                        isOnline: _isActiveStatusOn,
                        showOnlineDot: _isActiveStatusOn,
                      ),
                      if (_isUploadingAvatar)
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.45),
                              shape: BoxShape.circle,
                            ),
                            child: const Center(
                              child: SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        right: -2,
                        top: -2,
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: surface.subtleSurface,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Theme.of(context).scaffoldBackgroundColor,
                              width: 2,
                            ),
                          ),
                          child: Icon(
                            Icons.camera_alt_outlined,
                            size: 14,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _name,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _bio,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: surface.mutedText,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          Padding(
            padding: const EdgeInsets.only(left: 6, bottom: 8),
            child: Text(
              'Profile',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: surface.mutedText,
              ),
            ),
          ),
          _SettingsGroup(
            surface: surface,
            children: [
              _SettingsTile(
                icon: Icons.photo_camera_outlined,
                title: 'Profile photo',
                trailingText: _avatarUrl != null ? 'Change' : 'Set',
                onTap: _isUploadingAvatar ? null : _pickAndUploadAvatar,
              ),
              _SettingsTile(
                icon: Icons.person_outline_rounded,
                title: 'Name',
                trailingText: _name,
                onTap: () => _editField(
                  title: 'Name',
                  currentValue: _name,
                  onSaved: (v) => _name = v,
                ),
              ),
              _SettingsTile(
                icon: Icons.notes_rounded,
                title: 'About',
                trailingText: _bio,
                onTap: () => _editField(
                  title: 'About',
                  currentValue: _bio,
                  onSaved: (v) => _bio = v,
                ),
              ),
              _SettingsTile(
                icon: Icons.qr_code_2_rounded,
                title: 'QR code',
                trailingText: 'Show',
                onTap: _showQrDialog,
              ),
            ],
          ),
          const SizedBox(height: 22),
          Padding(
            padding: const EdgeInsets.only(left: 6, bottom: 8),
            child: Text(
              'Preferences',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: surface.mutedText,
              ),
            ),
          ),
          _SettingsGroup(
            surface: surface,
            children: [
              SwitchListTile.adaptive(
                value: _isActiveStatusOn,
                activeTrackColor: isDark
                    ? TalkuColors.signalMint
                    : TalkuColors.deepEmerald,
                secondary: Icon(
                  Icons.circle,
                  size: 12,
                  color: _isActiveStatusOn
                      ? TalkuColors.signalMint
                      : surface.mutedText,
                ),
                title: const Text(
                  'Active status',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w400),
                ),
                subtitle: Text(
                  _isActiveStatusOn ? 'Visible to friends' : 'Hidden',
                  style: TextStyle(fontSize: 12.5, color: surface.mutedText),
                ),
                onChanged: (value) {
                  setState(() => _isActiveStatusOn = value);
                  widget.onActiveStatusChanged?.call(value);
                },
              ),
              ListenableBuilder(
                listenable: ThemeController.instance,
                builder: (context, _) {
                  final mode = ThemeController.instance.mode;
                  return ListTile(
                    leading: Icon(
                      mode == ThemeMode.light
                          ? Icons.light_mode_outlined
                          : (mode == ThemeMode.dark
                              ? Icons.dark_mode_outlined
                              : Icons.brightness_auto_outlined),
                      size: 20,
                      color: scheme.onSurface.withValues(alpha: 0.78),
                    ),
                    title: const Text(
                      'Appearance',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    trailing: _ThemeModeSegment(
                      selected: mode,
                      onChanged: ThemeController.instance.setMode,
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 22),
          _SettingsGroup(
            surface: surface,
            children: [
              ListTile(
                onTap: () {
                  if (!widget.isEmbedded && Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  }
                  widget.onSignOut();
                },
                leading: const Icon(
                  Icons.logout_rounded,
                  size: 20,
                  color: TalkuColors.coralRed,
                ),
                title: const Text(
                  'Sign Out',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: TalkuColors.coralRed,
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

class _ThemeModeSegment extends StatelessWidget {
  const _ThemeModeSegment({
    required this.selected,
    required this.onChanged,
  });

  final ThemeMode selected;
  final void Function(ThemeMode mode) onChanged;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;
    final scheme = Theme.of(context).colorScheme;

    Widget option(String label, ThemeMode mode) {
      final active = selected == mode;
      return InkWell(
        onTap: () => onChanged(mode),
        borderRadius: BorderRadius.circular(7),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: active ? scheme.onSurface : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: active ? scheme.surface : surface.mutedText,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: surface.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          option('Auto', ThemeMode.system),
          option('Light', ThemeMode.light),
          option('Dark', ThemeMode.dark),
        ],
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
    return Material(
      color: surface.subtleSurface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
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
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String trailingText;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;
    final onSurface = Theme.of(context).colorScheme.onSurface;

    return ListTile(
      onTap: onTap,
      leading: Icon(icon, size: 20, color: onSurface.withValues(alpha: 0.78)),
      title: Text(
        title,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w400),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 140),
            child: Text(
              trailingText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                color: surface.mutedText,
              ),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: surface.mutedText,
            ),
          ],
        ],
      ),
    );
  }
}
