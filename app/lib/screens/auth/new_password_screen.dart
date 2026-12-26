import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../models/otp.dart';
import '../../models/password_reset.dart';
import '../../models/server_account.dart';
import '../../providers/auth_error_text.dart';
import '../../providers/auth_provider.dart';
import '../../services/api_client.dart';
import '../../services/notices/notices.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_type.dart';
import '../../tv/tv_deferred_keyboard.dart';
import '../../widgets/global/otp_code_dialog.dart';
import '../../widgets/global/overlay_back_button.dart';
import 'login_password_field.dart';

/// Choisir un nouveau mot de passe, sans session : l'administrateur en a ouvert
/// le droit pour trente minutes (ADR
/// 2026-12-26-fytroz-un-administrateur-relance-un-mot-de-passe).
///
/// S'ouvre d'une notification ou d'un lien. Le mot de passe posé, l'app se
/// connecte avec, comme si la personne venait de le taper : un compte protégé
/// par un code le demande encore.
class NewPasswordScreen extends StatefulWidget {
  const NewPasswordScreen({super.key, required this.link});

  final PasswordResetLink link;

  @override
  State<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends State<NewPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _focus = FocusNode();
  final _keyboard = GlobalKey<TvDeferredKeyboardState>();

  /// Le compte à reprendre ; null tant que le serveur ne l'a pas dit.
  String? _username;
  bool _busy = true;
  String? _error;

  /// Le lien ne vaut plus : il n'y a rien à réessayer.
  bool _dead = false;

  String get _server =>
      ServerAccount(id: '', url: widget.link.serverUrl, username: '')
          .prettyHost;

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void dispose() {
    _password.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _fail(Object error) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _dead = error is DioException && error.response?.statusCode == 410;
      _error = authErrorText(error);
    });
  }

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final username =
          await context.read<ApiClient>().checkPasswordReset(widget.link);
      if (!mounted) return;
      setState(() {
        _username = username;
        _busy = false;
      });
    } on Object catch (error) {
      _fail(error);
    }
  }

  Future<void> _submit() async {
    final username = _username;
    if (_busy || username == null || !_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context
          .read<ApiClient>()
          .completePasswordReset(widget.link, _password.text);
    } on Object catch (error) {
      _fail(error);
      return;
    }
    // À partir d'ici le mot de passe est changé : quoi qu'il arrive à la
    // connexion, le lien a servi et cet écran n'a plus rien à offrir.
    var signedIn = false;
    if (mounted) {
      try {
        signedIn = await _signIn(username);
      } on Object catch (error) {
        debugPrint('NewPasswordScreen: connexion impossible ($error)');
      }
    }
    Notices.confirm(signedIn
        ? tr('Mot de passe enregistré. Vous êtes connecté.')
        : tr('Mot de passe enregistré. Connectez-vous avec.'));
    if (mounted) Navigator.of(context).pop();
  }

  Future<bool> _signIn(String username) async {
    final auth = context.read<AuthProvider>();
    ServerAccount? account;
    try {
      account = await auth.addServerWithPassword(
        serverUrl: widget.link.serverUrl,
        username: username,
        password: _password.text,
      );
    } on OtpRequired catch (required) {
      if (!mounted) return false;
      final api = context.read<ApiClient>();
      final result = await showOtpLoginDialog(
        context,
        challenge: required.challenge,
        verify: (code) => api.verifyLoginOtp(required.challenge, code),
      );
      if (result == null) return false;
      account = await auth.adoptOtpSession(result);
    }
    // Un autre compte était à l'écran : c'est celui-ci qu'on vient reprendre.
    return auth.switchServer(account.id);
  }

  @override
  Widget build(BuildContext context) {
    final username = _username;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 56, 24, 32),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Icon(AppIcons.password,
                            size: 44, color: AppColors.textSecondary),
                        const SizedBox(height: 20),
                        Text(
                          tr('Nouveau mot de passe'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: AppType.title1,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        // Le serveur se lit : un lien collé dit où part ce
                        // qu'on tape.
                        Text(
                          username == null
                              ? _server
                              : tr('Pour le compte {0}, sur {1}.',
                                  [username, _server]),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: AppType.body,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 28),
                        if (username != null && !_dead) ...[
                          LoginPasswordField(
                            keyboardKey: _keyboard,
                            controller: _password,
                            focusNode: _focus,
                            onSubmit: _submit,
                            creatingAccount: true,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            tr('Vos autres appareils seront déconnectés.'),
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: AppType.footnote,
                            ),
                          ),
                        ],
                        if (_error != null) ...[
                          const SizedBox(height: 14),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: AppColors.error,
                              fontSize: AppType.subhead,
                            ),
                          ),
                        ],
                        const SizedBox(height: 24),
                        SizedBox(height: 48, child: _button(username)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const Positioned(top: 0, left: 0, child: OverlayBackButton()),
          ],
        ),
      ),
    );
  }

  Widget _button(String? username) {
    if (_dead) {
      return FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(tr('Fermer')),
      );
    }
    return FilledButton(
      onPressed: _busy ? null : (username == null ? _check : _submit),
      child: _busy
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(username == null
              ? tr('Réessayer')
              : tr('Enregistrer et me connecter')),
    );
  }
}
