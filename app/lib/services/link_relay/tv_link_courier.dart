import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../models/device_pairing.dart';
import '../api_client.dart';
import '../tv_link_delivery.dart';
import '../tv_offer.dart';

/// Ce qu'a donné l'essai par le réseau local.
enum LocalDelivery { delivered, refused, timedOut, unreachable }

/// Ce qu'a donné le dépôt au passage.
enum RelayDelivery {
  /// L'écran écoutait : il a le message.
  delivered,

  /// L'écran n'écoutait pas encore : le message l'attend quelques minutes.
  waiting,

  /// Ce code a déjà servi.
  used,

  /// Le passage ne répond pas, ou a atteint son quota du jour.
  unavailable,
}

/// Le téléphone porte sa session à l'écran dont il a lu le QR (ADR-0007), par
/// le réseau local puis, sur accord, par le passage.
class TvLinkCourier {
  TvLinkCourier(
    this._api,
    this.offer, {
    required this.alive,
    Dio? device,
    Dio? relay,
  })  : _device = device ?? _bare(const Duration(seconds: 5)),
        _relay = relay ?? _bare(const Duration(seconds: 10));

  final ApiClient _api;
  final TvOffer offer;

  /// Faux quand l'écran est parti : on n'envoie plus une session.
  final bool Function() alive;

  /// Des clients nus : ces requêtes ne vont pas au serveur, donc ni l'adresse,
  /// ni les en-têtes, ni le jeton de l'app ne s'y appliquent.
  final Dio _device;
  final Dio _relay;

  DeviceSession? _session;

  static Dio _bare(Duration connect) => Dio(BaseOptions(
        connectTimeout: connect,
        receiveTimeout: const Duration(seconds: 10),
        // La réponse de l'autre se lit : un refus est un message à montrer,
        // pas une exception.
        validateStatus: (_) => true,
      ));

  Future<DeviceSession> _mint() async =>
      _session ??= await _api.createDeviceSession();

  /// Essaie les adresses locales de l'offre. Lève ce que le serveur du
  /// téléphone répond quand il ne peut pas ouvrir de session.
  Future<LocalDelivery> deliverLocally() async {
    if (offer.endpoints.isEmpty) return LocalDelivery.unreachable;
    final session = await _mint();
    final data = {
      'code': offer.code,
      'server': _api.baseUrl,
      'token': session.token,
      'user': session.user.toJson(),
    };
    try {
      // A computer offers every address it has, likeliest first. Only silence
      // moves on to the next one: an answer, even a refusal, came from the
      // device that showed the code.
      final accepted = await TvLinkDelivery(
        endpoints: offer.endpoints,
        alive: alive,
        // Avec une autre voie derrière, inutile d'insister quinze secondes.
        window: offer.box == null
            ? const Duration(seconds: 15)
            : const Duration(seconds: 6),
        post: (endpoint) async =>
            (await _device.postUri<dynamic>(endpoint, data: data)).statusCode,
      ).run();
      return accepted ? LocalDelivery.delivered : LocalDelivery.refused;
    } on DioException catch (error) {
      return error.type == DioExceptionType.connectionTimeout ||
              error.type == DioExceptionType.receiveTimeout
          ? LocalDelivery.timedOut
          : LocalDelivery.unreachable;
    }
  }

  /// Dépose la session au passage, avec [serverUrl] pour adresse. À n'appeler
  /// qu'après l'accord de la personne : à distance, rien ne prouve que l'écran
  /// qui a montré ce code est devant elle.
  Future<RelayDelivery> deliverByRelay(String serverUrl) async {
    final box = offer.box!;
    final session = await _mint();
    if (!alive()) return RelayDelivery.unavailable;
    final sealed = box.seal({
      'server': serverUrl,
      'token': session.token,
      'user': session.user.toJson(),
    });
    // Deux essais du même message : la boîte reconnaît celui qu'elle a déjà.
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await _relay.postUri<dynamic>(
          box.depositUrl,
          data: Stream<Uint8List>.value(sealed),
          options: Options(headers: {
            Headers.contentTypeHeader: 'application/octet-stream',
            Headers.contentLengthHeader: sealed.length,
          }),
        );
        final data = response.data;
        if (response.statusCode == 200 && data is Map) {
          return data['waiting'] == true
              ? RelayDelivery.delivered
              : RelayDelivery.waiting;
        }
        return response.statusCode == 409
            ? RelayDelivery.used
            : RelayDelivery.unavailable;
      } on DioException catch (error) {
        debugPrint('TvLinkCourier: relay (${error.type})');
      }
    }
    return RelayDelivery.unavailable;
  }

  /// Ferme la session ouverte pour un écran qui ne l'aura pas. Sans quoi elle
  /// resterait valable et visible dans « Mes appareils ».
  Future<void> discard() async {
    final session = _session;
    _session = null;
    if (session == null) return;
    try {
      // Pas par [ApiClient] : il poserait le jeton du téléphone, et c'est le
      // téléphone qui serait déconnecté.
      await _device.post<void>(
        '${_api.baseUrl}/api/auth/logout',
        options: Options(headers: {'Authorization': 'Bearer ${session.token}'}),
      );
    } on DioException catch (error) {
      debugPrint('TvLinkCourier: session kept (${error.type})');
    }
  }

  void close() {
    _device.close();
    _relay.close();
  }
}
