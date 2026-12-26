/// L'accès à `webapis.avplay` et la lecture brute de ses pistes, à part de la
/// session qui s'en sert. Ce que ces pistes veulent dire est dans
/// `tizen_avplay_parser.dart`, testable sans téléviseur.
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';

/// Le lecteur matériel du téléviseur, ou null hors d'un Samsung.
JSObject? avPlayObject() {
  try {
    final webapis = globalContext.getProperty('webapis'.toJS);
    if (webapis == null || webapis.isUndefinedOrNull) return null;
    final av = (webapis as JSObject).getProperty('avplay'.toJS);
    if (av == null || av.isUndefinedOrNull) return null;
    return av as JSObject;
  } catch (error) {
    debugPrint('TizenAVPlay: accès webapis.avplay impossible ($error)');
    return null;
  }
}

/// Les pistes de `getTotalTrackInfo()`, telles qu'AVPlay les donne.
List<Map<String, Object?>> readAvPlayTracks(JSObject av) {
  final result = av.callMethod('getTotalTrackInfo'.toJS);
  if (result == null || result.isUndefinedOrNull) return const [];
  final list = result as JSObject;
  final rawLength = list.getProperty('length'.toJS);
  final length = rawLength != null && !rawLength.isUndefinedOrNull
      ? (rawLength as JSNumber).toDartInt
      : 0;
  final out = <Map<String, Object?>>[];
  for (var i = 0; i < length; i++) {
    final item = list.getProperty(i.toJS);
    if (item == null || item.isUndefinedOrNull) continue;
    final obj = item as JSObject;
    out.add({
      'type': obj.getProperty('type'.toJS)?.dartify(),
      'index': obj.getProperty('index'.toJS)?.dartify(),
      'extra_info': obj.getProperty('extra_info'.toJS)?.dartify(),
    });
  }
  return out;
}
