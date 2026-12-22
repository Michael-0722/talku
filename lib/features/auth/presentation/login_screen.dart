import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/core/theme/talku_colors.dart';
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
          isDark ? const Color(0xFF0E1012) : const Color(0xFFF2F4F6),
      body: SafeArea(
        child: Column(
          children: [
            // Top-left brand header (SeaTalk-style)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 22),
              child: Row(
                children: [
                  SvgPicture.asset(
                    'assets/icons/talku_icon.svg',
                    width: 34,
                    height: 34,
                    semanticsLabel: 'Talku',
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Talku',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                      color: accent,
                    ),
                  ),
                ],
              ),
            ),

            // Centered two-column login workspace
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 16,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 940),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // Left brand showcase
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(right: 56),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 84,
                                  height: 84,
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(24),
                                  ),
                                  alignment: Alignment.center,
                                  child: SvgPicture.asset(
                                    'assets/icons/talku_icon.svg',
                                    width: 56,
                                    height: 56,
                                    semanticsLabel: 'Talku',
                                  ),
                                ),
                                const SizedBox(height: 24),
                                Text(
                                  'Simple messaging\nand calls, everywhere.',
                                  style: TextStyle(
                                    fontSize: 32,
                                    height: 1.18,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.7,
                                    color: scheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Stay connected with your friends from your computer or phone in one clean workspace.',
                                  style: TextStyle(
                                    fontSize: 15,
                                    height: 1.48,
                                    color: surface.mutedText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        // Right sign-in card (email/password — no QR code)
                        Container(
                          width: 400,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 32,
                            vertical: 34,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF1C2024)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: surface.border,
                              width: 1,
                            ),
                          ),
                          child: _buildForm(surface, isDesktop: true),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Minimal footer
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                '© 2026 Talku',
                style: TextStyle(
                  fontSize: 12,
                  color: surface.mutedText,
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
            _isCreateAccount ? 'Create account' : 'Sign in to Talku',
            textAlign: isDesktop ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              fontSize: isDesktop ? 22 : 26,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _isCreateAccount
                ? 'Set up your profile to message and call friends.'
                : 'Enter your email and password to continue.',
            textAlign: isDesktop ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              fontSize: 13.5,
              color: surface.mutedText,
            ),
          ),
          const SizedBox(height: 26),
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
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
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
