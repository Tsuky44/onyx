import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/server_account.dart';

/// Les comptes qu'on a quittés sur cet appareil, gardés de quoi ouvrir une
/// seule chose : la notification « Nouveau mot de passe » qu'un administrateur
/// leur envoie (ADR
/// 2026-12-26-fytroz-un-administrateur-relance-un-mot-de-passe).
///
/// L'adresse et le nom, sans jeton : le message du téléphone ne dit que
/// l'identifiant du compte, et le carnet l'a oublié.
abstract final class SignedOutAccounts {
  static const _key = 'onyx_signed_out_v1';

  /// Aussi longtemps que le serveur (`push.SignedOutLife`).
  static const life = Duration(days: 90);

  static Future<List<ServerAccount>> load({DateTime? now}) async => [
        for (final (account, _) in await _read(now ?? DateTime.now())) account,
      ];

  static Future<ServerAccount?> find(String id) async {
    for (final account in await load()) {
      if (account.id == id) return account;
    }
    return null;
  }

  static Future<void> remember(ServerAccount account, {DateTime? now}) async {
    final at = now ?? DateTime.now();
    await _write([
      for (final entry in await _read(at))
        if (entry.$1.id != account.id) entry,
      (account, at),
    ]);
  }

  /// Le compte est revenu : il n'est plus déconnecté.
  static Future<void> forget(String id) async {
    final known = await _read(DateTime.now());
    if (!known.any((entry) => entry.$1.id == id)) return;
    await _write([
      for (final entry in known)
        if (entry.$1.id != id) entry,
    ]);
  }

  static Future<List<(ServerAccount, DateTime)>> _read(DateTime now) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return const [];
    try {
      return [
        for (final entry
            in (jsonDecode(raw) as List).cast<Map<String, dynamic>>())
          if (DateTime.fromMillisecondsSinceEpoch(entry['at'] as int)
              case final at when now.difference(at) < life)
            (
              ServerAccount.fromJson(entry['account'] as Map<String, dynamic>),
              at,
            ),
      ];
    } on Object catch (error) {
      // Liste perdue : il reste le lien que l'administrateur peut envoyer.
      debugPrint('SignedOutAccounts: illisible ($error)');
      return const [];
    }
  }

  static Future<void> _write(List<(ServerAccount, DateTime)> entries) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode([
        for (final (account, at) in entries)
          {'account': account.toJson(), 'at': at.millisecondsSinceEpoch},
      ]),
    );
  }
}
