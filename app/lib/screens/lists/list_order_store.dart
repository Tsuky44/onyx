import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'list_detail_view.dart';

/// Le tri que chaque liste retient, sur cet appareil : on range une saga dans
/// l'ordre de la liste et ses envies par date d'ajout, sans le redire à chaque
/// ouverture.
///
/// Un réglage de l'affichage, pas de la liste : il reste ici et ne monte pas au
/// serveur, où l'ordre choisi à la main, lui, est commun à tous. Rangé par
/// serveur, parce qu'un numéro de liste ne vaut que chez le sien.
abstract final class ListOrderStore {
  static const String _prefix = 'list_order/';

  /// Au-delà, les listes triées le plus anciennement retrouvent l'ordre par
  /// défaut : les préférences ne gardent pas une ligne par liste supprimée.
  static const int _max = 200;

  static Future<Map<String, String>> _read(
      SharedPreferences prefs, String key) async {
    final raw = prefs.getString(key);
    if (raw == null) return {};
    final decoded = jsonDecode(raw);
    return decoded is Map
        ? {for (final e in decoded.entries) '${e.key}': '${e.value}'}
        : {};
  }

  /// Le tri retenu pour la liste [listId] du serveur [server], null si elle
  /// n'a jamais été triée.
  static Future<WatchListOrder?> read(String server, int listId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = await _read(prefs, '$_prefix$server');
      return WatchListOrder.tryParse(saved['$listId']);
    } catch (error) {
      // Sans préférences lisibles, la liste s'ouvre dans l'ordre par défaut.
      debugPrint('ListOrderStore: lecture impossible ($error)');
      return null;
    }
  }

  static Future<void> write(
      String server, int listId, WatchListOrder order) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = '$_prefix$server';
      final saved = await _read(prefs, key);
      // Retirée puis remise : la dernière liste triée est la dernière de la
      // table, la plus ancienne en sort la première.
      saved.remove('$listId');
      if (order != WatchListOrder.initial) saved['$listId'] = order.encode();
      while (saved.length > _max) {
        saved.remove(saved.keys.first);
      }
      await prefs.setString(key, jsonEncode(saved));
    } catch (error) {
      // Le tri vaut quand même pour cette ouverture de la liste.
      debugPrint('ListOrderStore: écriture impossible ($error)');
    }
  }
}
