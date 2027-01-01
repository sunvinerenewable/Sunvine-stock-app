import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/shared/widgets/sunvine_logo.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';

/// Redesigned enterprise sign-in screen for Sunvine Stock Scanner operators.
class OperatorSignInView extends StatefulWidget {
  const OperatorSignInView({
    super.key,
    required this.client,
    this.initialError,
  });

  final SupabaseClient client;
  final String? initialError;

  @override
  State<OperatorSignInView> createState() => _OperatorSignInViewState();
}

class _OperatorSignInViewState extends State<OperatorSignInView> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();

  bool _busy = false;
  bool _obscurePassword = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _error = widget.initialError;
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    final email = _email.text.trim();
    final password = _password.text;

    if (email.isEmpty || password.isEmpty) {
      setState(() => _error = 'Please enter both work email and password.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final res = await widget.client.auth.signInWithPassword(
        email: email,
        password: password,
      );
      final userId = res.user?.id;
      if (userId != null) {
        final profile = await widget.client
            .from('scanner_users')
            .select('role,active')
            .eq('id', userId)
            .maybeSingle();

        if (profile == null || profile['active'] != true) {
          await widget.client.auth.signOut();
          if (mounted) {
            setState(() => _error =
                'Your scanner account is deactivated. Contact your administrator.');
          }
          return;
        }
      }
    } on AuthException catch (e) {
      if (mounted) {
        final msg = e.message.toLowerCase();
        if (msg.contains('invalid login credentials')) {
          setState(() => _error = 'Invalid email or password.');
        } else if (msg.contains('banned')) {
          setState(() => _error =
              'Your scanner account is deactivated. Contact your administrator.');
        } else {
          setState(() => _error = e.message);
        }
      }
    } catch (_) {
      try {
        await widget.client.auth.signOut();
      } catch (_) {}
      if (mounted) {
        setState(() =>
            _error = 'Sign-in failed. Check your credentials and connection.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final brightness = Theme.of(context).brightness;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.systemOverlayStyle(brightness),
      child: Scaffold(
        backgroundColor: colors.bgGrouped,
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Brand Header Section
                    _buildBrandHeader(),
                    const SizedBox(height: 24),

                    // Form Container Card
                    _buildFormCard(),
                    const SizedBox(height: 20),

                    // Security & Support Footer
                    _buildFooter(),
                  ],
                ),
              ),
            ),
          ),
        ),
        ),
      ),
    );
  }

  Widget _buildBrandHeader() {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      children: [
        Container(
          width: 76,
          height: 76,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.bgCell,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: colors.separator, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primaryGreen.withValues(alpha: 0.12),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Center(
            child: SunvineLogo(height: 36, dark: isDark),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'SUNVINE RENEWABLE',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.6,
            color: colors.label,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Stock Intelligence & Scanner Terminal',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: colors.labelSecondary,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: colors.accentTint,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.accentBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.verified_user_outlined,
                size: 13,
                color: colors.accentText,
              ),
              const SizedBox(width: 5),
              Text(
                'Authorized Terminal Access',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: colors.accentText,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFormCard() {
    final colors = AppColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.bgCell,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.separator),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(24),
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Sign In',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: colors.label,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Enter your warehouse operator credentials',
              style: TextStyle(
                fontSize: 12.5,
                color: colors.labelSecondary,
              ),
            ),
            const SizedBox(height: 20),

            // Email Input Field
            TextField(
              controller: _email,
              focusNode: _emailFocus,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              onSubmitted: (_) => _passwordFocus.requestFocus(),
              decoration: InputDecoration(
                labelText: 'Work Email',
                hintText: 'operator@sunvine.in',
                hintStyle: TextStyle(
                  color: colors.labelSecondary.withValues(alpha: 0.7),
                  fontSize: 13,
                ),
                prefixIcon: Icon(
                  Icons.mail_outline_rounded,
                  size: 20,
                  color: colors.labelSecondary,
                ),
                suffixIcon: const ScannerKeyboardButton(),
                suffixIconConstraints: const BoxConstraints(),
                filled: true,
                fillColor: colors.bgSubtle,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: colors.separator),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: colors.separator),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(
                    color: AppTheme.primaryGreen,
                    width: 1.8,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Password Input Field
            TextField(
              controller: _password,
              focusNode: _passwordFocus,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              onSubmitted: (_) => _busy ? null : _signIn(),
              decoration: InputDecoration(
                labelText: 'Password',
                hintText: '••••••••',
                hintStyle: TextStyle(
                  color: colors.labelSecondary.withValues(alpha: 0.7),
                  fontSize: 13,
                ),
                prefixIcon: Icon(
                  Icons.lock_outline_rounded,
                  size: 20,
                  color: colors.labelSecondary,
                ),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        color: colors.labelSecondary,
                        size: 20,
                      ),
                      tooltip: _obscurePassword
                          ? 'Show password'
                          : 'Hide password',
                      onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword),
                    ),
                    const ScannerKeyboardButton(),
                  ],
                ),
                suffixIconConstraints: const BoxConstraints(),
                filled: true,
                fillColor: colors.bgSubtle,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: colors.separator),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: colors.separator),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(
                    color: AppTheme.primaryGreen,
                    width: 1.8,
                  ),
                ),
              ),
            ),

            // Error Display Box
            if (_error != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: colors.dangerTint,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.dangerBorder),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.error_outline_rounded,
                        color: colors.danger,
                        size: 16,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: colors.danger,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 22),

            // Sign In Action Button
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: _busy ? null : _signIn,
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.primaryGreen,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor:
                      AppTheme.primaryGreen.withValues(alpha: 0.6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                  elevation: 0,
                ),
                child: _busy
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      )
                    : const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            'Sign In to Terminal',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.2,
                            ),
                          ),
                          SizedBox(width: 8),
                          Icon(Icons.arrow_forward_rounded, size: 17),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFooter() {
    final colors = AppColors.of(context);
    return Column(
      children: [
        const SizedBox(height: 4),
        Text(
          'Need account access? Contact admin.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            color: colors.labelSecondary,
          ),
        ),
      ],
    );
  }
}
