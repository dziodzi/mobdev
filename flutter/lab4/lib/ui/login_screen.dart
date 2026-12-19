import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models/api_error.dart';
import '../l10n/app_localizations.dart';
import '../state/session.dart';

/// Экран входа: логин, скрытый пароль, кнопка с индикатором загрузки,
/// понятные сообщения об ошибках.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.showExpired = false});

  /// Сообщить, что сессия истекла (401 или токен больше не действует).
  final bool showExpired;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _usernameFocus = FocusNode();
  final _passwordFocus = FocusNode();
  bool _obscure = true;
  bool _loading = false;
  bool _expiredShown = false;
  ApiException? _error;
  bool _emptyError = false;

  @override
  void initState() {
    super.initState();
    _expiredShown = widget.showExpired;
  }

  @override
  void didUpdateWidget(covariant LoginScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.showExpired && !_expiredShown) {
      _expiredShown = true;
    }
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading) return;
    final username = _username.text.trim();
    final password = _password.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() {
        _emptyError = true;
        _error = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _emptyError = false;
    });
    final controller = ref.read(sessionControllerProvider.notifier);
    final error = await controller.login(username, password);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.loginTitle,
                      style: Theme.of(context).textTheme.headlineMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    if (widget.showExpired && _expiredShown)
                      _Banner(
                        text: l10n.sessionExpired,
                        color: Theme.of(context).colorScheme.errorContainer,
                        textColor: Theme.of(
                          context,
                        ).colorScheme.onErrorContainer,
                      ),
                    TextField(
                      controller: _username,
                      focusNode: _usernameFocus,
                      enabled: !_loading,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.username],
                      keyboardType: TextInputType.text,
                      decoration: InputDecoration(
                        labelText: l10n.loginUsernameLabel,
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.person_outline),
                      ),
                      onSubmitted: (_) => _passwordFocus.requestFocus(),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _password,
                      focusNode: _passwordFocus,
                      enabled: !_loading,
                      obscureText: _obscure,
                      enableSuggestions: false,
                      autocorrect: false,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.password],
                      decoration: InputDecoration(
                        labelText: l10n.loginPasswordLabel,
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          tooltip: _obscure
                              ? l10n.loginShowPassword
                              : l10n.loginHidePassword,
                          icon: Icon(
                            _obscure ? Icons.visibility : Icons.visibility_off,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      onSubmitted: (_) => _submit(),
                    ),
                    const SizedBox(height: 16),
                    if (_emptyError)
                      _Banner(
                        text: l10n.loginErrorEmpty,
                        color: Theme.of(context).colorScheme.errorContainer,
                        textColor: Theme.of(
                          context,
                        ).colorScheme.onErrorContainer,
                      ),
                    if (_error != null)
                      _Banner(
                        text: _errorText(l10n, _error!),
                        color: Theme.of(context).colorScheme.errorContainer,
                        textColor: Theme.of(
                          context,
                        ).colorScheme.onErrorContainer,
                      ),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: _loading ? null : _submit,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      child: _loading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(l10n.loginSubmit),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _errorText(AppLocalizations l10n, ApiException e) {
    return switch (e.kind) {
      ApiErrorKind.unauthorized ||
      ApiErrorKind.request => l10n.loginErrorInvalid,
      ApiErrorKind.network => l10n.loginErrorNetwork,
      ApiErrorKind.server || ApiErrorKind.indeterminate => l10n.loginErrorServer,
    };
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.color, required this.textColor});

  final String text;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(text, style: TextStyle(color: textColor)),
      ),
    );
  }
}
