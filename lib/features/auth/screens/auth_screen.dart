import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/app_links.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/state/auth_provider.dart';
import '../../../shared/widgets/brand.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  bool _isSignUp = false;
  bool _obscurePassword = true;
  bool _emailConfirmationSent = false;
  bool _resetSent = false;
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();
  String? _errorMessage;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pulpitTheme = ref.watch(themeProvider);
    final colors = PulpitColors.of(pulpitTheme);
    final authState = ref.watch(authNotifierProvider);

    // Listen for auth success/failure. Navigation is gated on the presence
    // of an actual session — sign-up with email-confirmation enabled returns
    // a User object but no session, and we don't want to bounce the user to
    // '/' just to have the router throw them back here.
    ref.listen(authNotifierProvider, (prev, next) {
      if (prev == null) return;
      next.whenOrNull(
        data: (user) {
          final hasSession = supabase.auth.currentSession != null;
          if (user != null && hasSession && mounted) {
            context.go('/');
          }
        },
        error: (e, _) {
          if (prev is! AsyncLoading) return;
          setState(() => _errorMessage = _parseError(e));
        },
      );
    });

    // Sign-up confirmation screen takes priority over the form.
    if (_emailConfirmationSent) {
      return _buildConfirmationScreen(colors);
    }

    final palette = ref.watch(themeProvider).palette;
    final cream = colors.isDark ? const Color(0xFFF1EBDF) : colors.textPrimary;
    final ink = colors.isDark ? const Color(0xFF17130C) : colors.background;
    final busy = authState.isLoading;

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: AutofillGroup(
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
            children: [
              Row(
                children: [
                  FlameMark(size: 24, palette: palette),
                  const SizedBox(width: 10),
                  Text(
                    'PulpitFlow',
                    style: PulpitFonts.display(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                ],
              ).animate().fadeIn(duration: 400.ms),
              const SizedBox(height: 40),
              Text(
                _isSignUp ? 'CREATE YOUR ACCOUNT' : 'SIGN IN',
                style: PulpitType.eyebrow(colors.accent),
              ),
              const SizedBox(height: 8),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: _isSignUp
                          ? 'Begin your\n'
                          : 'Welcome back\nto your ',
                    ),
                    TextSpan(
                      text: 'study',
                      style: PulpitType.accentItalic(colors, size: 38),
                    ),
                  ],
                ),
                style: PulpitType.headline(colors, size: 38),
              ).animate().fadeIn(duration: 400.ms, delay: 80.ms),
              const SizedBox(height: 10),
              Text(
                _isSignUp
                    ? 'Your sermons, highlights and notes, kept safe and on '
                          'every device.'
                    : 'Your sermons are waiting where you left them.',
                style: PulpitType.label(colors),
              ),
              const SizedBox(height: 28),

              if (_isSignUp) ...[
                _fieldLabel(colors, 'YOUR NAME'),
                _buildTextField(
                  controller: _nameController,
                  hint: 'Solomon Stephen',
                  colors: colors,
                  autofill: AutofillHints.name,
                  capitalization: TextCapitalization.words,
                ),
                const SizedBox(height: 18),
              ],
              _fieldLabel(colors, 'EMAIL'),
              _buildTextField(
                controller: _emailController,
                hint: 'you@yourchurch.org',
                colors: colors,
                keyboardType: TextInputType.emailAddress,
                autofill: AutofillHints.email,
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(child: _fieldLabel(colors, 'PASSWORD')),
                  if (!_isSignUp)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () {
                          HapticFeedback.lightImpact();
                          _showForgotPassword(colors);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          child: Text(
                            'Forgot it?',
                            style: PulpitFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: colors.accent,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              _buildTextField(
                controller: _passwordController,
                hint: _isSignUp ? 'At least 6 characters' : 'Your password',
                colors: colors,
                obscureText: _obscurePassword,
                autofill: _isSignUp
                    ? AutofillHints.newPassword
                    : AutofillHints.password,
                onSubmitted: (_) => busy ? null : _handleEmailAuth(),
                suffix: IconButton(
                  tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    setState(() => _obscurePassword = !_obscurePassword);
                  },
                  icon: Icon(
                    _obscurePassword
                        ? PhosphorIconsLight.eye
                        : PhosphorIconsLight.eyeSlash,
                    color: colors.textSecondary,
                    size: 20,
                  ),
                ),
              ),

              if (_errorMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Semantics(
                    liveRegion: true,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            PhosphorIconsLight.warningCircle,
                            color: colors.error,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: PulpitFonts.inter(
                              fontSize: 14,
                              height: 1.4,
                              color: colors.error,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ).animate().fadeIn(duration: 250.ms),

              const SizedBox(height: 24),
              FilledButton(
                onPressed: busy ? null : _handleEmailAuth,
                style: FilledButton.styleFrom(
                  backgroundColor: cream,
                  foregroundColor: ink,
                  disabledBackgroundColor: cream.withValues(alpha: 0.6),
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  textStyle: PulpitFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: busy
                    ? SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          color: ink,
                          strokeWidth: 2,
                        ),
                      )
                    : Text(_isSignUp ? 'Create Account' : 'Sign In'),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: busy ? null : _handleGoogleSignIn,
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.textPrimary,
                  minimumSize: const Size.fromHeight(52),
                  side: BorderSide(color: colors.border),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  textStyle: PulpitFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Image.asset(
                      'assets/google_logo.png',
                      height: 18,
                      width: 18,
                      errorBuilder: (_, _, _) => Icon(
                        PhosphorIconsLight.googleLogo,
                        color: colors.textPrimary,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Text('Continue with Google'),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // Shown for both: Google makes a new account from either one.
              Center(
                child: TextButton(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    openPrivacyPolicy(context);
                  },
                  child: Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(text: 'How we handle your information: '),
                        TextSpan(
                          text: 'Privacy Policy',
                          style: PulpitFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: colors.accent,
                          ),
                        ),
                      ],
                    ),
                    textAlign: TextAlign.center,
                    style: PulpitFonts.inter(
                      fontSize: 13,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Center(
                child: TextButton(
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _isSignUp = !_isSignUp;
                      _errorMessage = null;
                    });
                  },
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: _isSignUp
                              ? 'Already have an account?  '
                              : 'New to PulpitFlow?  ',
                        ),
                        TextSpan(
                          text: _isSignUp ? 'Sign In' : 'Create an Account',
                          style: PulpitFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    style: PulpitFonts.inter(
                      fontSize: 14,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 28),
              // A projectionist may have no account at all: their way in.
              Material(
                color: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: colors.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    context.push('/projection');
                  },
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                    child: Row(
                      children: [
                        Icon(
                          PhosphorIconsLight.projectorScreen,
                          size: 22,
                          color: colors.accent,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'On the media desk?',
                                style: PulpitFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: colors.textPrimary,
                                ),
                              ),
                              Text(
                                'Connect a screen with the preacher’s code. '
                                'No account needed.',
                                style: PulpitType.caption(colors),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          PhosphorIconsLight.caretRight,
                          size: 16,
                          color: colors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fieldLabel(PulpitColors colors, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: PulpitType.eyebrow(colors.textSecondary)),
  );

  Widget _buildTextField({
    required TextEditingController controller,
    required String hint,
    required PulpitColors colors,
    TextInputType keyboardType = TextInputType.text,
    bool obscureText = false,
    String? autofill,
    TextCapitalization capitalization = TextCapitalization.none,
    ValueChanged<String>? onSubmitted,
    Widget? suffix,
  }) {
    final isEmail = keyboardType == TextInputType.emailAddress;
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscureText,
      autocorrect: !(isEmail || obscureText),
      enableSuggestions: !(isEmail || obscureText),
      textCapitalization: capitalization,
      autofillHints: autofill == null ? null : [autofill],
      textInputAction: onSubmitted != null
          ? TextInputAction.done
          : TextInputAction.next,
      onSubmitted: onSubmitted,
      style: PulpitFonts.inter(
        color: colors.textPrimary,
        fontSize: 16,
        fontWeight: FontWeight.w500,
      ),
      decoration: InputDecoration(
        hintText: '$hint…',
        hintStyle: PulpitFonts.inter(color: colors.textSecondary, fontSize: 16),
        suffixIcon: suffix,
        filled: true,
        fillColor: colors.card,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.accent, width: 1.4),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
      ),
      onChanged: (_) {
        if (_errorMessage != null) setState(() => _errorMessage = null);
      },
    );
  }

  Future<void> _handleEmailAuth() async {
    // This is the primary conversion action on the whole screen (sign in or
    // create account) and, unlike almost every other screen in the app, this
    // entire file had zero haptic feedback before this pass.
    HapticFeedback.mediumImpact();
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      setState(() => _errorMessage = 'Please fill in all fields');
      return;
    }

    setState(() => _errorMessage = null);

    if (_isSignUp) {
      final name = _nameController.text.trim();
      if (name.isEmpty) {
        setState(() => _errorMessage = 'Please enter your name');
        return;
      }
      await ref
          .read(authNotifierProvider.notifier)
          .signUpWithEmail(email, password, name);
    } else {
      await ref
          .read(authNotifierProvider.notifier)
          .signInWithEmail(email, password);
    }

    if (!mounted) return;

    // If the call surfaced an error, _errorMessage is already set by the
    // ref.listen above — bail out without navigating or flipping screens.
    final state = ref.read(authNotifierProvider);
    if (state.hasError) return;

    // Decide what to do based on whether a session was actually created.
    //   • Session exists → user is fully signed in, go to '/'.
    //   • No session after sign-up → email confirmation is required by
    //     Supabase; show the "check your email" screen.
    //   • No session after sign-in (rare) → likely the account exists but
    //     hasn't been confirmed; surface a clear error.
    final session = supabase.auth.currentSession;
    if (session != null) {
      context.go('/');
      return;
    }

    if (_isSignUp) {
      setState(() => _emailConfirmationSent = true);
    } else {
      setState(() {
        _errorMessage =
            'Please check your email to confirm your account before signing in.';
      });
    }
  }

  Future<void> _handleGoogleSignIn() async {
    HapticFeedback.mediumImpact();
    setState(() => _errorMessage = null);
    await ref.read(authNotifierProvider.notifier).signInWithGoogle();
  }

  Widget _buildConfirmationScreen(PulpitColors colors) {
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: colors.accent.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.mark_email_unread_rounded,
                  size: 56,
                  color: colors.accent,
                ),
              ),
              const SizedBox(height: 32),
              Text(
                'Check your email',
                style: PulpitType.headline(colors, size: 32),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Text(
                'We sent a confirmation link to\n${_emailController.text.trim()}\n\nClick the link to activate your account, then come back to sign in.',
                style: PulpitFonts.inter(
                  fontSize: 15,
                  color: colors.textSecondary,
                  height: 1.6,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 40),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    setState(() {
                      _emailConfirmationSent = false;
                      _isSignUp = false;
                      _errorMessage = null;
                    });
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.isDark
                        ? const Color(0xFFF1EBDF)
                        : colors.textPrimary,
                    foregroundColor: colors.isDark
                        ? const Color(0xFF17130C)
                        : colors.background,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                  child: Text(
                    'Go to Sign In',
                    style: PulpitFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () async {
                  HapticFeedback.lightImpact();
                  await ref
                      .read(authNotifierProvider.notifier)
                      .signUpWithEmail(
                        _emailController.text.trim(),
                        _passwordController.text.trim(),
                        _nameController.text.trim(),
                      );
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Confirmation email resent',
                        style: PulpitFonts.inter(color: colors.background),
                      ),
                      backgroundColor: colors.accent,
                      behavior: SnackBarBehavior.floating,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  );
                },
                child: Text(
                  'Resend confirmation email',
                  style: PulpitFonts.inter(
                    fontSize: 14,
                    color: colors.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showForgotPassword(PulpitColors colors) {
    final resetEmailCtrl = TextEditingController(
      text: _emailController.text.trim(),
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(28),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 36),
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              // Same overflow class as the "New Sermon" sheet: autofocus
              // below opens the keyboard immediately, and on a small
              // device this content doesn't reliably fit in what's left.
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Handle
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 20),
                      decoration: BoxDecoration(
                        color: colors.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Text(
                    'Reset Password',
                    style: PulpitType.headline(colors, size: 28),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    "Enter your email and we'll send you a reset link.",
                    style: PulpitFonts.inter(
                      fontSize: 14,
                      color: colors.textSecondary,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (_resetSent)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: colors.success.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: colors.success.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.check_circle_rounded,
                            color: colors.success,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Reset link sent! Check your inbox.',
                              style: PulpitFonts.inter(
                                fontSize: 14,
                                color: colors.success,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    TextField(
                      controller: resetEmailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      autofocus: true,
                      style: PulpitFonts.inter(
                        fontSize: 15,
                        color: colors.textPrimary,
                      ),
                      decoration: InputDecoration(
                        hintText: 'your@email.com',
                        prefixIcon: Icon(
                          Icons.email_outlined,
                          size: 18,
                          color: colors.accent,
                        ),
                        hintStyle: PulpitFonts.inter(
                          fontSize: 14,
                          color: colors.textSecondary.withValues(alpha: 0.5),
                        ),
                        filled: true,
                        fillColor: colors.card,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: colors.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: colors.border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                            color: colors.accent,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: () async {
                          final email = resetEmailCtrl.text.trim();
                          if (email.isEmpty) return;
                          HapticFeedback.mediumImpact();
                          try {
                            await Supabase.instance.client.auth
                                .resetPasswordForEmail(email);
                            setSheet(() {});
                            setState(() => _resetSent = true);
                          } catch (e) {
                            // Still show success — don't reveal if email exists
                            setSheet(() {});
                            setState(() => _resetSent = true);
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colors.isDark
                              ? const Color(0xFFF1EBDF)
                              : colors.textPrimary,
                          foregroundColor: colors.isDark
                              ? const Color(0xFF17130C)
                              : colors.background,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 0,
                        ),
                        child: Text(
                          'Send Reset Link',
                          style: PulpitFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    ).whenComplete(() => setState(() => _resetSent = false));
  }

  String _parseError(Object error) {
    // Prefer the Supabase exception's own message — much more useful than
    // the previous generic fallback for debugging on-device.
    final msg = switch (error) {
      AuthException e => e.message,
      _ => error.toString(),
    };

    if (msg.contains('Invalid login credentials')) {
      return 'Incorrect email or password';
    } else if (msg.contains('User already registered')) {
      return 'An account with this email already exists';
    } else if (msg.contains('Email not confirmed')) {
      return 'Please check your email to confirm your account';
    } else if (msg.toLowerCase().contains('network') ||
        msg.contains('SocketException') ||
        msg.contains('Failed host lookup')) {
      return 'No internet connection';
    } else if (msg.contains('Password should be')) {
      // Supabase password-policy error, e.g. "Password should be at least 6
      // characters" — pass it straight through.
      return msg;
    }
    // Show the actual error rather than a generic toast so we can debug.
    return msg.isEmpty ? 'Sign-in failed. Please try again.' : msg;
  }
}
