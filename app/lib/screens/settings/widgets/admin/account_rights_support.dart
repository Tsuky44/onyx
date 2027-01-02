import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../services/api_client.dart';

/// Dit à [builder] si le serveur a un profil par défaut et change plusieurs
/// comptes d'un coup. Non tant qu'il n'a pas répondu : une commande qui apparaît
/// vaut mieux qu'une commande qui échoue.
class AccountRightsSupport extends StatefulWidget {
  const AccountRightsSupport({super.key, required this.builder});

  final Widget Function(BuildContext context, bool supported) builder;

  @override
  State<AccountRightsSupport> createState() => _AccountRightsSupportState();
}

class _AccountRightsSupportState extends State<AccountRightsSupport> {
  bool _supported = false;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  Future<void> _ask() async {
    try {
      final supported = await context.read<ApiClient>().supportsAccountRights();
      if (mounted && supported) setState(() => _supported = true);
    } catch (e) {
      // La liste des comptes, chargée à côté, dit déjà que le serveur ne répond
      // pas.
      debugPrint('Account rights support: $e');
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _supported);
}
