import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/notification_settings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../tv/nav/tv_focusable.dart';
import '../../../utils/app_platform.dart';
import '../widgets/settings_segmented.dart';
import 'notice_group_parts.dart';
import 'notice_mock.dart';
import 'notice_trial.dart';

/// L'aperçu d'une sorte, appareil par appareil, avec l'exemple du serveur.
class NoticePreview extends StatefulWidget {
  const NoticePreview({super.key, required this.kind});

  final NoticeKind kind;

  @override
  State<NoticePreview> createState() => _NoticePreviewState();
}

class _NoticePreviewState extends State<NoticePreview> {
  // L'appareil qu'on a en main d'abord.
  late NoticeScreen _screen =
      AppPlatform.isAndroid ? NoticeScreen.android : NoticeScreen.iphone;
  bool _expanded = true;

  bool get _onPhone =>
      _screen == NoticeScreen.iphone || _screen == NoticeScreen.android;

  void _toggle() => setState(() => _expanded = !_expanded);
  void _test() => testNotice(context, widget.kind);

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Aperçu'), style: noticeHint),
          Text(
            widget.kind.label,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: AppType.headline,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          // Quatre onglets sur une ligne, un peu plus petits plutôt qu'un seul
          // renvoyé dessous.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: SettingsSegmented<NoticeScreen>(
              value: _screen,
              options: [
                (NoticeScreen.iphone, 'iPhone'),
                (NoticeScreen.android, 'Android'),
                (NoticeScreen.desktop, tr('Ordinateur')),
                (NoticeScreen.bell, tr('Cloche')),
              ],
              onChanged: (screen) => setState(() => _screen = screen),
            ),
          ),
          const SizedBox(height: 14),
          AnimatedSize(
            duration: AppMotion.move(context, AppMotion.emphasis),
            curve: AppMotion.curve,
            alignment: Alignment.topCenter,
            child: NoticeMock(
              screen: _screen,
              notice: widget.kind.sample,
              expanded: _expanded,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              // Un appui long n'existe que sur un téléphone.
              if (_onPhone) ...[
                Expanded(
                  child: TvFocusable(
                    focusScale: 1,
                    onSelect: _toggle,
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _toggle,
                        style: noticeSoftButton,
                        child:
                            Text(_expanded ? tr('Replier') : tr('Déplier')),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: TvFocusable(
                  focusScale: 1,
                  onSelect: _test,
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _test,
                      icon: const Icon(AppIcons.bell, size: 18),
                      label: Text(tr('Tester')),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
}
