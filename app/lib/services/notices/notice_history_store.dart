import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'notice.dart';

/// Où la cloche range son historique, par compte.
///
/// Par compte, parce que deux personnes d'un foyer se succèdent sur la même
/// télé (ADR-0043) : « Dune est disponible » est la demande de l'une.
abstract class NoticeHistoryStore {
  Future<List<NoticeEntry>> read(String account);
  Future<void> write(String account, List<NoticeEntry> entries);
}

class PrefsNoticeHistoryStore implements NoticeHistoryStore {
  const PrefsNoticeHistoryStore();

  static const String _prefix = 'notice_history:';

  @override
  Future<List<NoticeEntry>> read(String account) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefix$account');
      if (raw == null) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final item in decoded)
          if (NoticeEntry.fromJson(item) case final entry?) entry,
      ];
    } catch (error) {
      // Un historique illisible repart vide : la cloche est un rappel, pas
      // une archive.
      debugPrint('NoticeHistoryStore: historique illisible ($error)');
      return const [];
    }
  }

  @override
  Future<void> write(String account, List<NoticeEntry> entries) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_prefix$account',
        jsonEncode([for (final entry in entries) entry.toJson()]),
      );
    } catch (error) {
      // Rien à rattraper : la ligne reste dans la cloche jusqu'à la
      // fermeture de l'app.
      debugPrint('NoticeHistoryStore: écriture impossible ($error)');
    }
  }
}

/// Pour les tests : rien ne sort de la mémoire.
class MemoryNoticeHistoryStore implements NoticeHistoryStore {
  final Map<String, List<NoticeEntry>> saved = {};

  @override
  Future<List<NoticeEntry>> read(String account) async =>
      saved[account] ?? const [];

  @override
  Future<void> write(String account, List<NoticeEntry> entries) async =>
      saved[account] = List.of(entries);
}
