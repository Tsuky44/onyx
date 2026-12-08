import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/list_assistant.dart';
import '../../../models/watch_list.dart';
import '../../../providers/watch_lists_provider.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../widgets/integration_fields.dart';
import '../widgets/settings_ui.dart';

/// L'assistant de liste, côté administrateur : l'allumer, choisir le service
/// qui lui répond et y coller sa clé, dire qui peut l'ouvrir et combien de
/// fois par jour (ADR 2026-12-07-fytroz-un-assistant-compose-une-liste).
/// Réservé à manage_settings.
///
/// Sans rien régler, le service est celui qui répond sans clé : il suffit
/// d'allumer l'assistant. Pour les autres, la clé n'est jamais renvoyée par le
/// serveur. « Enregistrer » la teste d'abord : c'est le service qui dit quels
/// modèles il sert, et le serveur en retient un. Une clé refusée n'est pas
/// enregistrée.
class ListAssistantPage extends StatefulWidget {
  const ListAssistantPage({super.key});

  /// Les bornes du serveur (`config/list_assistant.go`).
  static const minDailyLimit = 1;
  static const maxDailyLimit = 500;

  @override
  State<ListAssistantPage> createState() => _ListAssistantPageState();
}

class _ListAssistantPageState extends State<ListAssistantPage> {
  final _key = TextEditingController();

  ListAssistantSettings? _settings;

  /// Faux pour un serveur d'avant l'assistant : la page le dit et s'arrête.
  bool _supported = true;
  String? _error;

  ListAssistantProvider _provider = ListAssistantProvider.pollinations;
  String _model = '';
  List<String> _models = const [];
  ListAssistantTest? _result;
  List<WatchListMember> _people = const [];

  bool _saving = false;
  bool _testing = false;

  ApiClient get _api => context.read<ApiClient>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  void _apply(ServerSettings server) {
    final settings = server.listAssistant;
    _settings = settings;
    _provider = settings.provider;
    _model = settings.model;
    if (_model.isNotEmpty && !_models.contains(_model)) {
      _models = [_model, ..._models];
    }
    _key.clear();
  }

  Future<void> _load() async {
    try {
      final supported = await _api.supportsListAssistant();
      if (!supported) {
        if (mounted) setState(() => _supported = false);
        return;
      }
      final server = await _api.getServerSettings();
      var people = const <WatchListMember>[];
      try {
        people = await _api.getWatchListPeople();
      } catch (error) {
        // Sans la liste des comptes, « Personnes choisies » n'a personne à
        // proposer : le reste de la page se règle quand même.
        debugPrint('ListAssistantPage: comptes inconnus ($error)');
      }
      if (!mounted) return;
      setState(() {
        _apply(server);
        _people = people;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = settingsErrorText(
          e, tr('Impossible de charger les paramètres serveur.')));
    }
  }

  /// Enregistre un réglage qui ne touche ni au service ni à la clé : il part
  /// tout de suite, et la page suit ce que le serveur renvoie.
  Future<bool> _write(
      Future<ServerSettings> Function(ApiClient api) write) async {
    if (_saving) return false;
    setState(() => _saving = true);
    var saved = false;
    try {
      final updated = await write(_api);
      saved = true;
      if (mounted) {
        setState(() => _apply(updated));
        // Les listes de cet appareil n'attendent pas un redémarrage pour
        // montrer ou cacher le bouton « Assistant ».
        unawaited(context.read<WatchListsProvider?>()?.refreshAssistant());
      }
    } catch (e) {
      if (mounted) {
        showSettingsSnack(
            context, settingsErrorText(e, tr('Échec de l’enregistrement.')),
            error: true);
      }
    }
    if (mounted) setState(() => _saving = false);
    return saved;
  }

  /// Interroge le service avec la clé du champ, ou celle du serveur quand il
  /// est vide. Rend le résultat, déjà affiché ; null si le test n'a pas pu se
  /// faire.
  Future<ListAssistantTest?> _test() async {
    setState(() {
      _testing = true;
      _result = null;
    });
    ListAssistantTest? result;
    try {
      result = await _api.testListAssistant(
        provider: _provider,
        apiKey: _key.text.trim(),
        model: _model,
      );
      if (mounted) {
        setState(() {
          _result = result;
          if (result!.models.isNotEmpty) _models = result.models;
          if (result.model.isNotEmpty) _model = result.model;
        });
      }
    } catch (e) {
      if (mounted) {
        showSettingsSnack(
            context, settingsErrorText(e, tr('Le test n’a pas pu se faire.')),
            error: true);
      }
    }
    if (mounted) setState(() => _testing = false);
    return result;
  }

  /// Teste puis enregistre le service, la clé et le modèle retenu. Une clé
  /// que le service refuse reste dans le champ, à corriger.
  Future<void> _saveService() async {
    if (_provider.keyless) {
      // Ni clé ni modèle à vérifier, et le service compte chaque demande :
      // le test reste un geste à part.
      final saved = await _write((api) =>
          api.updateServerSettings(listAssistantProvider: _provider));
      if (saved && mounted) {
        showSettingsSnack(context, tr('Assistant de liste enregistré.'));
      }
      return;
    }
    final result = await _test();
    if (result == null || !result.ok || !mounted) return;
    final key = _key.text.trim();
    final saved = await _write((api) => api.updateServerSettings(
          listAssistantProvider: _provider,
          listAssistantApiKey: key.isEmpty ? null : key,
          listAssistantModel: _model,
        ));
    if (saved && mounted) {
      showSettingsSnack(context, tr('Assistant de liste enregistré.'));
    }
  }

  Future<void> _clearKey() async {
    await _write(
        (api) => api.updateServerSettings(clearListAssistantApiKey: true));
    if (mounted) setState(() => _result = null);
  }

  void _pickProvider(ListAssistantProvider provider) {
    if (provider == _provider) return;
    final saved = _settings;
    setState(() {
      _provider = provider;
      _result = null;
      // Les modèles d'un service n'existent que chez lui.
      final back = saved != null && saved.provider == provider;
      _model = back ? saved.model : '';
      _models = back && saved.model.isNotEmpty ? [saved.model] : const [];
      _key.clear();
    });
  }

  String _providerNote(ListAssistantProvider provider) => switch (provider) {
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
    };
  }

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    return SettingsPage(
      title: tr('Assistant de liste'),
      description: tr('Dans une liste, on décrit ce qu’on veut y mettre et '
          'l’assistant propose les titres. Sans rien régler, il passe par un '
          'service sans clé, limité ; la clé gratuite d’un autre service '
          'lève ces limites.'),
      children: [
        if (_error != null) SettingsBanner(_error!, tone: BannerTone.error),
        if (!_supported)
          SettingsBanner(tr('Ce serveur est trop ancien pour l’assistant de '
              'liste. Mettez-le à jour.')),
        if (_supported && settings == null && _error == null)
          const SettingsLoading(),
        if (settings != null) ...[
          SettingsGroup(
            title: tr('Assistant de liste'),
            children: [
              SettingsSwitchTile(
                icon: Icons.auto_awesome_rounded,
                title: tr('Activer l’assistant de liste'),
                subtitle: !settings.enabled
                    ? tr('Le bouton « Assistant » n’apparaît ni dans les '
                        'listes ni dans la recherche.')
                    : settings.serviceReady
                        ? tr('Le bouton « Assistant » apparaît dans les '
                            'listes et dans la recherche.')
                        : tr('Il manque encore une clé enregistrée : le '
                            'bouton reste caché.'),
                value: settings.enabled,
                onChanged: (value) => _write((api) =>
                    api.updateServerSettings(listAssistantEnabled: value)),
              ),
            ],
          ),
          SettingsGroup(
            title: tr('Service'),
            footer: tr('Ce qui sort du serveur : la demande tapée ; pour une '
                'liste, son nom, ses catégories et ses titres ; pour une '
                'recommandation, des titres de la bibliothèque et, si le '
                'compte le laisse coché, les derniers titres qu’il a '
                'terminés. Jamais les noms des comptes ni les fichiers. '
                'Changer de service efface la clé du précédent.'),
            padded: true,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SettingsSegmented<ListAssistantProvider>(
                      value: _provider,
                      options: [
                        for (final p in ListAssistantProvider.values)
                          (p, p.label),
                      ],
                      onChanged: _saving || _testing ? null : _pickProvider,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _providerNote(_provider),
                    style: const TextStyle(
                      fontSize: AppType.subhead,
                      height: 1.4,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (_provider.keysPage case final keysPage?) ...[
                    const SizedBox(height: 6),
                    SelectableText(
                      tr('Créer une clé : {0}', [keysPage]),
                      style: const TextStyle(
                        fontSize: AppType.subhead,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    IntegrationKeyField(
                      controller: _key,
                      label: tr('Clé d’API'),
                      configured:
                          settings.apiKeySet && settings.provider == _provider,
                      hint: settings.provider == _provider
                          ? settings.apiKeyHint
                          : null,
                    ),
                  ],
                  if (_models.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownMenu<String>(
                      key: ValueKey('${_provider.wire}:${_models.length}'),
                      initialSelection:
                          _models.contains(_model) ? _model : null,
                      label: Text(tr('Modèle')),
                      leadingIcon: const Icon(Icons.memory_rounded),
                      expandedInsets: EdgeInsets.zero,
                      onSelected: (value) {
                        if (value != null) setState(() => _model = value);
                      },
                      dropdownMenuEntries: [
                        for (final model in _models)
                          DropdownMenuEntry(value: model, label: model),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  if (_result != null)
                    SettingsBanner(
                      _resultText(_result!),
                      tone: _result!.ok ? BannerTone.success : BannerTone.error,
                    ),
                  IntegrationActions(
                    saving: _saving || _testing,
                    testing: _testing,
                    onTest: _test,
                    onSave: _saveService,
                    onClear: settings.apiKeySet && !_provider.keyless
                        ? _clearKey
                        : null,
                  ),
                ],
              ),
            ],
          ),
          SettingsGroup(
            title: tr('Qui peut l’utiliser'),
            footer: tr('Un administrateur peut toujours l’ouvrir. Chacun ne '
                'l’utilise que dans les listes qu’il peut remplir.'),
            children: [
              SettingsChoiceTile<ListAssistantAudience>(
                icon: Icons.group_rounded,
                title: tr('Ouvert à'),
                value: settings.audience,
                options: [
                  (ListAssistantAudience.all, tr('Tout le monde')),
                  (ListAssistantAudience.admins, tr('Administrateurs')),
                  (ListAssistantAudience.picked, tr('Personnes choisies')),
                ],
                onChanged: (value) => _write((api) =>
                    api.updateServerSettings(listAssistantAudience: value)),
              ),
              if (settings.audience == ListAssistantAudience.picked)
                for (final person in _people)
                  _PersonTile(
                    person: person,
                    picked: settings.users.contains(person.id),
                    onChanged: (picked) => _write(
                        (api) => api.updateServerSettings(listAssistantUsers: [
                              for (final id in settings.users)
                                if (id != person.id) id,
                              if (picked) person.id,
                            ])),
                  ),
              _LimitTile(
                value: settings.dailyLimit,
                onChanged: _saving
                    ? null
                    : (value) => _write((api) => api.updateServerSettings(
                        listAssistantDailyLimit: value)),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _PersonTile extends StatelessWidget {
  const _PersonTile({
    required this.person,
    required this.picked,
    required this.onChanged,
  });

  final WatchListMember person;
  final bool picked;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      leading: UserAvatar(person.username, size: 30),
      title: person.username,
      showChevron: false,
      trailing: Checkbox(
        value: picked,
        onChanged: (value) => onChanged(value ?? false),
      ),
      onTap: () => onChanged(!picked),
    );
  }
}

/// « Limite par personne » : le nombre de demandes par jour, à pas de cinq.
class _LimitTile extends StatelessWidget {
  const _LimitTile({required this.value, required this.onChanged});

  final int value;

  /// Null pendant un enregistrement.
  final ValueChanged<int>? onChanged;

  static const int _step = 5;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    // 1 puis les multiples de cinq : 1, 5, 10, 15…
    final lower = value <= _step
        ? ListAssistantPage.minDailyLimit
        : ((value - 1) ~/ _step) * _step;
    final higher = ((value ~/ _step) + 1) * _step;
    return SettingsTile(
      icon: Icons.speed_rounded,
      title: tr('Limite par personne'),
      subtitle:
          trPlural(value, '{0} demande par jour', '{0} demandes par jour'),
      showChevron: false,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed:
                change == null || value <= ListAssistantPage.minDailyLimit
                    ? null
                    : () => change(lower),
            tooltip: tr('Moins de demandes par jour'),
            icon: const Icon(Icons.remove_rounded),
          ),
          IconButton(
            onPressed:
                change == null || value >= ListAssistantPage.maxDailyLimit
                    ? null
                    : () => change(higher > ListAssistantPage.maxDailyLimit
                        ? ListAssistantPage.maxDailyLimit
                        : higher),
            tooltip: tr('Plus de demandes par jour'),
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
    );
  }
}
