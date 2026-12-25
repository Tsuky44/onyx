import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/notification_settings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../tv/nav/tv_focusable.dart';
import '../../../utils/app_platform.dart';
import '../widgets/settings_segmented.dart';
import 'notice_mock.dart';
import 'notice_settings_model.dart';

/// L'aperçu d'une sorte : ce que la personne recevra, appareil par appareil,
/// avec les réglages du moment.
class NoticePreview extends StatefulWidget {
  const NoticePreview({super.key, required this.model, required this.kind});

  final NoticeKindsModel model;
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

  bool get _arrives {
    final channels = widget.model.channelsOf(widget.kind);
    return switch (_screen) {
      NoticeScreen.iphone || NoticeScreen.android => channels.phone,
      NoticeScreen.desktop => channels.desktop,
      NoticeScreen.bell => channels.bell,
    };
  }

  String get _explanation {
    if (!_arrives) {
      return switch (_screen) {
        NoticeScreen.bell =>
          tr('Avec ces réglages, elle n’est pas gardée dans la cloche.'),
        _ => tr('Avec ces réglages, elle n’arrive pas ici.'),
      };
    }
    return switch (_screen) {
      NoticeScreen.iphone =>
        tr('Sur iPhone, un appui long ouvre cette carte.'),
      NoticeScreen.android =>
        tr('Sur Android, la flèche ou un glissement vers le bas ouvre le '
            'détail.'),
      NoticeScreen.desktop =>
        tr('Dans l’app ouverte, sur ordinateur et sur le web. Elle rejoint '
            'ensuite la cloche.'),
      NoticeScreen.bell =>
        tr('La même cloche sur tous vos appareils : lue ici, lue partout.'),
    };
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.kind.label,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: AppType.headline,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            widget.model.previewCaption,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppType.subhead,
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
          AnimatedOpacity(
            duration: AppMotion.fade(context),
            opacity: _arrives ? 1 : 0.35,
            child: AnimatedSize(
              duration: AppMotion.move(context, AppMotion.emphasis),
              curve: AppMotion.curve,
              alignment: Alignment.topCenter,
              child: NoticeMock(
                screen: _screen,
                notice: widget.kind.sample,
                expanded: _expanded,
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (_onPhone) ...[
            TvFocusable(
              focusScale: 1,
              onSelect: _toggle,
              child: FilledButton(
                onPressed: _toggle,
                child: Text(
                    _expanded ? tr('Replier') : tr('Simuler l’appui long')),
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (widget.model.canSendSample) ...[
            TvFocusable(
              focusScale: 1,
              onSelect: _send,
              child: OutlinedButton(
                onPressed: _send,
                child: Text(tr('M’envoyer cet exemple')),
              ),
            ),
            const SizedBox(height: 10),
          ],
          Text(
            _explanation,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppType.subhead,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  void _toggle() => setState(() => _expanded = !_expanded);
  void _send() => widget.model.sendSample(widget.kind);
}
