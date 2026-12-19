import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab4/data/api/chat_socket.dart';
import 'package:lab4/data/api/image_downloader.dart';
import 'package:lab4/data/models/chat_message.dart';
import 'package:lab4/data/notifications/chat_notifier.dart';
import 'package:lab4/data/storage/auth_storage.dart';
import 'package:lab4/data/storage/draft_storage.dart';
import 'package:lab4/data/storage/image_cache_store.dart';
import 'package:lab4/data/storage/message_cache_store.dart';
import 'package:lab4/data/storage/notification_store.dart';
import 'package:lab4/data/storage/outgoing_storage.dart';
import 'package:lab4/state/session.dart';
import 'package:lab4/state/workspace.dart';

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

/// Локальные уведомления в памяти.
class FakeChatNotifier implements ChatNotifier {
  FakeChatNotifier({this.permissionGranted = true});

  bool permissionGranted;
  bool permissionAsked = false;
  final List<FakeNotification> shown = [];
  final List<int> cancelled = [];
  int cancelAllCount = 0;
  final List<Map<String, String>> channels = [];
  String? launchPayload;
  final _taps = StreamController<String>.broadcast();

  @override
  Future<void> init() async {}

  @override
  Future<bool> ensurePermission() async {
    permissionAsked = true;
    return permissionGranted;
  }

  @override
  Future<void> configureChannel({
    required String id,
    required String name,
    required String description,
  }) async {
    channels.add({'id': id, 'name': name, 'description': description});
  }

  @override
  Future<void> show({
    required int id,
    required String channelId,
    required String title,
    required String body,
    required String payload,
  }) async {
    if (!permissionGranted) return;
    shown.add(
      FakeNotification(
        id: id,
        channelId: channelId,
        title: title,
        body: body,
        payload: payload,
      ),
    );
  }

  @override
  Future<void> cancel(int id) async {
    cancelled.add(id);
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCount++;
    shown.clear();
  }

  @override
  Stream<String> get taps => _taps.stream;

  void tap(String payload) => _taps.add(payload);

  @override
  Future<String?> consumeLaunchPayload() async => launchPayload;

  void dispose() => _taps.close();
}

class FakeNotification {
  const FakeNotification({
    required this.id,
    required this.channelId,
    required this.title,
    required this.body,
    required this.payload,
  });

  final int id;
  final String channelId;
  final String title;
  final String body;
  final String payload;
}

/// Загрузчик картинок в памяти.
class FakeImageDownloader implements ImageDownloader {
  final Map<String, Uint8List> files = {};
  final List<String> requested = [];
  ApiException? error;

  @override
  Future<Uint8List> download(String url) async {
    requested.add(url);
    final err = error;
    if (err != null) throw err;
    final data = files[url];
    if (data != null) return data;
    // По умолчанию — валидный PNG 1x1 (декодируется Image.memory).
    return kTinyPng;
  }
}

/// Валидный PNG 1x1 (прозрачный пиксель).
final Uint8List kTinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

/// Контейнер для тестов рабочего пространства авторизованного пользователя.
ProviderContainer authedContainer(
  FakeChatApi api, {
  String username = 'u',
  DraftStorage? drafts,
  OutgoingStorage? outgoing,
  ChatSocket Function()? socketFactory,
  AuthStorage? auth,
  MessageCacheStore? cache,
  ImageCacheStore? imageCache,
  NotificationStore? notificationStore,
  FakeChatNotifier? notifier,
  ImageDownloader? downloader,
}) {
  final container = ProviderContainer(
    overrides: [
      authStorageProvider.overrideWithValue(auth ?? MemoryAuth()),
      chatApiProvider.overrideWithValue(api),
      draftStorageProvider.overrideWithValue(drafts ?? MemoryDraftStorage()),
      outgoingStorageProvider.overrideWithValue(
        outgoing ?? MemoryOutgoingStorage(),
      ),
      notificationStoreProvider.overrideWithValue(
        notificationStore ?? MemoryNotificationStore(),
      ),
      messageCacheProvider.overrideWithValue(cache ?? MemoryMessageCacheStore()),
      imageCacheProvider.overrideWithValue(
        imageCache ?? MemoryImageCacheStore(),
      ),
      chatNotifierProvider.overrideWithValue(notifier ?? FakeChatNotifier()),
      imageDownloaderProvider.overrideWithValue(
        downloader ?? FakeImageDownloader(),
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

/// Контейнер с настоящим SessionController (для тестов входа/выхода).
ProviderContainer authedContainerWithSession(
  FakeChatApi api,
  AuthStorage auth, {
  DraftStorage? drafts,
  OutgoingStorage? outgoing,
  NotificationStore? notificationStore,
  MessageCacheStore? cache,
  ImageCacheStore? imageCache,
  FakeChatNotifier? notifier,
}) {
  final container = ProviderContainer(
    overrides: [
      authStorageProvider.overrideWithValue(auth),
      chatApiProvider.overrideWithValue(api),
      draftStorageProvider.overrideWithValue(drafts ?? MemoryDraftStorage()),
      outgoingStorageProvider.overrideWithValue(
        outgoing ?? MemoryOutgoingStorage(),
      ),
      notificationStoreProvider.overrideWithValue(
        notificationStore ?? MemoryNotificationStore(),
      ),
      messageCacheProvider.overrideWithValue(cache ?? MemoryMessageCacheStore()),
      imageCacheProvider.overrideWithValue(
        imageCache ?? MemoryImageCacheStore(),
      ),
      chatNotifierProvider.overrideWithValue(notifier ?? FakeChatNotifier()),
      imageDownloaderProvider.overrideWithValue(FakeImageDownloader()),
      socketFactoryProvider.overrideWithValue(NullSocket.new),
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
