import 'package:flutter/widgets.dart';

import '../../l10n/tr.dart';
import '../../theme/app_icons.dart';
import 'notice.dart';

/// L'icône et le ton d'une sorte de notification, les mêmes dans la cloche,
/// les réglages et les aperçus.
typedef NoticeKindLook = ({IconData icon, NoticeTone tone});

/// Une sorte d'un serveur plus récent que l'app garde la cloche.
NoticeKindLook noticeKindLook(String kind) => switch (kind) {
      'request_sent' => (icon: AppIcons.send, tone: NoticeTone.info),
      'request_approved' => (icon: AppIcons.check, tone: NoticeTone.success),
      'request_declined' => (icon: AppIcons.close, tone: NoticeTone.error),
      'request_waiting' => (icon: AppIcons.calendar, tone: NoticeTone.info),
      'request_not_found' => (icon: AppIcons.search, tone: NoticeTone.warning),
      'request_found' => (icon: AppIcons.search, tone: NoticeTone.info),
      'request_progress' => (icon: AppIcons.download, tone: NoticeTone.info),
      'request_stalled' => (icon: AppIcons.pause, tone: NoticeTone.warning),
      'request_failed' => (icon: AppIcons.warning, tone: NoticeTone.error),
      'request_importing' => (icon: AppIcons.package, tone: NoticeTone.info),
      'request_partial' => (icon: AppIcons.series, tone: NoticeTone.success),
      'request_ready' => (icon: AppIcons.play, tone: NoticeTone.success),
      'new_episode' => (icon: AppIcons.play, tone: NoticeTone.success),
      'list_arrival' => (icon: AppIcons.lists, tone: NoticeTone.success),
      'list_changed' => (icon: AppIcons.lists, tone: NoticeTone.info),
      'weekly_additions' => (icon: AppIcons.calendar, tone: NoticeTone.info),
      'tonight_idea' => (icon: AppIcons.movie, tone: NoticeTone.info),
      'party_invite' => (icon: AppIcons.watchParty, tone: NoticeTone.info),
      'share_opened' => (icon: AppIcons.share, tone: NoticeTone.info),
      'retro_ready' => (icon: AppIcons.calendar, tone: NoticeTone.info),
      'new_login' => (icon: AppIcons.devices, tone: NoticeTone.warning),
      'password_changed' => (icon: AppIcons.shield, tone: NoticeTone.warning),
      'recovery_codes' => (icon: AppIcons.shield, tone: NoticeTone.warning),
      'rights_changed' => (icon: AppIcons.person, tone: NoticeTone.info),
      'server_message' => (icon: AppIcons.info, tone: NoticeTone.info),
      'child_time_up' => (icon: AppIcons.child, tone: NoticeTone.warning),
      'child_week' => (icon: AppIcons.child, tone: NoticeTone.info),
      'new_request' => (icon: AppIcons.send, tone: NoticeTone.info),
      'requests_followed' => (icon: AppIcons.download, tone: NoticeTone.info),
      'requests_waiting' => (icon: AppIcons.send, tone: NoticeTone.warning),
      'access_request' => (icon: AppIcons.person, tone: NoticeTone.info),
      'disk_low' => (icon: AppIcons.server, tone: NoticeTone.warning),
      'service_down' => (icon: AppIcons.warning, tone: NoticeTone.error),
      'service_up' => (icon: AppIcons.check, tone: NoticeTone.success),
      'login_attempts' => (icon: AppIcons.shield, tone: NoticeTone.error),
      'files_to_check' => (icon: AppIcons.folder, tone: NoticeTone.warning),
      'day_summary' => (icon: AppIcons.calendar, tone: NoticeTone.info),
      _ => (icon: AppIcons.bell, tone: NoticeTone.info),
    };

/// Une famille de sortes : une carte des réglages, un canal Android.
class NoticeCategoryLook {
  const NoticeCategoryLook(this.id, this.icon, this.label, this.hint);

  final String id;
  final IconData icon;
  final String label;
  final String hint;
}

/// Les familles, dans l'ordre des réglages.
List<NoticeCategoryLook> noticeCategories() => [
      NoticeCategoryLook('requests', AppIcons.send, tr('Mes demandes'),
          tr('De l’envoi jusqu’au bouton Regarder')),
      NoticeCategoryLook('series', AppIcons.series, tr('Mes séries'),
          tr('Les épisodes qui viennent d’arriver')),
      NoticeCategoryLook('lists', AppIcons.lists, tr('Films et listes'),
          tr('Vos listes, les nouveautés, l’idée du soir')),
      NoticeCategoryLook('together', AppIcons.people, tr('À plusieurs'),
          tr('Séances, liens partagés, Rétro')),
      NoticeCategoryLook('account', AppIcons.shield, tr('Compte et sécurité'),
          tr('Connexions, codes, messages du serveur')),
      NoticeCategoryLook('family', AppIcons.child, tr('Famille'),
          tr('Le temps d’écran des enfants')),
      NoticeCategoryLook('admin', AppIcons.server, tr('Administration'),
          tr('Demandes à traiter, santé du serveur')),
    ];
