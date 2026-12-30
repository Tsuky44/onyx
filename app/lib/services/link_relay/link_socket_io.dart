import 'dart:io';
import 'dart:typed_data';

import 'link_socket_api.dart';

Future<LinkSocket> openLinkSocket(Uri url) async => _IoLinkSocket(
    await WebSocket.connect('$url').timeout(const Duration(seconds: 15)));

class _IoLinkSocket implements LinkSocket {
  _IoLinkSocket(this._socket);

  final WebSocket _socket;

  @override
  Stream<Uint8List> get letters => _socket
      .where((message) => message is List<int>)
      .map((message) => Uint8List.fromList(message as List<int>));

  @override
  void send(String text) => _socket.add(text);

  @override
  Future<void> close() => _socket.close();
}
