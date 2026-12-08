import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../models/server_capabilities.dart';
import '../models/server_account.dart';

/// Ce qu'un sondage a constaté d'un serveur : s'il répond, en combien de
/// temps, et quelle version il annonce.
@immutable
class ServerStatus {
  const ServerStatus({
    required this.online,
    required this.checkedAt,
    this.latency,
    this.version,
  });

  final bool online;
  final DateTime checkedAt;

  /// Le temps de réponse de `/api/ping`, quand il a répondu.
  final Duration? latency;

  /// Null pour un serveur d'avant l'annonce de sa version.
  final String? version;
}

/// Sonde un serveur à son adresse. Remplacé dans les tests, qui n'ont pas de
/// réseau.
typedef ServerProbe = Future<ServerStatus> Function(String url);

/// L'état des serveurs du carnet, vu de cet appareil.
///
/// [ServerReachability] ne répond que pour le serveur actif, parce que c'est
/// lui qui décide de toute l'app. Les écrans qui montrent *tous* les serveurs
/// (le menu du compte déplié, le centre des serveurs) veulent savoir, avant
/// de cliquer, lequel répond : le sélecteur d'avant ne le disait qu'après
/// une bascule ratée.
///
/// Un sondage par adresse, gardé [maxAge] : ouvrir et refermer le menu ne
/// repart pas sur le réseau à chaque fois. Rien ne sonde tant qu'aucun écran
/// ne le demande ([refresh]).
class ServerStatusBoard extends ChangeNotifier {
  ServerStatusBoard(
      {ServerProbe? probe, this.maxAge = const Duration(seconds: 30)})
      : _probe = probe ?? _pingProbe;

  /// Celui de l'app. Les tests le remplacent par un tableau à sonde factice.
  static ServerStatusBoard shared = ServerStatusBoard();

  final ServerProbe _probe;
  final Duration maxAge;
  final Map<String, ServerStatus> _statuses = {};
  final Set<String> _inFlight = {};

  /// Le dernier état constaté pour [url], ou nul tant qu'aucun sondage n'a
  /// abouti.
  ServerStatus? statusOf(String url) =>
      _statuses[ServerAccount.normalizeUrl(url)];

  /// Vrai pendant le premier sondage de [url] : de quoi dire « vérification… »
  /// plutôt que « hors ligne ».
  bool isChecking(String url) =>
      _inFlight.contains(ServerAccount.normalizeUrl(url)) &&
      statusOf(url) == null;

  /// Sonde les adresses dont l'état manque ou a vieilli. [force] les sonde
  /// toutes, pour « Réessayer ».
  void refresh(Iterable<String> urls, {bool force = false}) {
    final now = DateTime.now();
    for (final raw in urls) {
      final url = ServerAccount.normalizeUrl(raw);
      if (url.isEmpty || _inFlight.contains(url)) continue;
      final known = _statuses[url];
      if (!force && known != null && now.difference(known.checkedAt) < maxAge) {
        continue;
      }
      _inFlight.add(url);
      unawaited(_run(url));
    }
    // Pas de notification ici : un écran appelle [refresh] en se
    // construisant, et lit [isChecking] juste après. Seule la réponse
    // prévient.
  }

  Future<void> _run(String url) async {
    ServerStatus status;
    try {
      status = await _probe(url);
    } catch (_) {
      // Une sonde qui lève dit la même chose qu'un serveur qui ne répond pas :
      // l'écran l'affiche hors ligne, et le prochain [refresh] retentera.
      status = ServerStatus(online: false, checkedAt: DateTime.now());
    }
    _inFlight.remove(url);
    _statuses[url] = status;
    notifyListeners();
  }

  /// Un client à part, aux délais courts : c'est une question qui doit
  /// conclure vite, pas un appel qui doit aboutir (même choix que
  /// [ServerReachability]).
  static final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 4),
    receiveTimeout: const Duration(seconds: 4),
  ));

  static Future<ServerStatus> _pingProbe(String url) async {
    final watch = Stopwatch()..start();
    try {
      final response = await _dio.get<dynamic>('$url/api/ping');
      watch.stop();
      final online = (response.statusCode ?? 0) < 500;
      return ServerStatus(
        online: online,
        checkedAt: DateTime.now(),
        latency: online ? watch.elapsed : null,
        version: ServerCapabilities.tryParse(response.data)?.version,
      );
    } on DioException {
      return ServerStatus(online: false, checkedAt: DateTime.now());
    }
  }
}
