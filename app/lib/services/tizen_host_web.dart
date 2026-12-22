import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

/// Implémentation navigateur de [TizenHost] — voir `tizen_host.dart`.
abstract final class TizenHost {
  static String? _savedHtmlBackground;
  static String? _savedBodyBackground;

  /// Vrai quand le téléviseur expose `window.webapis.avplay` (`$WEBAPIS`).
  static bool get hasAvPlay {
    try {
      final webapis = _globalObject('webapis');
      if (webapis == null) return false;
      final avplay = webapis.getProperty('avplay'.toJS);
      return avplay != null && !avplay.isUndefinedOrNull;
    } catch (error) {
      debugPrint('TizenHost: détection AVPlay impossible ($error)');
      return false;
    }
  }

  /// Nom du modèle lu depuis `webapis.productinfo` (ex. « Samsung QN90C »).
  static String? readDeviceName() {
    try {
      final webapis = _globalObject('webapis');
      if (webapis == null) return null;
      final info = webapis.getProperty('productinfo'.toJS);
      if (info == null || info.isUndefinedOrNull) return null;
      final infoObj = info as JSObject;
      String? model;
      if (infoObj.has('getRealModel')) {
        model = (infoObj.callMethod('getRealModel'.toJS) as JSString?)?.toDart;
      }
      if (model == null || model.trim().isEmpty) {
        if (infoObj.has('getModel')) {
          model = (infoObj.callMethod('getModel'.toJS) as JSString?)?.toDart;
        }
      }
      final trimmed = model?.trim() ?? '';
      if (trimmed.isEmpty) return null;
      return trimmed.toLowerCase().startsWith('samsung')
          ? trimmed
          : 'Samsung $trimmed';
    } catch (error) {
      debugPrint('TizenHost: lecture du modèle impossible ($error)');
      return null;
    }
  }

  /// Rend le fond du document transparent pendant qu'AVPlay dessine dans le
  /// plan vidéo matériel situé sous la page web, puis restaure le fond d'origine.
  static void setVideoPlaneTransparent(bool transparent) {
    final html = web.document.documentElement as web.HTMLElement?;
    final body = web.document.body;
    if (transparent) {
      _savedHtmlBackground ??= html?.style.backgroundColor ?? '';
      _savedBodyBackground ??= body?.style.backgroundColor ?? '';
      html?.style.backgroundColor = 'transparent';
      body?.style.backgroundColor = 'transparent';
      return;
    }
    if (_savedHtmlBackground != null) {
      html?.style.backgroundColor = _savedHtmlBackground!;
      _savedHtmlBackground = null;
    }
    if (_savedBodyBackground != null) {
      body?.style.backgroundColor = _savedBodyBackground!;
      _savedBodyBackground = null;
    }
  }

  /// Ferme proprement l'application sur Samsung Tizen après confirmation
  /// utilisateur (exigence QA du Samsung TV Store sur la touche Retour racine).
  static void exitApp() {
    try {
      final tizen = _globalObject('tizen');
      final application = tizen?.getProperty('application'.toJS);
      if (application != null && !application.isUndefinedOrNull) {
        final current =
            (application as JSObject).callMethod('getCurrentApplication'.toJS);
        if (current != null && !current.isUndefinedOrNull) {
          (current as JSObject).callMethod('exit'.toJS);
          return;
        }
      }
    } catch (error) {
      debugPrint('TizenHost: tizen.application.exit() indisponible ($error)');
    }
    try {
      web.window.close();
    } catch (error) {
      debugPrint('TizenHost: window.close() refusé ($error)');
    }
  }

  /// Vrai quand `tizen_keyboard.js` a installé sa saisie (Tizen seulement).
  static bool get hasKeyboard =>
      globalContext.getProperty(_keyboard.toJS) != null;

  static void openKeyboard({
    required String value,
    required String type,
    required String label,
    required bool multiline,
    required void Function(String value, bool submitted) onClose,
  }) {
    void closed(JSString text, JSBoolean submitted) =>
        onClose(text.toDart, submitted.toDart);
    globalContext.callMethodVarArgs(_keyboard.toJS, [
      value.toJS,
      type.toJS,
      label.toJS,
      multiline.toJS,
      closed.toJS,
    ]);
  }

  static const _keyboard = 'onyxTizenKeyboard';

  static JSObject? _globalObject(String name) {
    final value = globalContext.getProperty(name.toJS);
    if (value == null || value.isUndefinedOrNull) return null;
    return value as JSObject;
  }
}
