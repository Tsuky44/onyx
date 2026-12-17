import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/list_assistant.dart';
import '../../../models/list_assistant_services.dart';
import '../../../models/watch_list.dart';
import '../../../providers/watch_lists_provider.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../../../utils/on_screen.dart';
import '../widgets/list_assistant_ranking.dart';
import '../widgets/settings_ui.dart';

/// L'assistant, côté administrateur : l'allumer, classer les services qui lui
/// répondent et y coller leurs clés, dire qui peut l'ouvrir et combien de
/// fois par jour (ADR 2026-12-07-fytroz-un-assistant-compose-une-liste, ADR
/// 2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services). Réservé à
/// manage_settings.
///
/// Sans rien régler, le service qui répond sans clé suffit : il n'y a qu'à
/// allumer l'assistant. Chaque autre service garde sa clé, que le serveur ne
/// renvoie jamais. L'état de chacun (en service, au repos jusqu'à quand) se
/// relit tant que la carte est à l'écran, et seulement là ([OnScreenState]).
class ListAssistantPage extends StatefulWidget {
  const ListAssistantPage({super.key});

  /// Les bornes du serveur (`config/list_assistant.go`).
  static const minDailyLimit = 1;
  static const maxDailyLimit = 500;

  /// L'écart entre deux lectures de l'état des services. Un repos se
  /// décompte à l'écran entre deux ; il ne faut relire que pour savoir qui a
  /// répondu depuis.
  static const statusEvery = Duration(seconds: 8);

  @override
  State<ListAssistantPage> createState() => _ListAssistantPageState();
}

class _ListAssistantPageState extends State<ListAssistantPage>
    with OnScreenState {
  ListAssistantSettings? _settings;

  /// L'état en direct des services, et quand il a été lu.
  ListAssistantStatus? _status;
  DateTime? _statusAt;
  Timer? _poll;
  bool _readingStatus = false;

  /// Faux pour un serveur d'avant l'assistant : la page le dit et s'arrête.
  bool _supported = true;
  String? _error;
  List<WatchListMember> _people = const [];
  bool _saving = false;

  ApiClient get _api => context.read<ApiClient>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  void didChangeOnScreen(bool onScreen) {
    _poll?.cancel();
    _poll = null;
    // De retour à l'écran, l'état a pu changer : il se relit tout de suite.
    if (onScreen) _watchStatus();
  }

  /// Relit l'état des services tant que la carte est vue. Un serveur d'avant
  /// le classement n'a pas cet état : rien à relire.
  void _watchStatus() {
    if (!isOnScreen || _poll != null || !(_settings?.ranked ?? false)) return;
    unawaited(_refreshStatus());
    _poll = Timer.periodic(
        ListAssistantPage.statusEvery, (_) => _refreshStatus());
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
        _settings = server.listAssistant;
        _people = people;
        _error = null;
      });
      _watchStatus();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = settingsErrorText(
          e, tr('Impossible de charger les paramètres serveur.')));
    }
  }

  Future<void> _refreshStatus() async {
    if (!mounted || _readingStatus) return;
    _readingStatus = true;
    try {
      final status = await _api.getListAssistantStatus();
      if (!mounted) return;
      setState(() {
        _status = status;
        _statusAt = DateTime.now();
      });
    } catch (error) {
      // L'état en direct est un plus : sans lui la carte garde le dernier lu,
      // et tout se règle quand même. La lecture suivante réessaie.
      debugPrint('ListAssistantPage: état des services inconnu ($error)');
    } finally {
      _readingStatus = false;
    }
  }

  /// Enregistre un réglage : il part tout de suite, et la page suit ce que le
  /// serveur renvoie.
  Future<bool> _write(
      Future<ServerSettings> Function(ApiClient api) write) async {
    if (_saving) return false;
    setState(() => _saving = true);
    var saved = false;
    try {
      final updated = await write(_api);
      saved = true;
      if (mounted) {
        setState(() => _settings = updated.listAssistant);
        // Les listes de cet appareil n'attendent pas un redémarrage pour
        // montrer ou cacher le bouton « Assistant ».
        unawaited(context.read<WatchListsProvider?>()?.refreshAssistant());
        if (updated.listAssistant.ranked) unawaited(_refreshStatus());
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

  /// Tous les services dans [order] (celui du serveur par défaut), avec ce
  /// que [change] modifie à l'un d'eux. Le serveur range les services dans
  /// l'ordre reçu : n'en envoyer qu'un le ferait passer en tête.
  List<ListAssistantServiceUpdate> _updates(
    ListAssistantSettings settings, {
    ListAssistantServiceUpdate? change,
    List<ListAssistantProvider>? order,
  }) {
    final providers = order ?? [for (final s in settings.services) s.provider];
    return [
      for (final provider in providers)
        change != null && change.provider == provider
            ? change
            : ListAssistantServiceUpdate(provider: provider),
    ];
  }

  Future<void> _reorder(List<ListAssistantProvider> order) async {
    final settings = _settings;
    if (settings == null) return;
    await _write((api) => api.updateServerSettings(
        listAssistantServices: _updates(settings, order: order)));
  }

  Future<void> _enable(ListAssistantProvider provider, bool enabled) async {
    final settings = _settings;
    if (settings == null) return;
    await _write((api) => api.updateServerSettings(
        listAssistantServices: _updates(settings,
            change: ListAssistantServiceUpdate(
                provider: provider, enabled: enabled))));
  }

  /// Interroge un service avec la clé donnée, ou celle du serveur quand elle
  /// est vide. Null quand le test n'a pas pu se faire.
  Future<ListAssistantTest?> _test(
      ListAssistantProvider provider, String apiKey, String model) async {
    try {
      final result = await _api.testListAssistant(
          provider: provider, apiKey: apiKey, model: model);
      // Un test compte chez le service, et son issue change son état.
      unawaited(_refreshStatus());
      return result;
    } catch (e) {
      if (mounted) {
        showSettingsSnack(
            context, settingsErrorText(e, tr('Le test n’a pas pu se faire.')),
            error: true);
      }
      return null;
    }
  }

  /// Les modèles d'un service à sa clé enregistrée, sans demande au modèle.
  /// Null quand la liste n'a pas pu se lire : le menu garde alors le modèle
  /// enregistré, et un test la rapporte.
  Future<ListAssistantTest?> _listModels(ListAssistantProvider provider) async {
    try {
      return await _api.listAssistantModels(provider);
    } catch (error) {
      // Un plus : le modèle se tape aussi à la main, et « Tester » relit la
      // liste.
      debugPrint('ListAssistantPage: modèles de $provider inconnus ($error)');
      return null;
    }
  }

  Future<bool> _saveService(
      ListAssistantProvider provider, String? apiKey, String model) async {
    final settings = _settings;
    if (settings == null) return false;
    final saved = await _write((api) => settings.ranked
        ? api.updateServerSettings(
            listAssistantServices: _updates(settings,
                change: ListAssistantServiceUpdate(
                    provider: provider, apiKey: apiKey, model: model)))
        // Un serveur d'avant le classement n'a qu'un service : celui-ci le
        // remplace.
        : api.updateServerSettings(
            listAssistantProvider: provider,
            listAssistantApiKey: apiKey,
            listAssistantModel: model,
          ));
    if (saved && mounted) {
      showSettingsSnack(context, tr('{0} enregistré.', [provider.label]));
    }
    return saved;
  }

  Future<void> _clearKey(ListAssistantProvider provider) async {
    final settings = _settings;
    if (settings == null) return;
    await _write((api) => settings.ranked
        ? api.updateServerSettings(
            listAssistantServices: _updates(settings,
                change: ListAssistantServiceUpdate(
                    provider: provider, clearApiKey: true)))
        : api.updateServerSettings(clearListAssistantApiKey: true));
  }

  Widget _state(ListAssistantSettings settings) {
    if (!settings.enabled) return SettingsPill(tr('Éteint'));
    if (!settings.serviceReady) {
      return SettingsPill(tr('À régler'),
          color: AppColors.warning, icon: Icons.error_outline_rounded);
    }
    return SettingsPill(tr('Activé'),
        color: AppColors.success, icon: Icons.check_rounded);
  }

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    return SettingsPage(
      title: tr('Assistant IA'),
      description: tr('On décrit ce qu’on veut, une liste à composer ou quoi '
          'regarder, et l’assistant propose les titres. Plusieurs services '
          'peuvent lui répondre : classez-les, le suivant prend le relais '
          'quand le premier atteint son quota.'),
      children: [
        if (_error != null) SettingsBanner(_error!, tone: BannerTone.error),
        if (!_supported)
          SettingsBanner(tr('Ce serveur est trop ancien pour l’assistant de '
              'liste. Mettez-le à jour.')),
        if (_supported && settings == null && _error == null)
          const SettingsLoading(),
        if (settings != null)
          SettingsGroup(
            icon: Icons.auto_awesome_rounded,
            title: tr('Assistant IA'),
            trailing: _state(settings),
            footer: tr('Ce qui sort du serveur : la demande tapée ; pour une '
                'liste, son nom, ses catégories et ses titres ; pour une '
                'recommandation, des titres de la bibliothèque et, si le '
                'compte le laisse coché, les derniers titres qu’il a '
                'terminés. Jamais les noms des comptes ni les fichiers. Un '
                'administrateur peut toujours ouvrir l’assistant ; chacun ne '
                'l’utilise que dans les listes qu’il peut remplir.'),
            children: [
              SettingsSwitchTile(
                icon: Icons.power_settings_new_rounded,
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
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      settings.ranked
                          ? tr('Les services sont essayés dans cet ordre. '
                              'Quand l’un atteint son quota, le suivant '
                              'prend le relais ; le premier revient dès que '
                              'son quota se libère.')
                          : tr('Ce serveur n’utilise qu’un service à la '
                              'fois. Mettez-le à jour pour en classer '
                              'plusieurs et les enchaîner.'),
                      style: const TextStyle(
                        fontSize: AppType.subhead,
                        height: 1.4,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ListAssistantRanking(
                      services: settings.services,
                      status: _status,
                      statusAt: _statusAt,
                      canRank: settings.ranked,
                      busy: _saving,
                      onReorder: _reorder,
                      onEnable: _enable,
                      onTest: _test,
                      onListModels: _listModels,
                      onSave: _saveService,
                      onClearKey: _clearKey,
                      onRestOver: _refreshStatus,
                    ),
                  ],
                ),
              ),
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
