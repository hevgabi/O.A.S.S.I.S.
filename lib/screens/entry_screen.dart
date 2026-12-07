import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../widgets/fox.dart';
import '../widgets/oasis_header.dart';

import '../app_routes.dart';
import '../models/app_user.dart';
import '../services/auth_service.dart';

class EntryScreen extends StatefulWidget {
  const EntryScreen({super.key});

  @override
  State<EntryScreen> createState() => _EntryScreenState();
}

class _EntryScreenState extends State<EntryScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _passwordFocus = FocusNode();
  FoxMood _foxMood = FoxMood.wave;
  String? _loginError;
  bool _isSigningIn = false;
  bool _hidePassword = true;
  String? _emailError;
  String? _passwordError;

  static final RegExp _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void initState() {
    super.initState();
    _passwordFocus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_isSigningIn) return;

    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final emailError = email.isEmpty
        ? 'Enter your email address.'
        : !_emailPattern.hasMatch(email)
        ? 'Enter a valid email, like name@mail.com.'
        : null;
    final passwordError = password.isEmpty ? 'Enter your password.' : null;
    if (emailError != null || passwordError != null) {
      setState(() {
        _emailError = emailError;
        _passwordError = passwordError;
        _loginError = null;
      });
      return;
    }

    setState(() {
      _isSigningIn = true;
      _emailError = null;
      _passwordError = null;
      _loginError = null;
    });

    final result = await AuthService.instance.signIn(
      email: _emailController.text,
      password: _passwordController.text,
    );

    if (!mounted) return;

    final user = result.user;
    if (!result.isSuccess || user == null) {
      if (result.failure == AuthFailure.accountNotActivated) {
        await Navigator.of(context).pushNamed(
          AppRoutes.activateAccount,
          arguments: result.email ?? _emailController.text.trim(),
        );
        if (!mounted) return;
      }
      setState(() {
        _isSigningIn = false;
        _loginError = _messageFor(result.failure);
        _foxMood = FoxMood.sorry;
      });
      return;
    }

    final destination = user.role == AppUserRole.admin
        ? AppRoutes.knowledgeBase
        : AppRoutes.studentChat;

    Navigator.of(
      context,
    ).pushNamedAndRemoveUntil(destination, (route) => false);
  }

  String _messageFor(AuthFailure? failure) => switch (failure) {
    AuthFailure.accountNotActivated =>
      'Activate your account first with the code from the admin.',
    AuthFailure.accountDisabled =>
      'This account is disabled. Contact an administrator for help.',
    AuthFailure.invalidActivationCode =>
      'That activation code is not valid. Try again or contact support.',
    AuthFailure.network =>
      'We could not reach the service. Check your connection and try again.',
    AuthFailure.backend =>
      'The service is unavailable. Please try again later.',
    AuthFailure.signedOut => 'Your session ended. Please sign in again.',
    _ => 'Incorrect email or password.',
  };

  void _continueAsVisitor() {
    AuthService.instance.signOut();
    Navigator.of(context).pushNamed(AppRoutes.visitorChat);
  }

  void _showForgotPassword() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Forgot your password?'),
        content: const Text(
          'Ask the admin for a reset code. Then enter your email and the code, '
          'and choose a new password.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              Navigator.of(context).pushNamed(
                AppRoutes.activateAccount,
                arguments: _emailController.text.trim(),
              );
            },
            child: const Text('I have a code'),
          ),
        ],
      ),
    );
  }

  void _clearErrors() {
    if (_emailError != null || _passwordError != null || _loginError != null) {
      setState(() {
        _emailError = null;
        _passwordError = null;
        _loginError = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // The fox takes the height that the fields do not need.
            final height = constraints.maxHeight;
            final foxSize = (height - 630).clamp(130.0, 280.0);
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      constraints: const BoxConstraints(maxWidth: 440),
                      padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
                      child: _form(foxSize),
                    ),
                    OasisScene(
                      height: (height - 600 - foxSize).clamp(100, 300),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// The fox thinks while signing in, and does not look at the password.
  FoxMood get _currentFoxMood {
    if (_isSigningIn) return FoxMood.think;
    if (_foxMood != FoxMood.sorry && _passwordFocus.hasFocus) {
      return FoxMood.eyesClosed;
    }
    return _foxMood;
  }

  Widget _form(double foxSize) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Center(
        child: Fox(
          size: foxSize,
          mood: _currentFoxMood,
          onMoodDone: () => setState(() => _foxMood = FoxMood.idle),
        ),
      ),
      const SizedBox(height: 8),
      const Center(child: OasisLogo(height: 44)),
      const SizedBox(height: 6),
      const Text(
        'Your campus companion',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 14, color: AppColors.inkMuted),
      ),
      const SizedBox(height: 20),
      _label('Email'),
      Semantics(
        label: 'Email address',
        textField: true,
        child: TextField(
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          onChanged: (_) => _clearErrors(),
          decoration: _fieldDecoration(
            Icons.mail_outline_rounded,
            hint: 'Enter your email',
            errorText: _emailError,
          ),
        ),
      ),
      const SizedBox(height: 14),
      _label('Password'),
      Semantics(
        label: 'Password',
        textField: true,
        child: TextField(
          controller: _passwordController,
          focusNode: _passwordFocus,
          obscureText: _hidePassword,
          textInputAction: TextInputAction.done,
          onChanged: (_) => _clearErrors(),
          onSubmitted: (_) => _signIn(),
          decoration: _fieldDecoration(
            Icons.lock_outline_rounded,
            hint: 'Enter your password',
            errorText: _passwordError,
            suffixIcon: IconButton(
              tooltip: _hidePassword ? 'Show password' : 'Hide password',
              icon: Icon(
                _hidePassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              onPressed: () => setState(() => _hidePassword = !_hidePassword),
            ),
          ),
        ),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton(
          onPressed: _showForgotPassword,
          child: const Text('Forgot password?'),
        ),
      ),
      const SizedBox(height: 4),
      ElevatedButton(
        onPressed: _isSigningIn ? null : _signIn,
        child: Text(_isSigningIn ? 'Signing in...' : 'Sign in'),
      ),
      if (_loginError != null) ...[
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: Text(
            _loginError!,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.error,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
      const SizedBox(height: 16),
      OutlinedButton(
        onPressed: _continueAsVisitor,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.earthDeep,
          backgroundColor: AppColors.sandSoft,
        ),
        child: const Text('Continue as visitor'),
      ),
      const SizedBox(height: 4),
      TextButton(
        onPressed: _isSigningIn
            ? null
            : () => Navigator.of(context).pushNamed(
                AppRoutes.activateAccount,
                arguments: _emailController.text.trim(),
              ),
        child: const Text(
          'New student? Activate account',
          textAlign: TextAlign.center,
        ),
      ),
    ],
  );

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    ),
  );

  InputDecoration _fieldDecoration(
    IconData icon, {
    required String hint,
    String? errorText,
    Widget? suffixIcon,
  }) => InputDecoration(
    hintText: hint,
    errorText: errorText,
    errorMaxLines: 2,
    prefixIcon: Padding(
      padding: const EdgeInsets.only(left: 18, right: 12),
      child: Icon(icon, size: 22, color: AppColors.earth),
    ),
    suffixIcon: suffixIcon == null
        ? null
        : Padding(padding: const EdgeInsets.only(right: 6), child: suffixIcon),
  );
}
