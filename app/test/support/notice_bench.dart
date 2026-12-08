import 'package:onyx/services/notices/notice.dart';
import 'package:onyx/services/notices/notice_history_store.dart';
import 'package:onyx/services/notices/notices.dart';

/// Les écrans disent leurs messages à `NoticeCenter.instance` (ADR
/// 2026-12-08-fytroz-notifications-ancrees-et-cloche) ; un banc sans
/// `NoticeLayer` ne les dessine pas, il les lit ici.
abstract final class NoticeBench {
  /// Un service neuf, à poser dans `setUp` : la bulle d'un test précédent ne
  /// répond pas à la place de celle du test, et rien ne s'écrit sur disque.
  static void reset() =>
      NoticeCenter.instance = NoticeCenter(store: MemoryNoticeHistoryStore());

  /// La bulle du moment, s'il y en a une.
  static Notice? get shown => NoticeCenter.instance.confirmation?.notice;

  /// Son texte.
  static String? get message => shown?.message;

  /// La dernière ligne rangée dans la cloche.
  static String? get announced {
    final history = NoticeCenter.instance.history;
    return history.isEmpty ? null : history.first.message;
  }
}
