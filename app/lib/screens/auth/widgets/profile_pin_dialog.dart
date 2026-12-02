import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/server_account.dart';
import '../../../services/api_client.dart';
import '../../../widgets/global/onyx_dialog.dart';
import 'profile_pin_pad.dart';

/// Demande le code du profil de [account] et le fait vérifier par son
/// serveur. Vrai quand il est bon ; faux si on renonce.
///
/// Le code n'est pas un mot de passe : le jeton de chaque profil est déjà sur
/// l'appareil. Il garde un enfant hors du profil d'un parent sur la télévision
/// du salon (ADR 2026-12-02-tsuky-mon-compte-et-son-profil), et c'est le
/// serveur qui le vérifie et compte les essais.
Future<bool> askProfilePin(BuildContext context, ServerAccount account) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _ProfilePinDialog(account: account),
  );
  return ok ?? false;
}

class _ProfilePinDialog extends StatefulWidget {
  const _ProfilePinDialog({required this.account});
  final ServerAccount account;

  @override
  State<_ProfilePinDialog> createState() => _ProfilePinDialogState();
}

class _ProfilePinDialogState extends State<_ProfilePinDialog> {
  String? _error;
  bool _busy = false;

  Future<void> _verify(String pin) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = context.read<ApiClient>();
    String? error;
    try {
      if (await api.verifyProfilePin(widget.account, pin)) {
        if (mounted) Navigator.of(context).pop(true);
        return;
      }
      error = tr('Code incorrect.');
    } on DioException catch (e) {
      error = e.response?.statusCode == 429
          ? tr('Trop d’essais. Réessayez dans un moment.')
          : tr('Serveur injoignable : le code ne peut pas être vérifié.');
    } on StateError catch (e) {
      // Le jeton de ce profil n'est plus sur l'appareil : le dire tel quel.
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    return OnyxDialog(
      icon: Icons.lock_outline_rounded,
      title: tr('Code de {0}', [widget.account.username]),
      message: tr('Ce profil est protégé par un code à 4 chiffres.'),
      width: 360,
      content: Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Center(
          child: ProfilePinPad(
            onComplete: _verify,
            error: _error,
            busy: _busy,
          ),
        ),
      ),
      actions: [
        OnyxDialogAction(
          label: tr('Annuler'),
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ],
    );
  }
}

/// Fait choisir un nouveau code de profil, tapé deux fois. Rend le code, ou
/// null si on renonce.
Future<String?> askNewProfilePin(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (_) => const _NewPinDialog(),
  );
}

class _NewPinDialog extends StatefulWidget {
  const _NewPinDialog();

  @override
  State<_NewPinDialog> createState() => _NewPinDialogState();
}

class _NewPinDialogState extends State<_NewPinDialog> {
  String? _first;
  String? _error;

  void _entered(String pin) {
    final first = _first;
    if (first == null) {
      setState(() {
        _first = pin;
        _error = null;
      });
    } else if (first == pin) {
      Navigator.of(context).pop(pin);
    } else {
      setState(() {
        _first = null;
        _error = tr('Les deux codes diffèrent. Recommencez.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final confirming = _first != null;
    return OnyxDialog(
      icon: Icons.lock_outline_rounded,
      title: confirming ? tr('Confirmez le code') : tr('Choisissez un code'),
      message: confirming
          ? tr('Tapez le même code une deuxième fois.')
          : tr('4 chiffres, demandés avant d’ouvrir ce profil.'),
      width: 360,
      content: Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Center(
          child: ProfilePinPad(
            // Un pavé neuf pour la confirmation : il repart de zéro.
            key: ValueKey(confirming),
            onComplete: _entered,
            error: _error,
          ),
        ),
      ),
      actions: [
        OnyxDialogAction(
          label: tr('Annuler'),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
