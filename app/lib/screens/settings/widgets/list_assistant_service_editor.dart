import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/list_assistant.dart';
import '../../../models/list_assistant_services.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import 'integration_fields.dart';
import 'settings_ui.dart';

/// Le réglage d'un service de l'assistant : sa clé, son modèle, et le test
/// qui dit si le service répond (ADR
/// 2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services).
///
/// Chaque service garde sa clé : régler celui-ci ne touche à aucun autre.
/// « Enregistrer » teste d'abord, parce que c'est le service qui dit quels
/// modèles il sert ; une clé qu'il refuse reste dans le champ, à corriger.
/// Un échec qui ne tient pas aux réglages (modèle trop lent, panne, quota)
/// n'empêche plus l'enregistrement : le serveur le dit par
/// [ListAssistantTest.saveable] (ADR
/// 2026-12-17-fytroz-l-assistant-dit-la-vraie-cause).
class ListAssistantServiceEditor extends StatefulWidget {
  const ListAssistantServiceEditor({
    super.key,
    required this.service,
    required this.busy,
    required this.onTest,
    required this.onListModels,
    required this.onSave,
    required this.onClearKey,
  });

  final ListAssistantService service;

  /// Vrai pendant qu'un autre réglage de la carte s'enregistre.
  final bool busy;

  /// Interroge le service avec la clé du champ, ou celle du serveur quand il
  /// est vide. Null quand le test n'a pas pu se faire (déjà dit à l'écran).
  final Future<ListAssistantTest?> Function(String apiKey, String model) onTest;

  /// Les modèles que le service sert à la clé enregistrée, lus sans demande
  /// au modèle. Null quand la liste n'a pas pu se lire.
  final Future<ListAssistantTest?> Function() onListModels;

  /// Enregistre la clé (null : celle du serveur reste) et le modèle retenu.
  final Future<bool> Function(String? apiKey, String model) onSave;
  final Future<void> Function() onClearKey;

  @override
  State<ListAssistantServiceEditor> createState() =>
      _ListAssistantServiceEditorState();
}

class _ListAssistantServiceEditorState
    extends State<ListAssistantServiceEditor> {
  final _key = TextEditingController();

  /// Le texte du menu des modèles : un nom tapé à la main compte autant
  /// qu'un modèle choisi dans la liste. Avant, seul un choix dans la liste
  /// changeait le modèle, et un nom tapé partait au test sous l'ancien.
  late final _modelText = TextEditingController(text: widget.service.model);

  late String _model = widget.service.model;
  late List<String> _models = [
    if (widget.service.model.isNotEmpty) widget.service.model,
  ];
  ListAssistantTest? _result;
  bool _testing = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // Le menu propose d'emblée tous les modèles du service, pas seulement
    // celui enregistré : changer un modèle saturé ne demande pas de test.
    if (!widget.service.provider.keyless && widget.service.apiKeySet) {
      _loadModels();
    }
  }

  Future<void> _loadModels() async {
    final result = await widget.onListModels();
    if (!mounted || result == null || !result.ok || result.models.isEmpty) {
      return;
    }
    setState(() => _models = [
          ...result.models,
          if (_model.isNotEmpty && !result.models.contains(_model)) _model,
        ]);
  }

  @override
  void didUpdateWidget(ListAssistantServiceEditor old) {
    super.didUpdateWidget(old);
    final model = widget.service.model;
    if (model != old.service.model && model.isNotEmpty) {
      _setModel(model);
      if (!_models.contains(model)) _models = [model, ..._models];
    }
  }

  @override
  void dispose() {
    _key.dispose();
    _modelText.dispose();
    super.dispose();
  }

  void _setModel(String model) {
    _model = model;
    if (_modelText.text != model) _modelText.text = model;
  }

  /// Le modèle à tester ou enregistrer : celui tapé, sinon celui choisi.
  String get _chosenModel {
    final typed = _modelText.text.trim();
    return typed.isNotEmpty ? typed : _model;
  }

  Future<ListAssistantTest?> _test() async {
    setState(() {
      _testing = true;
      _result = null;
    });
    final result = await widget.onTest(_key.text.trim(), _chosenModel);
    if (!mounted) return result;
    setState(() {
      _testing = false;
      if (result == null) return;
      _result = result;
      if (result.models.isNotEmpty) _models = result.models;
      if (result.model.isNotEmpty) _setModel(result.model);
    });
    return result;
  }

  Future<void> _save() async {
    final result = await _test();
    if (result == null || !(result.ok || result.saveable) || !mounted) return;
    setState(() => _saving = true);
    final key = _key.text.trim();
    final saved = await widget.onSave(key.isEmpty ? null : key, _chosenModel);
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (saved) _key.clear();
    });
  }

  Future<void> _clearKey() async {
    await widget.onClearKey();
    if (mounted) setState(() => _result = null);
  }

  String _note(ListAssistantProvider provider) => switch (provider) {
        ListAssistantProvider.pollinations => tr('Sans clé ni compte : rien '
            'à régler. Service communautaire, sans garantie : une réponse '
            'toutes les 45 secondes et 100 par jour pour tout le serveur, 70 '
            'titres au plus par proposition. Un service avec clé n’a pas ces '
            'limites.'),
        ListAssistantProvider.groq => tr('Gratuit, sans carte bancaire, avec '
            'un quota par jour. Le plus simple à régler.'),
        ListAssistantProvider.gemini => tr('Palier gratuit de Google. Dans '
            'l’Espace économique européen, en Suisse et au Royaume-Uni, ses '
            'conditions réservent aux offres payantes une app ouverte à '
            'd’autres personnes.'),
        ListAssistantProvider.openRouter => tr('Passe par les modèles '
            'gratuits d’OpenRouter, avec un quota par jour.'),
      };

  String _resultText(ListAssistantTest result) {
    if (result.message.isNotEmpty) return result.message;
    return switch (result.reason) {
      ListAssistantTestReason.ok => tr('Le service répond avec cette clé.'),
      ListAssistantTestReason.noKey => tr('Collez d’abord une clé à tester.'),
      ListAssistantTestReason.invalidKey => tr('Le service refuse cette clé.'),
      ListAssistantTestReason.quota =>
        tr('Le quota de cette clé est épuisé pour le moment.'),
      ListAssistantTestReason.noModel =>
        tr('Le service ne propose aucun modèle utilisable avec cette clé.'),
      ListAssistantTestReason.unreachable =>
        tr('Le serveur n’arrive pas à joindre le service.'),
      ListAssistantTestReason.needsKey =>
        tr('Ce service ne répond plus sans clé.'),
      ListAssistantTestReason.timeout =>
        tr('Le modèle n’a pas répondu à temps. Choisissez-en un plus rapide.'),
      ListAssistantTestReason.down =>
        tr('Le service est en panne ou surchargé. Réessayez plus tard.'),
      ListAssistantTestReason.rejected =>
        tr('Le service refuse la demande de test.'),
      ListAssistantTestReason.badAnswer =>
        tr('Le service répond, mais sa réponse est illisible.'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.service;
    final provider = service.provider;
    final keysPage = provider.keysPage;
    final result = _result;
    final working = widget.busy || _testing || _saving;
    const note = TextStyle(
      fontSize: AppType.subhead,
      height: 1.4,
      color: AppColors.textSecondary,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_note(provider), style: note),
        if (keysPage != null) ...[
          const SizedBox(height: 6),
          SelectableText(tr('Créer une clé : {0}', [keysPage]), style: note),
          const SizedBox(height: 14),
          IntegrationKeyField(
            controller: _key,
            label: tr('Clé d’API'),
            configured: service.apiKeySet,
            hint: service.apiKeyHint,
          ),
        ],
        if (_models.isNotEmpty) ...[
          const SizedBox(height: 12),
          DropdownMenu<String>(
            key: ValueKey('${provider.wire}:${_models.length}'),
            controller: _modelText,
            initialSelection: _models.contains(_model) ? _model : null,
            label: Text(tr('Modèle')),
            leadingIcon: const Icon(Icons.memory_rounded),
            expandedInsets: EdgeInsets.zero,
            onSelected: (value) {
              if (value != null) setState(() => _setModel(value));
            },
            dropdownMenuEntries: [
              for (final model in _models)
                DropdownMenuEntry(value: model, label: model),
            ],
          ),
        ],
        const SizedBox(height: 14),
        if (result != null)
          SettingsBanner(
            _resultText(result),
            tone: result.ok ? BannerTone.success : BannerTone.error,
          ),
        if (provider.keyless)
          // Ni clé ni modèle à enregistrer : seule sa réponse se teste, et le
          // service compte chaque test comme une demande.
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton(
              onPressed: working ? null : _test,
              child: Text(_testing ? tr('Test…') : tr('Tester')),
            ),
          )
        else
          IntegrationActions(
            saving: working,
            testing: _testing,
            onTest: _test,
            onSave: _save,
            onClear: service.apiKeySet ? _clearKey : null,
          ),
      ],
    );
  }
}
