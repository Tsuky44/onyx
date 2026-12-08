import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';

/// Le ton d'un message : la couleur de son icône, et rien d'autre.
enum NoticeTone { success, info, warning, error }

/// Ce qu'un message dit, et la réponse qu'il propose (ADR
/// 2026-12-08-fytroz-notifications-ancrees-et-cloche).
@immutable
class Notice {
  const Notice({
    required this.message,
    this.detail,
    this.tone = NoticeTone.success,
    this.actionLabel,
    this.onAction,
  });

  final String message;

  /// Une seconde ligne, plus discrète : où, ou quoi faire.
  final String? detail;
  final NoticeTone tone;

  /// Au plus une action (« Annuler », « Voir »). Sans [onAction], pas de
  /// bouton.
  final String? actionLabel;
  final VoidCallback? onAction;

  bool get hasAction => actionLabel != null && onAction != null;
}

/// Une réponse à un geste : elle naît de ce qu'on vient de toucher et ne va
/// pas dans la cloche.
@immutable
class NoticeConfirmation {
  const NoticeConfirmation({
    required this.id,
    required this.notice,
    required this.anchor,
    required this.at,
    required this.duration,
  });

  final int id;
  final Notice notice;

  /// Ce qui a été touché, dans le repère de l'écran ; nul quand on ne sait
  /// pas (message parti après la fermeture du lecteur) : la bulle se pose
  /// alors en bas de l'écran.
  final Rect? anchor;
  final DateTime at;
  final Duration duration;
}

/// Une ligne de la cloche.
@immutable
class NoticeEntry {
  const NoticeEntry({
    required this.id,
    required this.message,
    required this.at,
    this.detail,
    this.tone = NoticeTone.info,
    this.read = false,
    this.onOpen,
  });

  /// Unique dans l'historique, et stable d'un lancement à l'autre.
  final String id;
  final String message;
  final String? detail;
  final NoticeTone tone;
  final DateTime at;
  final bool read;

  /// Ce que fait la ligne touchée. Il ne survit pas au redémarrage de l'app :
  /// une fonction ne s'écrit pas dans les préférences.
  final VoidCallback? onOpen;

  NoticeEntry copyWith({bool? read}) => NoticeEntry(
        id: id,
        message: message,
        detail: detail,
        tone: tone,
        at: at,
        read: read ?? this.read,
        onOpen: onOpen,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'message': message,
        if (detail != null) 'detail': detail,
        'tone': tone.name,
        'at': at.toUtc().toIso8601String(),
        'read': read,
      };

  /// Nul pour une ligne illisible : une préférence abîmée perd une ligne,
  /// pas l'historique.
  static NoticeEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final message = json['message'];
    final at = DateTime.tryParse('${json['at']}');
    if (id is! String || message is! String || at == null) return null;
    final detail = json['detail'];
    return NoticeEntry(
      id: id,
      message: message,
      detail: detail is String ? detail : null,
      tone: NoticeTone.values.firstWhere(
        (tone) => tone.name == json['tone'],
        orElse: () => NoticeTone.info,
      ),
      at: at.toLocal(),
      read: json['read'] == true,
    );
  }
}

/// Une annonce qui file vers la cloche.
@immutable
class NoticeFlight {
  const NoticeFlight({required this.id, required this.notice});

  final int id;
  final Notice notice;
}
