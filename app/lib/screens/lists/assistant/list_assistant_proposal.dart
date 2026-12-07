import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/list_assistant.dart';
import '../../../models/watch_list.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../widgets/global/app_network_image.dart';
import '../../player/widgets/onyx/onyx_capsule_button.dart';
import 'list_assistant_session.dart';

/// Ce que l'assistant propose : des titres rangés par catégorie, chacun avec
/// sa case, son affiche et ce que le serveur en a. Rien n'est dans la liste
/// avant « Ajouter à la liste », et ce qui y entre se retire d'un geste (ADR
/// 2026-12-07-fytroz-un-assistant-compose-une-liste).
///
/// Une proposition remplacée par une réponse plus récente ([current] faux) ne
/// se coche plus : elle garde ses titres pour mémoire, repliés.
class ListAssistantProposalCard extends StatefulWidget {
  const ListAssistantProposalCard({
    super.key,
    required this.proposal,
    required this.current,
    required this.onToggle,
    required this.onSelectAll,
    required this.onApply,
    required this.onUndo,
    this.onRequest,
  });

  final AssistantProposal proposal;
  final bool current;
  final ValueChanged<ListAssistantTitle> onToggle;

  /// Coche tout (vrai) ou ne laisse rien coché (faux).
  final ValueChanged<bool> onSelectAll;
  final VoidCallback onApply;
  final VoidCallback onUndo;

  /// Demande les films que le serveur n'a pas ; null quand le compte ne peut
  /// rien demander.
  final VoidCallback? onRequest;

  @override
  State<ListAssistantProposalCard> createState() =>
      _ListAssistantProposalCardState();
}

class _ListAssistantProposalCardState extends State<ListAssistantProposalCard> {
  final Set<String> _collapsed = {};

  AssistantProposal get _proposal => widget.proposal;

  bool get _editable => widget.current && !_proposal.isApplied;

  @override
  Widget build(BuildContext context) {
    final answer = _proposal.answer;
    final sections = [
      for (final section in answer.sections)
        if (section.titles.isNotEmpty) section,
    ];
    if (sections.isEmpty) return const SizedBox.shrink();
    // Une proposition remplacée ne montre plus que son résumé.
    final folded = !widget.current && !_proposal.isApplied;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.glassBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!folded)
            for (final section in sections) ...[
              _SectionHeader(
                name:
                    section.name.isEmpty ? tr('Sans catégorie') : section.name,
                count: section.titles.length,
                collapsed: _collapsed.contains(section.name),
                onTap: () => setState(() {
                  if (!_collapsed.remove(section.name)) {
                    _collapsed.add(section.name);
                  }
                }),
              ),
              if (!_collapsed.contains(section.name))
                for (final title in section.titles)
                  _TitleRow(
                    title: title,
                    checked: _proposal.selected.contains(title.key),
                    onTap: _editable && !title.inList
                        ? () => widget.onToggle(title)
                        : null,
                  ),
            ],
          _Footer(
            proposal: _proposal,
            sectionCount: sections.where((s) => s.name.isNotEmpty).length,
            folded: folded,
            editable: _editable,
            onSelectAll: widget.onSelectAll,
            // Le choix vit dans la proposition, que l'ajout lit : la carte
            // n'a qu'à se redessiner.
            onReplaceSeries: (replace) =>
                setState(() => _proposal.replaceSeries = replace),
            onApply: widget.onApply,
            onUndo: widget.onUndo,
            onRequest: widget.onRequest,
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.name,
    required this.count,
    required this.collapsed,
    required this.onTap,
  });

  final String name;
  final int count;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      expanded: !collapsed,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: Row(
            children: [
              AnimatedRotation(
                turns: collapsed ? -0.25 : 0,
                duration: AppMotion.move(context),
                curve: AppMotion.curve,
                child: const Icon(AppIcons.expand,
                    size: 14, color: AppColors.textSecondary),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Text(
                '$count',
                style: const TextStyle(
                  fontSize: AppType.footnote,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TitleRow extends StatelessWidget {
  const _TitleRow({
    required this.title,
    required this.checked,
    required this.onTap,
  });

  final ListAssistantTitle title;
  final bool checked;

  /// Null quand la case ne se coche pas : titre déjà dans la liste, ou
  /// proposition déjà ajoutée.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // Une saison proposée seule se dit à la place de « Série ».
    final kind = title.seasonLabel ??
        (title.mediaType == WatchListMediaType.show ? tr('Série') : tr('Film'));
    final year = title.year;
    return Semantics(
      checked: title.inList ? null : checked,
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(
            children: [
              _Tick(checked: checked, dimmed: title.inList),
              const SizedBox(width: 12),
              _MiniPoster(url: title.posterUrl),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.body,
                        fontWeight: FontWeight.w500,
                        color: title.inList
                            ? AppColors.textSecondary
                            : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      year == null ? kind : '$year · $kind',
                      style: const TextStyle(
                        fontSize: AppType.footnote,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              _Badge(title: title),
            ],
          ),
        ),
      ),
    );
  }
}

/// La case d'un titre : pleine quand il est coché, éteinte quand il est déjà
/// dans la liste.
class _Tick extends StatelessWidget {
  const _Tick({required this.checked, required this.dimmed});

  final bool checked;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final on = checked && !dimmed;
    return AnimatedContainer(
      duration: AppMotion.fade(context, AppMotion.micro),
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        color: on ? AppColors.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: on
              ? AppColors.primary
              : dimmed
                  ? AppColors.border
                  : AppColors.textMuted,
          width: 1.5,
        ),
      ),
      child: on
          ? const Icon(AppIcons.check, size: 13, color: AppColors.onAccent)
          : null,
    );
  }
}

class _MiniPoster extends StatelessWidget {
  const _MiniPoster({required this.url});

  final String? url;

  static const double _width = 30;

  @override
  Widget build(BuildContext context) {
    const blank = ColoredBox(color: AppColors.surfaceHover);
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        width: _width,
        height: _width * 1.5,
        child: url == null
            ? blank
            : AppNetworkImage(
                url: url,
                fit: BoxFit.cover,
                decodeWidth: _width,
                placeholder: blank,
                errorWidget: blank,
              ),
      ),
    );
  }
}

/// Ce que le serveur a de ce titre : à lire tout de suite, à demander, ou
/// déjà rangé dans la liste.
class _Badge extends StatelessWidget {
  const _Badge({required this.title});

  final ListAssistantTitle title;

  @override
  Widget build(BuildContext context) {
    final (label, color) = title.inList
        ? (tr('Déjà dans la liste'), AppColors.textMuted)
        : title.isOnServer
            ? (tr('Sur le serveur'), AppColors.success)
            : (tr('À demander'), AppColors.warning);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: AppType.caption,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.proposal,
    required this.sectionCount,
    required this.folded,
    required this.editable,
    required this.onSelectAll,
    required this.onReplaceSeries,
    required this.onApply,
    required this.onUndo,
    required this.onRequest,
  });

  final AssistantProposal proposal;
  final int sectionCount;
  final bool folded;
  final bool editable;
  final ValueChanged<bool> onSelectAll;
  final ValueChanged<bool> onReplaceSeries;
  final VoidCallback onApply;
  final VoidCallback onUndo;
  final VoidCallback? onRequest;

  String _summary() {
    final titles = proposal.answer.titles.toList();
    final onServer = titles.where((t) => t.isOnServer).length;
    final parts = [
      trPlural(titles.length, '{0} titre', '{0} titres'),
      if (sectionCount > 0)
        trPlural(sectionCount, '{0} catégorie', '{0} catégories'),
      tr('{0} sur le serveur, {1} à demander',
          [onServer, titles.length - onServer]),
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final chosen = proposal.chosen.length;
    final unresolved = proposal.answer.unresolved;
    final toRequest = proposal.toRequest.length;
    return Container(
      decoration: folded
          ? null
          : const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            folded
                ? tr('Proposition remplacée · {0}', [_summary()])
                : _summary(),
            style: const TextStyle(
              fontSize: AppType.footnote,
              color: AppColors.textSecondary,
            ),
          ),
          if (unresolved > 0 && !folded) ...[
            const SizedBox(height: 4),
            Text(
              trPlural(
                unresolved,
                '{0} titre cité n’a pas été retrouvé dans le catalogue.',
                '{0} titres cités n’ont pas été retrouvés dans le catalogue.',
              ),
              style: const TextStyle(
                fontSize: AppType.footnote,
                color: AppColors.textMuted,
              ),
            ),
          ],
          if (proposal.isApplied) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(AppIcons.check, size: 16, color: AppColors.success),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('Ajouté à la liste'),
                    style: const TextStyle(
                      fontSize: AppType.subhead,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                OnyxCapsuleButton(
                  label: tr('Annuler'),
                  busy: proposal.busy,
                  onPressed: proposal.busy ? null : onUndo,
                ),
              ],
            ),
            if (toRequest > 0 && onRequest != null) ...[
              const SizedBox(height: 10),
              OnyxCapsuleButton(
                label: trPlural(
                  toRequest,
                  'Demander le film absent',
                  'Demander les {0} films absents',
                ),
                icon: AppIcons.request,
                onPressed: proposal.busy ? null : onRequest,
              ),
            ],
          ] else if (editable) ...[
            if (proposal.seriesToReplace.isNotEmpty)
              _ReplaceSeries(
                series: proposal.seriesToReplace,
                on: proposal.replaceSeries,
                onChanged: proposal.busy ? null : onReplaceSeries,
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OnyxCapsuleButton(
                  label: chosen == 0
                      ? tr('Ajouter à la liste')
                      : trPlural(
                          chosen,
                          'Ajouter {0} titre à la liste',
                          'Ajouter {0} titres à la liste',
                        ),
                  primary: true,
                  busy: proposal.busy,
                  onPressed: chosen == 0 || proposal.busy ? null : onApply,
                ),
                OnyxCapsuleButton(
                  label: chosen == 0 ? tr('Tout cocher') : tr('Tout décocher'),
                  onPressed:
                      proposal.busy ? null : () => onSelectAll(chosen == 0),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// « Retirer la série entière » : la liste contient une série dont des saisons
/// sont cochées. Cochée, l'ajout la remplace par ses saisons, et son
/// annulation la remet (ADR
/// 2026-12-07-fytroz-une-saison-se-range-dans-une-liste).
class _ReplaceSeries extends StatelessWidget {
  const _ReplaceSeries({
    required this.series,
    required this.on,
    required this.onChanged,
  });

  final List<String> series;
  final bool on;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final label = series.length == 1
        ? tr('Retirer « {0} » entière : ses saisons la remplacent',
            [series.single])
        : tr('Retirer les {0} séries entières : leurs saisons les remplacent',
            [series.length]);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Semantics(
        checked: on,
        enabled: onChanged != null,
        child: InkWell(
          onTap: onChanged == null ? null : () => onChanged!(!on),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                _Tick(checked: on, dimmed: false),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: AppType.footnote,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
