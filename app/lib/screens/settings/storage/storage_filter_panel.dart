import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_deferred_keyboard.dart';
import '../../../tv/tv_mode.dart';
import '../../../widgets/global/adaptive_panel.dart';
import 'storage_filters.dart';
import 'storage_target.dart';
import 'storage_texts.dart';

/// Les modes d'un filtre de date, dans l'ordre de MediaHub.
const List<StorageDateMode> kStorageAllModes = [
  StorageDateMode.any,
  StorageDateMode.never,
  StorageDateMode.olderOrNever,
  StorageDateMode.olderThan,
  StorageDateMode.within,
];

/// Ceux de « Ajouté » : un titre du disque a toujours été ajouté.
const List<StorageDateMode> kStorageAddedModes = [
  StorageDateMode.any,
  StorageDateMode.olderThan,
  StorageDateMode.within,
];

/// Ouvre le réglage d'un filtre de date, collé à sa puce sur grand écran, en
/// feuille sur un téléphone, en page sur un téléviseur (seules les pages y
/// passent à l'échelle). Chaque choix s'applique tout de suite.
Future<void> showStorageDateFilter(
  BuildContext context, {
  required BuildContext anchor,
  required String title,
  required List<StorageDateMode> modes,
  required String Function(StorageDateMode mode, int months) hint,
  required bool requested,
  required StorageDateFilter value,
  required ValueChanged<StorageDateFilter> onChanged,
}) =>
    _show(
      context,
      anchor: anchor,
      estimatedHeight: 96.0 + 60 * modes.length,
      builder: (context) => StorageDateFilterPanel(
        title: title,
        modes: modes,
        hint: hint,
        requested: requested,
        value: value,
        onChanged: onChanged,
      ),
    );

/// Ouvre le réglage de la taille minimale.
Future<void> showStorageSizeFilter(
  BuildContext context, {
  required BuildContext anchor,
  required int value,
  required ValueChanged<int> onChanged,
}) =>
    _show(
      context,
      anchor: anchor,
      estimatedHeight: 64.0 + 48 * kStorageMinSizes.length,
      builder: (context) =>
          StorageSizeFilterPanel(value: value, onChanged: onChanged),
    );

Future<void> _show(
  BuildContext context, {
  required BuildContext anchor,
  required double estimatedHeight,
  required WidgetBuilder builder,
}) {
  if (TvScope.of(context)) {
    return Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          backgroundColor: AppColors.background,
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Builder(builder: builder),
              ),
            ),
          ),
        ),
      ),
    );
  }
  return showAdaptivePanel<void>(
    context,
    anchor: anchor,
    width: 360,
    estimatedHeight: estimatedHeight,
    sheetColor: AppColors.surfaceElevated,
    dragHandle: true,
    builder: builder,
  );
}

/// Le cadre commun : un titre, une croix, et le contenu qui défile si l'écran
/// est trop court (texte agrandi, téléphone couché).
class _PanelFrame extends StatelessWidget {
  const _PanelFrame({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    final safe = MediaQuery.paddingOf(context).bottom;
    final panel = AdaptivePanelScope.isPanel(context);
    return Padding(
      padding: EdgeInsets.only(bottom: panel ? 0 : insets + safe),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: AppType.headline,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Fermer'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(AppIcons.close, size: 18),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Un choix du panneau : son nom, ce qu'il garde, et la coche s'il est posé.
class _Option extends StatelessWidget {
  const _Option({
    required this.label,
    required this.selected,
    required this.onTap,
    this.hint,
  });

  final String label;
  final String? hint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hint = this.hint;
    return StorageTarget(
      label: label,
      value: hint,
      selected: selected,
      autofocus: selected,
      onTap: onTap,
      builder: (context, state) => Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: state.hovered ? AppColors.surfaceHover : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: AppType.body,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  if (hint != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      hint,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppType.footnote,
                        height: 1.35,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Icon(
              AppIcons.check,
              size: 16,
              color: selected ? AppColors.accentMuted : Colors.transparent,
            ),
          ],
        ),
      ),
    );
  }
}

/// Le réglage d'un filtre de date : son mode et, pour les modes qui en lisent
/// un, le nombre de mois.
class StorageDateFilterPanel extends StatefulWidget {
  const StorageDateFilterPanel({
    super.key,
    required this.title,
    required this.modes,
    required this.hint,
    required this.requested,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final List<StorageDateMode> modes;
  final String Function(StorageDateMode mode, int months) hint;

  /// Le filtre « Demandé » nomme « Jamais demandé » son mode `never`.
  final bool requested;
  final StorageDateFilter value;
  final ValueChanged<StorageDateFilter> onChanged;

  @override
  State<StorageDateFilterPanel> createState() => _StorageDateFilterPanelState();
}

class _StorageDateFilterPanelState extends State<StorageDateFilterPanel> {
  late StorageDateFilter _value = widget.value;

  void _apply(StorageDateFilter value) {
    if (value == _value) return;
    setState(() => _value = value);
    widget.onChanged(value);
  }

  void _pick(StorageDateMode mode) {
    final next = _value.copyWith(mode: mode);
    _apply(next);
    // Un mode sans nombre de mois n'a plus rien à régler, comme un menu.
    if (!next.needsMonths) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return _PanelFrame(
      title: widget.title,
      children: [
        for (final mode in widget.modes)
          _Option(
            label: storageDateModeLabel(mode, requested: widget.requested),
            hint: widget.hint(mode, _value.months),
            selected: _value.mode == mode,
            onTap: () => _pick(mode),
          ),
        if (_value.needsMonths) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 14, 10, 8),
            child: StorageMonthsField(
              value: _value.months,
              onChanged: (months) => _apply(_value.copyWith(months: months)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
            child: FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(tr('Terminé')),
            ),
          ),
        ],
      ],
    );
  }
}

/// Un nombre de mois libre, de 1 à 240 : deux boutons pour le doigt et la
/// télécommande, un champ pour le taper.
class StorageMonthsField extends StatefulWidget {
  const StorageMonthsField({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final int value;
  final ValueChanged<int> onChanged;

  @override
  State<StorageMonthsField> createState() => _StorageMonthsFieldState();
}

class _StorageMonthsFieldState extends State<StorageMonthsField> {
  late final TextEditingController _text =
      TextEditingController(text: '${widget.value}');
  final FocusNode _focus = FocusNode(debugLabel: 'storage-months');

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_onFocus)
      ..dispose();
    _text.dispose();
    super.dispose();
  }

  /// Quitter un champ vide ou hors bornes y remet le nombre appliqué.
  void _onFocus() {
    if (!_focus.hasFocus) _write(widget.value);
  }

  void _write(int months) {
    final text = '$months';
    if (_text.text == text) return;
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _onTyped(String raw) {
    final months = parseStorageMonths(raw);
    if (months != null && months != widget.value) widget.onChanged(months);
  }

  void _step(int by) {
    final next = (widget.value + by).clamp(kStorageMinMonths, kStorageMaxMonths);
    if (next == widget.value) return;
    _write(next);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          tooltip: tr('Un mois de moins'),
          onPressed: widget.value > kStorageMinMonths ? () => _step(-1) : null,
          icon: const Icon(Icons.remove_rounded, size: 20),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: TvDeferredKeyboard(
            fieldFocusNode: _focus,
            builder: (context, focusNode, canRequestFocus) => TextField(
              focusNode: focusNode,
              canRequestFocus: canRequestFocus,
              controller: _text,
              onChanged: _onTyped,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              textAlign: TextAlign.center,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(3),
              ],
              decoration: InputDecoration(
                labelText: tr('Nombre de mois'),
                isDense: true,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: tr('Un mois de plus'),
          onPressed: widget.value < kStorageMaxMonths ? () => _step(1) : null,
          icon: const Icon(AppIcons.add, size: 20),
        ),
      ],
    );
  }
}

/// Le réglage de la taille minimale.
class StorageSizeFilterPanel extends StatelessWidget {
  const StorageSizeFilterPanel({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return _PanelFrame(
      title: tr('Taille'),
      children: [
        for (final gb in kStorageMinSizes)
          _Option(
            label: storageMinSizeLabel(gb),
            selected: value == gb,
            onTap: () {
              onChanged(gb);
              Navigator.of(context).pop();
            },
          ),
      ],
    );
  }
}
