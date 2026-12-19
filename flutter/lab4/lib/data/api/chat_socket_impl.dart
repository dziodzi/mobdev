import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/chat_message.dart';
import 'chat_socket.dart';

/// Реализация поверх `wss://host/ws/user?token=...`.
class WebChatSocket implements ChatSocket {
  WebChatSocket();

  final _controller = StreamController<ChatSocketEvent>.broadcast();
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _reconnectTimer;
  bool _disposed = false;
  String? _baseWsUrl;
  String? _username;
  String? _token;

  @override
  Stream<ChatSocketEvent> get events => _controller.stream;

  @override
  void connect({
    required String baseWsUrl,
    required String username,
    required String token,
  }) {
    _baseWsUrl = baseWsUrl;
    _username = username;
    _token = token;
    _open();
  }

  void _open() {
    if (_disposed) return;
    final wsUrl = _baseWsUrl;
    final username = _username;
    final token = _token;
    if (wsUrl == null || username == null || token == null) return;
    final base = wsUrl.endsWith('/')
        ? wsUrl.substring(0, wsUrl.length - 1)
        : wsUrl;
    final uri = Uri.parse(
      '$base/ws/${Uri.encodeComponent(username)}'
      '?token=${Uri.encodeQueryComponent(token)}',
    );
    try {
      final channel = WebSocketChannel.connect(uri);
      _channel = channel;
      // Ошибка установки соединения приходит не в поток, а в ready: без
      // обработчика она становится необработанным исключением.
      unawaited(
        channel.ready.then<void>(
          (_) {
            if (_disposed || !identical(_channel, channel)) return;
            if (!_controller.isClosed) {
              _controller.add(const ConnectionStateEvent(true));
            }
          },
          onError: (Object _) {
            if (_disposed || !identical(_channel, channel)) return;
            _onDone();
          },
        ),
      );
      _subscription = channel.stream.listen(
        _onData,
        onDone: _onDone,
        onError: (_) => _onDone(),
        cancelOnError: false,
      );
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _onData(dynamic raw) {
    if (_disposed) return;
    try {
      final decoded = jsonDecode(raw.toString());
      if (decoded is! Map) return;
      final newMsg = decoded['NewMessage'];
      if (newMsg is Map && newMsg['msg'] is Map) {
        final message = ChatMessage.fromJson(
          Map<String, dynamic>.from(newMsg['msg'] as Map),
        );
        if (!_controller.isClosed) _controller.add(NewMessageEvent(message));
      }
    } catch (_) {
      // Некорректный кадр игнорируется.
    }
  }

  void _onDone() {
    _subscription?.cancel();
    _subscription = null;
    _channel = null;
    if (!_controller.isClosed) {
      _controller.add(const ConnectionStateEvent(false));
    }
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_disposed) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 3), () {
      if (!_disposed && _channel == null) _open();
    });
  }

  @override
  void sendTyping(String chat) {
    _send({
      'StartTyping': {'chat': chat},
    });
  }

  @override
  void sendEndTyping() {
    _send({'EndTyping': {}});
  }

  void _send(Map<String, dynamic> payload) {
    try {
      _channel?.sink.add(jsonEncode(payload));
    } catch (_) {
      // Соединения нет — просто игнорируем.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _subscription?.cancel();
    _channel?.sink.close();
    _channel = null;
    _controller.close();
  }
}
