import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'link_socket_api.dart';

Future<LinkSocket> openLinkSocket(Uri url) async {
  final socket = web.WebSocket('$url')..binaryType = 'arraybuffer';
  final opened = Completer<void>();
  final letters = StreamController<Uint8List>();

  socket.onopen = ((web.Event _) {
    if (!opened.isCompleted) opened.complete();
  }).toJS;
  socket.onmessage = ((web.MessageEvent event) {
    final data = event.data;
    if (data != null && data.instanceOfString('ArrayBuffer')) {
      letters.add((data as JSArrayBuffer).toDart.asUint8List());
    }
  }).toJS;
  // Une page n'apprend jamais pourquoi : `error` ne dit rien, et `close` suit.
  socket.onclose = ((web.CloseEvent _) {
    if (!opened.isCompleted) {
      opened.completeError(StateError('link relay closed'));
    }
    unawaited(letters.close());
  }).toJS;

  try {
    await opened.future.timeout(const Duration(seconds: 15));
  } on Object {
    socket.close();
    rethrow;
  }
  return _WebLinkSocket(socket, letters.stream);
}

class _WebLinkSocket implements LinkSocket {
  _WebLinkSocket(this._socket, this.letters);

  final web.WebSocket _socket;

  @override
  final Stream<Uint8List> letters;

  @override
  void send(String text) {
    if (_socket.readyState == web.WebSocket.OPEN) _socket.send(text.toJS);
  }

  @override
  Future<void> close() async => _socket.close();
}
