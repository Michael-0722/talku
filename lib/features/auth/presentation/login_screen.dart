import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/core/theme/theme_controller.dart';
import 'package:talku/features/auth/data/auth_repository.dart';
import 'package:talku/services/supabase_service.dart';

/// Clean, unboxed native mobile sign-in / sign-up screen.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.onSignedIn});

  final void Function(String displayName)? onSignedIn;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _authRepo = AuthRepository();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _isCreateAccount = false;
  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _toggleMode(bool createAccount) {
    if (_isCreateAccount == createAccount) return;
    setState(() {
      _isCreateAccount = createAccount;
      _errorMessage = null;
      _formKey.currentState?.reset();
    });
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final name = _nameController.text.trim().isNotEmpty
        ? _nameController.text.trim()
        : email.split('@').first;

    if (!SupabaseService.isReady) {
      widget.onSignedIn?.call(name);
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      if (_isCreateAccount) {
        final res = await _authRepo.signUp(
          displayName: name,
          email: email,
          password: password,
        );
        if (mounted && res.session == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Account created. Check your email to confirm.'),
            ),
          );
          _toggleMode(false);
        }
      } else {
        await _authRepo.signIn(email: email, password: password);
      }
      if (mounted) widget.onSignedIn?.call(name);
    } on AuthException catch (e) {
      if (mounted) setState(() => _errorMessage = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _errorMessage = 'Connection error. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;
    final isDesktop = MediaQuery.sizeOf(context).width >= 900;

    if (isDesktop) {
      return _buildDesktopLayout(context, surface);
    }

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: _buildForm(surface, isDesktop: false),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopLayout(BuildContext context, TalkuSurfaceTheme surface) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? TalkuColors.signalMint : TalkuColors.deepEmerald;

    return Scaffold(
      backgroundColor:
          isDark ? TalkuColors.darkCanvas : const Color(0xFFF6F7F9),
      body: SafeArea(
        child: Column(
          children: [
            // Top bar: brand mark left + quiet theme switcher right
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
              child: Row(
                children: [
                  SvgPicture.asset(
                    'assets/icons/talku_icon.svg',
                    width: 28,
                    height: 28,
                    semanticsLabel: 'Talku',
                  ),
                  const SizedBox(width: 9),
                  Text.rich(
                    TextSpan(
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                        color: scheme.onSurface,
                      ),
                      children: [
                        const TextSpan(text: 'Talk'),
                        TextSpan(
                          text: 'u',
                          style: TextStyle(color: accent),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Tooltip(
                    message:
                        isDark ? 'Switch to Light mode' : 'Switch to Dark mode',
                    child: IconButton(
                      onPressed: () {
                        ThemeController.instance.setMode(
                          isDark ? ThemeMode.light : ThemeMode.dark,
                        );
                      },
                      icon: Icon(
                        isDark
                            ? Icons.light_mode_outlined
                            : Icons.dark_mode_outlined,
                        size: 20,
                        color: surface.mutedText,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Centered split layout — product intro & live preview left, sign-in right
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 16,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 880),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(right: 64),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Direct chat and calls,\nwithout the noise.',
                                  style: TextStyle(
                                    fontSize: 36,
                                    height: 1.15,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.9,
                                    color: scheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  'Private messages, voice notes, and HD calls on your phone or browser.',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    height: 1.5,
                                    color: surface.mutedText,
                                  ),
                                ),
                                const SizedBox(height: 22),
                                Text(
                                  'Web  ·  iOS  ·  Android',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    letterSpacing: 0.2,
                                    color: accent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        Container(
                          width: 392,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 30,
                            vertical: 32,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? TalkuColors.darkSurface
                                : Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: surface.border,
                              width: 1,
                            ),
                            boxShadow: isDark
                                ? null
                                : const [
                                    BoxShadow(
                                      color: Color(0x0D111315),
                                      offset: Offset(0, 8),
                                      blurRadius: 24,
                                    ),
                                  ],
                          ),
                          child: _buildForm(surface, isDesktop: true),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text(
                'Talku Web',
                style: TextStyle(
                  fontSize: 12,
                  color: surface.mutedText.withValues(alpha: 0.7),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildForm(TalkuSurfaceTheme surface, {required bool isDesktop}) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!isDesktop) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: SvgPicture.asset(
                'assets/icons/talku_icon.svg',
                width: 46,
                height: 46,
                semanticsLabel: 'Talku',
              ),
            ),
            const SizedBox(height: 20),
          ],
          Text(
            _isCreateAccount ? 'Create account' : 'Sign in',
            style: TextStyle(
              fontSize: isDesktop ? 22 : 26,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.45,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _isCreateAccount
                ? 'Set up your profile to message and call.'
                : 'Use your email and password to continue.',
            style: TextStyle(
              fontSize: 13.5,
              color: surface.mutedText,
            ),
          ),
          const SizedBox(height: 24),
                    if (_errorMessage != null) ...[
                      Text(
                        _errorMessage!,
                        style: const TextStyle(
                          color: TalkuColors.coralRed,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_isCreateAccount) ...[
                      TextFormField(
                        controller: _nameController,
                        textInputAction: TextInputAction.next,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Display Name',
                        ),
                        validator: (value) {
                          if (_isCreateAccount &&
                              (value?.trim().length ?? 0) < 2) {
                            return 'Enter at least 2 characters';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextFormField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(
                        labelText: 'Email',
                      ),
                      validator: (value) {
                        final trimmed = value?.trim() ?? '';
                        if (trimmed.isEmpty || !trimmed.contains('@')) {
                          return 'Enter a valid email address';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      textInputAction: _isCreateAccount
                          ? TextInputAction.next
                          : TextInputAction.done,
                      autofillHints: const [AutofillHints.password],
                      onFieldSubmitted: (_) {
                        if (!_isCreateAccount && !_isLoading) _submit();
                      },
                      decoration: InputDecoration(
                        labelText: 'Password',
                        suffixIcon: IconButton(
                          onPressed: () {
                            setState(
                              () => _obscurePassword = !_obscurePassword,
                            );
                          },
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 19,
                            color: surface.mutedText,
                          ),
                        ),
                      ),
                      validator: (value) {
                        if ((value ?? '').length < 6) {
                          return 'Password must be at least 6 characters';
                        }
                        return null;
                      },
                    ),
                    if (_isCreateAccount) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _confirmController,
                        obscureText: _obscurePassword,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) {
                          if (!_isLoading) _submit();
                        },
                        decoration: const InputDecoration(
                          labelText: 'Confirm Password',
                        ),
                        validator: (value) {
                          if (_isCreateAccount &&
                              value != _passwordController.text) {
                            return 'Passwords do not match';
                          }
                          return null;
                        },
                      ),
                    ],
                    const SizedBox(height: 22),
                    FilledButton(
                      onPressed: _isLoading ? null : _submit,
                      child: _isLoading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              _isCreateAccount ? 'Create Account' : 'Sign In',
                            ),
                    ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                _isCreateAccount
                    ? 'Already have an account?'
                    : 'Don\'t have an account?',
                style: TextStyle(
                  fontSize: 13.5,
                  color: surface.mutedText,
                ),
              ),
              TextButton(
                onPressed: () => _toggleMode(!_isCreateAccount),
                child: Text(
                  _isCreateAccount ? 'Sign In' : 'Create Account',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: surface.accentText,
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
