import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab3/data/api/chat_socket.dart';
import 'package:lab3/data/models/chat_message.dart';
import 'package:lab3/data/storage/auth_storage.dart';
import 'package:lab3/data/storage/draft_storage.dart';
import 'package:lab3/data/storage/outgoing_storage.dart';
import 'package:lab3/state/session.dart';
import 'package:lab3/state/workspace.dart';

import 'fakes.dart';

export 'fakes.dart';

/// Хранилище авторизации в памяти (для тестов).
class MemoryAuth implements AuthStorage {
  MemoryAuth({this.initial});

  Credentials? initial;

  @override
  Future<Credentials?> read() async => initial;

  @override
  Future<void> save(Credentials credentials) async => initial = credentials;

  @override
  Future<void> clear() async => initial = null;
}

/// Фейковая сессия: сразу авторизован под [username]. Каждый build() даёт
/// новый экземпляр состояния, чтобы инвалидация провайдера уведомляла
/// зависимые провайдеры (в реальности состояние тоже новое).
class FakeSession extends SessionController {
  FakeSession(this.initial);

  final SessionState initial;

  @override
  SessionState build() {
    final s = initial;
    return s is SessionAuthorized
        ? SessionAuthorized(username: s.username, token: s.token)
        : s;
  }
}

/// WebSocket, который ничего не делает.
class NullSocket implements ChatSocket {
  final _controller = StreamController<ChatSocketEvent>.broadcast();
  final List<String> typing = [];
  bool disposed = false;
  String? connectedUsername;
  String? connectedToken;

  @override
  Stream<ChatSocketEvent> get events => _controller.stream;

  @override
  void connect({
    required String baseWsUrl,
    required String username,
    required String token,
  }) {
    connectedUsername = username;
    connectedToken = token;
  }

  @override
  void sendTyping(String chat) => typing.add('start:$chat');

  @override
  void sendEndTyping() => typing.add('end');

  @override
  void dispose() {
    disposed = true;
    _controller.close();
  }

  void emit(ChatSocketEvent event) => _controller.add(event);
}

/// Контейнер для тестов рабочего пространства авторизованного пользователя.
ProviderContainer authedContainer(
  FakeChatApi api, {
  String username = 'u',
  DraftStorage? drafts,
  OutgoingStorage? outgoing,
  ChatSocket Function()? socketFactory,
  AuthStorage? auth,
}) {
  final container = ProviderContainer(
    overrides: [
      authStorageProvider.overrideWithValue(auth ?? MemoryAuth()),
      chatApiProvider.overrideWithValue(api),
      draftStorageProvider.overrideWithValue(drafts ?? MemoryDraftStorage()),
      outgoingStorageProvider.overrideWithValue(
        outgoing ?? MemoryOutgoingStorage(),
      ),
      sessionControllerProvider.overrideWith(
        () => FakeSession(SessionAuthorized(username: username, token: 'tok')),
      ),
      if (socketFactory != null)
        socketFactoryProvider.overrideWithValue(socketFactory),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<void> settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

HistoryPage pageOf(List<int> ids, {bool hasMore = false, String prefix = 'm'}) =>
    page(ids, hasMore: hasMore, prefix: prefix);
