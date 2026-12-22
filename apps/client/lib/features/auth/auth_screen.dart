import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/auth/auth_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// One sign-in screen for customer phone OTP and employee password login.
final class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    required this.authService,
    required this.onAuthenticated,
  });

  final AuthService authService;
  final ValueChanged<StoredSessionToken> onAuthenticated;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

enum _AuthMode { customer, employee }

final class _AuthScreenState extends State<AuthScreen> {
  final _phoneController = TextEditingController();
  final _codeController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  _AuthMode _mode = _AuthMode.customer;
  int? _challengeId;
  bool _isBusy = false;
  String? _errorMessage;
  String? _infoMessage;

  @override
  void dispose() {
    _phoneController.dispose();
    _codeController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: ListView(
              padding: const EdgeInsets.all(24),
              shrinkWrap: true,
              children: [
                Text(
                  l10n.authTitle,
                  style: Theme.of(context).textTheme.headlineMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                SegmentedButton<_AuthMode>(
                  segments: [
                    ButtonSegment(
                      value: _AuthMode.customer,
                      label: Text(l10n.authCustomer),
                    ),
                    ButtonSegment(
                      value: _AuthMode.employee,
                      label: Text(l10n.authEmployee),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: _isBusy
                      ? null
                      : (selection) {
                          setState(() {
                            _mode = selection.single;
                            _challengeId = null;
                            _codeController.clear();
                            _errorMessage = null;
                            _infoMessage = null;
                          });
                        },
                ),
                const SizedBox(height: 20),
                if (_mode == _AuthMode.customer)
                  _buildCustomerForm(l10n)
                else
                  _buildEmployeeForm(l10n),
                if (_errorMessage != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _errorMessage!,
                    key: const Key('auth-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                if (_infoMessage != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _infoMessage!,
                    key: const Key('auth-info'),
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCustomerForm(AppLocalizations l10n) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        key: const Key('auth-phone-number'),
        controller: _phoneController,
        enabled: !_isBusy && _challengeId == null,
        keyboardType: TextInputType.phone,
        textDirection: TextDirection.ltr,
        decoration: InputDecoration(labelText: l10n.authPhoneNumber),
      ),
      if (_challengeId == null) ...[
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('auth-request-otp'),
          onPressed: _isBusy ? null : _requestOtp,
          child: Text(l10n.authSendCode),
        ),
      ] else ...[
        const SizedBox(height: 16),
        TextField(
          key: const Key('auth-code'),
          controller: _codeController,
          enabled: !_isBusy,
          keyboardType: TextInputType.number,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(labelText: l10n.authVerificationCode),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('auth-verify-otp'),
          onPressed: _isBusy ? null : _verifyOtp,
          child: Text(l10n.authVerify),
        ),
        TextButton(
          onPressed: _isBusy
              ? null
              : () => setState(() {
                  _challengeId = null;
                  _codeController.clear();
                  _errorMessage = null;
                  _infoMessage = null;
                }),
          child: Text(l10n.authUseAnotherNumber),
        ),
      ],
    ],
  );

  Widget _buildEmployeeForm(AppLocalizations l10n) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        key: const Key('auth-username'),
        controller: _usernameController,
        enabled: !_isBusy,
        autocorrect: false,
        decoration: InputDecoration(labelText: l10n.authUsername),
      ),
      const SizedBox(height: 16),
      TextField(
        key: const Key('auth-password'),
        controller: _passwordController,
        enabled: !_isBusy,
        obscureText: true,
        decoration: InputDecoration(labelText: l10n.authPassword),
      ),
      const SizedBox(height: 16),
      FilledButton(
        key: const Key('auth-employee-login'),
        onPressed: _isBusy ? null : _loginEmployee,
        child: Text(l10n.authEmployeeSignIn),
      ),
    ],
  );

  Future<void> _requestOtp() async {
    final phoneNumber = _phoneController.text.trim();
    if (phoneNumber.isEmpty) {
      _showError((l10n) => l10n.authEnterPhone);
      return;
    }
    await _run(() async {
      final challenge = await widget.authService.requestCustomerOtp(
        phoneNumber,
      );
      if (!mounted) return;
      setState(() {
        _challengeId = challenge.challengeId;
        _infoMessage = AppLocalizations.of(context)!.authOtpChallengeReady;
      });
    });
  }

  Future<void> _verifyOtp() async {
    final challengeId = _challengeId;
    final code = _codeController.text.trim();
    if (challengeId == null || code.isEmpty) {
      _showError((l10n) => l10n.authEnterCode);
      return;
    }
    await _run(() async {
      final session = await widget.authService.verifyCustomerOtp(
        challengeId: challengeId,
        code: code,
      );
      if (mounted) widget.onAuthenticated(session);
    });
  }

  Future<void> _loginEmployee() async {
    final username = _usernameController.text.trim();
    final password = _passwordController.text;
    if (username.isEmpty || password.isEmpty) {
      _showError((l10n) => l10n.authEnterEmployeeCredentials);
      return;
    }
    await _run(() async {
      final session = await widget.authService.loginEmployee(
        username: username,
        password: password,
      );
      if (mounted) widget.onAuthenticated(session);
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _isBusy = true;
      _errorMessage = null;
      _infoMessage = null;
    });
    try {
      await action();
    } on ApiClientException {
      _showError((l10n) => l10n.authSignInFailed);
    } on ApiProtocolException {
      _showError((l10n) => l10n.authInvalidResponse);
    } on Object {
      _showError((l10n) => l10n.authServiceUnavailable);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _showError(String Function(AppLocalizations) message) {
    if (!mounted) return;
    setState(() {
      _errorMessage = message(AppLocalizations.of(context)!);
      _infoMessage = null;
    });
  }
}
