// Google Cast derrière un import conditionnel : le Dart de flutter_chrome_cast
// importe `dart:io`, que le web ne compile pas. Le web n'a donc qu'un talon qui
// ne trouve aucun Chromecast.
export 'google_cast_backend_stub.dart'
    if (dart.library.io) 'google_cast_backend_io.dart';
