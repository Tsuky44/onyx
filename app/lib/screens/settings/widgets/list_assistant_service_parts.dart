import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/list_assistant.dart';
import '../../../models/list_assistant_services.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../../../utils/on_screen.dart';
import 'settings_ui.dart';

/// Les petites pièces d'un service de l'assistant dans le classement
/// (`list_assistant_ranking.dart`) : sa pastille d'état, ce qu'il a servi,
/// son rang.

/// La ligne sous le nom d'un service : son modèle et ce que ce modèle a
/// répondu depuis toujours.
String listAssistantServiceLine(
    ListAssistantService service, ListAssistantServiceStatus? status) {
  final String what;
  if (service.provider.keyless) {
    what = tr('Sans clé');
  } else if (service.model.isNotEmpty) {
    what = service.model;
  } else if (service.apiKeySet) {
    what = tr('Modèle à choisir');
  } else {
    return tr('Clé gratuite à créer');
  }
  if (status == null) return what;
  var answers = 0;
  for (final usage in status.models) {
    // Un service sans clé n'a qu'un modèle, le sien, sans nom.
    if (service.provider.keyless || usage.model == service.model) {
      answers += usage.answers;
    }
  }
  if (answers == 0) return what;
  return tr('{0} · {1}',
      [what, trPlural(answers, '{0} réponse', '{0} réponses')]);
}

/// Le rang d'un relais.
class ListAssistantRankBadge extends StatelessWidget {
  const ListAssistantRankBadge(this.rank, {super.key});

  final int rank;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.07),
        shape: BoxShape.circle,
      ),
      child: Text(
        '$rank',
        style: const TextStyle(
          fontSize: AppType.footnote,
          fontWeight: FontWeight.w700,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }
}

/// L'état d'un service, lu sur le serveur. Un repos se décompte à l'écran,
/// seconde par seconde, entre deux lectures de l'état.
class ListAssistantStatePill extends StatefulWidget {
  const ListAssistantStatePill({
    super.key,
    required this.service,
    required this.status,
    required this.until,
    required this.onOver,
  });

  final ListAssistantService service;

  /// Null tant que l'état n'est pas lu, et pour un serveur d'avant le
  /// classement : la pastille dit alors ce que les réglages disent.
  final ListAssistantServiceStatus? status;

  /// La fin du repos ; null quand le service ne se repose pas.
  final DateTime? until;

  /// Le repos vient de finir : l'état est à relire.
  final VoidCallback onOver;

  @override
  State<ListAssistantStatePill> createState() =>
      _ListAssistantStatePillState();
}

class _ListAssistantStatePillState extends State<ListAssistantStatePill>
    with OnScreenState {
  Timer? _tick;

  // Le décompte ne tourne que tant qu'on le voit.
  @override
  void didChangeOnScreen(bool onScreen) => _arm();

  @override
  void didUpdateWidget(ListAssistantStatePill old) {
    super.didUpdateWidget(old);
    if (widget.until != old.until) _arm();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _arm() {
    _tick?.cancel();
    _tick = null;
    if (!isOnScreen || widget.until == null) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      final until = widget.until;
      if (until != null && !DateTime.now().isBefore(until)) {
        timer.cancel();
        _tick = null;
        widget.onOver();
        return;
      }
      setState(() {});
    });
  }

  String _left() {
    final until = widget.until;
    final left =
        until == null ? Duration.zero : until.difference(DateTime.now());
    final seconds = left.inSeconds < 1 ? 1 : left.inSeconds;
    if (seconds >= 3600) {
      return tr('{0} h {1} min', [seconds ~/ 3600, (seconds % 3600) ~/ 60]);
    }
    if (seconds >= 60) return tr('{0} min', [(seconds + 59) ~/ 60]);
    return tr('{0} s', [seconds]);
  }

  /// Ce qui manque à un service pour répondre.
  String _missing() => widget.service.apiKeySet && widget.service.model.isEmpty
      ? tr('Modèle à choisir')
      : tr('Sans clé');

  (String, Color) _look() {
    final service = widget.service;
    final status = widget.status;
    if (status == null) {
      if (!service.enabled) return (tr('Éteint'), AppColors.textSecondary);
      if (!service.configured) return (_missing(), AppColors.textSecondary);
      return (tr('Prêt'), AppColors.textSecondary);
    }
    switch (status.state) {
      case ListAssistantServiceState.active:
        return (tr('En service'), AppColors.success);
      case ListAssistantServiceState.ready:
        return (tr('Prêt'), AppColors.textSecondary);
      case ListAssistantServiceState.disabled:
        return (tr('Éteint'), AppColors.textSecondary);
      case ListAssistantServiceState.noKey:
        return (_missing(), AppColors.textSecondary);
      case ListAssistantServiceState.resting:
        final reason = status.reason ?? ListAssistantRestReason.unreachable;
        return switch (reason) {
          ListAssistantRestReason.quota => (
              tr('Quota atteint · reprise dans {0}', [_left()]),
              AppColors.warning,
            ),
          ListAssistantRestReason.spacing => (
              tr('Pause entre deux réponses · {0}', [_left()]),
              AppColors.textSecondary,
            ),
          ListAssistantRestReason.refused => (
              tr('Clé refusée'),
              AppColors.error,
            ),
          ListAssistantRestReason.model => (
              tr('Modèle refusé'),
              AppColors.error,
            ),
          ListAssistantRestReason.timeout => (
              tr('Trop lent · nouvel essai dans {0}', [_left()]),
              AppColors.warning,
            ),
          ListAssistantRestReason.down => (
              tr('En panne · nouvel essai dans {0}', [_left()]),
              AppColors.warning,
            ),
          ListAssistantRestReason.unreachable => (
              tr('Injoignable · nouvel essai dans {0}', [_left()]),
              AppColors.warning,
            ),
        };
    }
  }

  @override
  Widget build(BuildContext context) {
    final (label, color) = _look();
    return SettingsPill(label, color: color);
  }
}

/// La cause d'un échec, en quelques mots (ADR
/// 2026-12-17-fytroz-l-assistant-dit-la-vraie-cause).
String listAssistantFailureText(ListAssistantFailureCause cause) =>
    switch (cause) {
      ListAssistantFailureCause.noKey => tr('aucune clé enregistrée'),
      ListAssistantFailureCause.invalidKey => tr('clé refusée'),
      ListAssistantFailureCause.needsKey =>
        tr('n’accepte plus les demandes sans clé'),
      ListAssistantFailureCause.quota => tr('quota atteint'),
      ListAssistantFailureCause.model => tr('modèle inconnu ou retiré'),
      ListAssistantFailureCause.timeout => tr('pas de réponse dans le délai'),
      ListAssistantFailureCause.network => tr('injoignable depuis le serveur'),
      ListAssistantFailureCause.down => tr('en panne ou surchargé'),
      ListAssistantFailureCause.rejected => tr('demande refusée'),
      ListAssistantFailureCause.badAnswer => tr('réponse illisible'),
      ListAssistantFailureCause.unknown => tr('échec inattendu'),
    };

/// Ce qu'un service a servi : aujourd'hui, depuis toujours, et modèle par
/// modèle ; et, tant qu'il n'a pas répondu depuis, son dernier échec avec sa
/// vraie cause et ce que le fournisseur en a dit.
class ListAssistantServiceStats extends StatelessWidget {
  const ListAssistantServiceStats({
    super.key,
    required this.status,
    required this.provider,
  });

  final ListAssistantServiceStatus status;
  final ListAssistantProvider provider;

  /// Le dernier échec ; null s'il a répondu depuis.
  String? _failure() {
    final cause = status.lastError;
    if (cause == null) return null;
    final at = status.lastErrorAt;
    final detail = status.lastErrorDetail;
    final what = detail.isEmpty
        ? listAssistantFailureText(cause)
        : '${listAssistantFailureText(cause)} ($detail)';
    return at == null
        ? tr('Dernier échec : {0}', [what])
        : tr('Dernier échec, {0} : {1}', [relativeTime(at.toLocal()), what]);
  }

  @override
  Widget build(BuildContext context) {
    final last = status.lastAnswerAt;
    final failure = _failure();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 20,
          runSpacing: 10,
          children: [
            _Figure(
              label: tr('Aujourd’hui'),
              value: trPlural(
                  status.requestsToday, '{0} demande', '{0} demandes'),
            ),
            _Figure(
              label: tr('Depuis toujours'),
              value: trPlural(
                  status.answersTotal, '{0} réponse', '{0} réponses'),
            ),
            _Figure(
              label: tr('Dernière réponse'),
              // Le serveur ne la retient que depuis son démarrage.
              value: last == null
                  ? tr('aucune depuis le démarrage')
                  : relativeTime(last.toLocal()),
            ),
          ],
        ),
        if (failure != null) ...[
          const SizedBox(height: 10),
          // Sélectionnable : le message du fournisseur se recopie pour le
          // chercher chez lui.
          SelectableText(
            failure,
            style: const TextStyle(
              fontSize: AppType.subhead,
              height: 1.4,
              color: AppColors.error,
            ),
          ),
        ],
        if (status.models.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            tr('Réponses par modèle'),
            style: const TextStyle(
              fontSize: AppType.caption,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          for (final usage in status.models)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      usage.model.isEmpty ? provider.label : usage.model,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppType.subhead,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    trPlural(usage.answers, '{0} réponse', '{0} réponses'),
                    style: const TextStyle(
                      fontSize: AppType.subhead,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: AppType.caption,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: AppType.body,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}
