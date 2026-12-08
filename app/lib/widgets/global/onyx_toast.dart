import 'package:material_ui/material_ui.dart';

import '../../services/notices/notices.dart';

// Les deux anciens noms des messages brefs, gardés pour le code écrit en
// parallèle sur d'autres branches. Ils passent par [Notices.confirm] : une
// bulle née du geste (ADR 2026-12-08-fytroz-notifications-ancrees-et-cloche).
// Le nouveau code appelle [Notices] directement.

/// Voir [Notices.confirm].
void showOnyxToast(
  BuildContext context,
  String message, {
  bool error = false,
  String? actionLabel,
  VoidCallback? onAction,
  Duration? duration,
}) {
  Notices.confirm(
    message,
    anchor: context,
    error: error,
    actionLabel: actionLabel,
    onAction: onAction,
    duration: duration,
  );
}

/// Voir [Notices.confirm]. Le messager ne sert plus : la bulle se pose sur
/// la couche des messages, qui survit à l'écran parti après un `await`.
void showOnyxToastOn(
  ScaffoldMessengerState messenger,
  String message, {
  bool error = false,
  String? actionLabel,
  VoidCallback? onAction,
  Duration? duration,
}) {
  Notices.confirm(
    message,
    error: error,
    actionLabel: actionLabel,
    onAction: onAction,
    duration: duration,
  );
}
