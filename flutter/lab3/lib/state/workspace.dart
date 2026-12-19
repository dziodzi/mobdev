import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/api/chat_api.dart';
import '../data/api/chat_socket.dart';
import '../data/api/chat_socket_impl.dart' show WebChatSocket;
import '../data/models/chat_message.dart';
import '../data/storage/draft_storage.dart';
import '../data/storage/outgoing_storage.dart';
import 'models/outgoing_message.dart';
import 'session.dart';

/// Состояние одного канала.
class ChatViewState {
  const ChatViewState({
    this.messages = const [],
    this.outgoing = const [],
    this.loading = false,
    this.refreshing = false,
    this.loadingOlder = false,
    this.hasMore = true,
    this.loaded = false,
    this.error,
    this.olderError,
    this.refreshError,
  });

  /// Подтверждённые сервером сообщения, по возрастанию id.
  final List<ChatMessage> messages;

  /// Локальные исходящие, ещё не связанные с сервером.
  final List<OutgoingMessage> outgoing;

  final bool loading;
  final bool refreshing;
  final bool loadingOlder;
  final bool hasMore;
  final bool loaded;

  /// Ошибка первой загрузки (когда ещё нечего показывать).
  final ApiException? error;

  /// Ошибка подгрузки старых (загруженные сообщения остаются).
  final ApiException? olderError;

  /// Ошибка обновления/повторной загрузки (загруженные остаются).
  final ApiException? refreshError;

  ChatViewState copyWith({
    List<ChatMessage>? messages,
    List<OutgoingMessage>? outgoing,
    bool? loading,
    bool? refreshing,
    bool? loadingOlder,
    bool? hasMore,
    bool? loaded,
    ApiException? error,
    bool clearError = false,
    ApiException? olderError,
    bool clearOlderError = false,
    ApiException? refreshError,
    bool clearRefreshError = false,
  }) => ChatViewState(
    messages: messages ?? this.messages,
    outgoing: outgoing ?? this.outgoing,
    loading: loading ?? this.loading,
    refreshing: refreshing ?? this.refreshing,
    loadingOlder: loadingOlder ?? this.loadingOlder,
    hasMore: hasMore ?? this.hasMore,
    loaded: loaded ?? this.loaded,
    error: clearError ? null : (error ?? this.error),
    olderError: clearOlderError ? null : (olderError ?? this.olderError),
    refreshError: clearRefreshError ? null : (refreshError ?? this.refreshError),
  );
}

/// Всё, что пользователь видит после входа. Создаётся на сессию.
class WorkspaceState {
  const WorkspaceState({
    this.channels = const [],
    this.channelsLoading = false,
    this.channelsLoaded = false,
    this.channelsError,
    this.chats = const {},
    this.drafts = const {},
    this.selectedChat,
    this.openImage,
    this.connectionLost = false,
  });

  final List<String> channels;
  final bool channelsLoading;
  final bool channelsLoaded;
  final ApiException? channelsError;
  final Map<String, ChatViewState> chats;
  final Map<String, String> drafts;

  /// Выбранный канал (ландшафт/планшет).
  final String? selectedChat;

  /// Ссылка на открытое на весь экран изображение.
  final String? openImage;

  /// Нет соединения WebSocket: новые сообщения могут не приходить.
  final bool connectionLost;

  WorkspaceState copyWith({
    List<String>? channels,
    bool? channelsLoading,
    bool? channelsLoaded,
    ApiException? channelsError,
    bool clearChannelsError = false,
    Map<String, ChatViewState>? chats,
    Map<String, String>? drafts,
    String? selectedChat,
    bool clearSelectedChat = false,
    String? openImage,
    bool clearOpenImage = false,
    bool? connectionLost,
  }) => WorkspaceState(
    channels: channels ?? this.channels,
    channelsLoading: channelsLoading ?? this.channelsLoading,
    channelsLoaded: channelsLoaded ?? this.channelsLoaded,
    channelsError: clearChannelsError
        ? null
        : (channelsError ?? this.channelsError),
    chats: chats ?? this.chats,
    drafts: drafts ?? this.drafts,
    selectedChat: clearSelectedChat ? null : (selectedChat ?? this.selectedChat),
    openImage: clearOpenImage ? null : (openImage ?? this.openImage),
    connectionLost: connectionLost ?? this.connectionLost,
  );
}

/// Фабрика WebSocket (переопределяется в `main()` и тестах).
final socketFactoryProvider = Provider<ChatSocket Function()>((ref) {
  return () => WebChatSocket();
});

/// Адрес WebSocket (переопределяется в `main()`).
final wsBaseUrlProvider = Provider<String>((ref) => 'wss://faerytea.name');

/// Всё состояние авторизованного пользователя: каналы, сообщения по
/// каналам, черновики, исходящие сообщения, открытое изображение.
///
/// Живёт одну сессию: при выходе и входе под другим пользователем
/// `build()` вызывается заново (провайдер следит за сессией), состояние
/// и все незавершённые операции прошлой сессии сбрасываются.
class WorkspaceNotifier extends Notifier<WorkspaceState> {
  WorkspaceNotifier();

  String username = '';
  late ChatApi _api;
  late DraftStorage _draftStorage;
  late OutgoingStorage _outgoingStorage;
  late void Function() _onUnauthorized;

  final Map<String, int> _generations = {};
  final Set<String> _loadingChannels = {};
  final Set<String> _loadingOlder = {};
  final Set<String> _refreshing = {};
  final Set<String> _sending = {};
  final Map<String, OutgoingMessage> _inflight = {};
  final Map<String, double> _scrollOffsets = {};

  bool _disposed = false;
  Timer? _draftDebounce;
  int _channelGeneration = 0;
  int _epoch = 0;
  static const _draftDebounceDuration = Duration(milliseconds: 300);

  @override
  WorkspaceState build() {
    ref.onDispose(() {
      _disposed = true;
      _draftDebounce?.cancel();
    });
    final session = ref.watch(sessionControllerProvider);
    username = session is SessionAuthorized ? session.username : '';
    _api = ref.watch(chatApiProvider);
    _draftStorage = ref.watch(draftStorageProvider);
    _outgoingStorage = ref.watch(outgoingStorageProvider);
    final controller = ref.read(sessionControllerProvider.notifier);
    _onUnauthorized = () => unawaited(controller.expire());

    // Новое поколение: ответы прошлой сессии/прошлого входа отбрасываются.
    _epoch++;
    _channelGeneration++;
    _generations.clear();
    _loadingChannels.clear();
    _loadingOlder.clear();
    _refreshing.clear();
    _sending.clear();
    _inflight.clear();
    _scrollOffsets.clear();
    _draftDebounce?.cancel();
    _disposed = false;

    if (username.isNotEmpty) {
      Future<void>.microtask(_loadLocalState);
    }
    return const WorkspaceState();
  }

  /// Отменяет все текущие запросы (вызывается при смене сессии).
  void cancelRequests() {
    _disposed = true;
    _epoch++;
    _draftDebounce?.cancel();
    _channelGeneration++;
    for (final chat in _generations.keys.toList()) {
      _generations[chat] = (_generations[chat] ?? 0) + 1;
    }
  }

  Future<void> _loadLocalState() async {
    final drafts = await _draftStorage.loadDrafts(username);
    final outgoing = await _outgoingStorage.load(username);
    if (_disposed) return;
    // Данные, пришедшие пока шла загрузка, не теряем.
    final chats = <String, ChatViewState>{...state.chats};
    for (final items in outgoing.values) {
      for (final item in items) {
        _inflight[item.localId] = item;
      }
    }
    outgoing.forEach((chat, items) {
      if (items.isEmpty) return;
      final view = chats[chat] ?? const ChatViewState();
      final ids = {for (final m in view.outgoing) m.localId};
      final merged = [
        ...view.outgoing,
        ...items.where((m) => !ids.contains(m.localId)),
      ];
      chats[chat] = view.copyWith(outgoing: merged);
    });
    state = state.copyWith(drafts: {...drafts, ...state.drafts}, chats: chats);
  }

  void _set(WorkspaceState next) {
    if (_disposed) return;
    state = next;
  }

  // ---------------------------------------------------------------- каналы

  /// Загрузка списка каналов. [force] — обновление пользователем.
  Future<void> loadChannels({bool force = false}) async {
    if (state.channelsLoading) return;
    if (state.channelsLoaded && !force) return;
    final gen = ++_channelGeneration;
    _set(state.copyWith(channelsLoading: true, clearChannelsError: true));
    try {
      final channels = await _api.channels();
      if (_disposed || gen != _channelGeneration) return;
      final sorted = [...channels]
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      _set(
        state.copyWith(
          channels: sorted,
          channelsLoading: false,
          channelsLoaded: true,
          clearChannelsError: true,
        ),
      );
    } on ApiException catch (e) {
      _maybeExpire(e);
      if (_disposed || gen != _channelGeneration) return;
      // Уже загруженные каналы не исчезают.
      _set(state.copyWith(channelsLoading: false, channelsError: e));
    }
  }

  // ------------------------------------------------------------- создание

  /// Имя нового канала: латиница/цифры/`_`/`-`, без пробелов; хвост
  /// `@channel` можно не указывать. `null` — имя недопустимо.
  static String? normalizeChannelName(String input) {
    var name = input.trim();
    if (name.toLowerCase().endsWith('@channel')) {
      name = name.substring(0, name.length - '@channel'.length).trim();
    }
    if (name.isEmpty) return null;
    if (name.length > 40) return null;
    if (!RegExp(r'^[A-Za-z0-9_\-\p{L}]+$', unicode: true).hasMatch(name)) {
      return null;
    }
    return name;
  }

  /// Создание канала (чата) с именем [title].
  ///
  /// Сервер создаёт канал при первом сообщении в него (`<имя>@channel`),
  /// поэтому создание = отправка стартового сообщения в новый канал и
  /// обновление списка. Возвращает `null` при успехе или ошибку.
  Future<ApiException?> createChannel(String title) async {
    final name = normalizeChannelName(title);
    if (name == null) {
      return const ApiException(ApiErrorKind.request, message: 'bad name');
    }
    final chat = '$name@channel';
    if (state.channels.contains(chat)) {
      return const ApiException(ApiErrorKind.request, message: 'exists');
    }
    try {
      await _api.sendText(from: username, to: chat, text: 'Канал создан');
    } on ApiException catch (e) {
      _maybeExpire(e);
      return e;
    }
    await loadChannels(force: true);
    if (_disposed) return null;
    if (!state.channels.contains(chat)) {
      // Сервер мог не отдать новый канал в /channels сразу — добавляем сами.
      final next = [...state.channels, chat]
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      _set(state.copyWith(channels: next, clearChannelsError: true));
    }
    return null;
  }

  // ----------------------------------------------------------------- чаты

  ChatViewState chatOf(String chat) =>
      state.chats[chat] ?? const ChatViewState();

  void _setChat(String chat, ChatViewState next) {
    if (_disposed) return;
    state = state.copyWith(chats: {...state.chats, chat: next});
  }

  /// Открытие чата: новое поколение, первая загрузка, если ещё не было.
  void openChat(String chat) {
    _generations[chat] = (_generations[chat] ?? 0) + 1;
    if (state.selectedChat != chat) {
      _set(state.copyWith(selectedChat: chat));
    }
    final view = chatOf(chat);
    if (!view.loaded && !view.loading) {
      unawaited(loadFirstPage(chat));
    }
  }

  /// Закрыть выбранный чат (ландшафт).
  void closeChat() {
    final chat = state.selectedChat;
    if (chat == null) return;
    _generations[chat] = (_generations[chat] ?? 0) + 1;
    _set(state.copyWith(clearSelectedChat: true));
  }

  /// Первая загрузка канала (или повтор после ошибки).
  Future<void> loadFirstPage(String chat) async {
    if (_loadingChannels.contains(chat)) return;
    _loadingChannels.add(chat);
    final gen = _generations[chat] ?? 0;
    final current = chatOf(chat);
    _setChat(chat, current.copyWith(loading: true, clearError: true));
    try {
      final page = await _api.channelMessages(chat, limit: 20);
      if (!_isCurrent(chat, gen)) return;
      final latest = chatOf(chat);
      _setChat(
        chat,
        latest.copyWith(
          messages: mergeMessages(latest.messages, page.messages),
          hasMore: page.hasMore,
          loaded: true,
          loading: false,
          clearError: true,
        ),
      );
    } on ApiException catch (e) {
      _maybeExpire(e);
      if (!_isCurrent(chat, gen)) return;
      final latest = chatOf(chat);
      if (latest.loaded || latest.messages.isNotEmpty) {
        _setChat(chat, latest.copyWith(loading: false, refreshError: e));
      } else {
        _setChat(chat, latest.copyWith(loading: false, error: e));
      }
    } finally {
      _loadingChannels.remove(chat);
    }
  }

  /// Обновление сообщений пользователем.
  Future<void> refreshChat(String chat) async {
    if (_refreshing.contains(chat)) return;
    _refreshing.add(chat);
    final gen = _generations[chat] ?? 0;
    final current = chatOf(chat);
    _setChat(chat, current.copyWith(refreshing: true, clearRefreshError: true));
    try {
      final page = await _api.channelMessages(chat, limit: 20);
      if (!_isCurrent(chat, gen)) return;
      final latest = chatOf(chat);
      _setChat(
        chat,
        latest.copyWith(
          messages: mergeMessages(latest.messages, page.messages),
          loaded: true,
          refreshing: false,
          hasMore: latest.messages.isEmpty ? page.hasMore : latest.hasMore,
          clearRefreshError: true,
        ),
      );
    } on ApiException catch (e) {
      _maybeExpire(e);
      if (!_isCurrent(chat, gen)) return;
      final latest = chatOf(chat);
      // Уже загруженные данные остаются.
      _setChat(chat, latest.copyWith(refreshing: false, refreshError: e));
    } finally {
      _refreshing.remove(chat);
    }
  }

  /// Подгрузка более старых сообщений.
  Future<void> loadOlder(String chat) async {
    if (_loadingOlder.contains(chat) || _loadingChannels.contains(chat)) return;
    final current = chatOf(chat);
    if (!current.hasMore || current.messages.isEmpty) return;
    _loadingOlder.add(chat);
    final gen = _generations[chat] ?? 0;
    final oldestId = current.messages.first.id;
    _setChat(chat, current.copyWith(loadingOlder: true, clearOlderError: true));
    try {
      final page = await _api.channelMessages(
        chat,
        beforeId: oldestId,
        limit: 20,
      );
      if (!_isCurrent(chat, gen)) return;
      final latest = chatOf(chat);
      _setChat(
        chat,
        latest.copyWith(
          messages: mergeMessages(latest.messages, page.messages),
          loadingOlder: false,
          hasMore: page.hasMore && page.messages.isNotEmpty,
          clearOlderError: true,
        ),
      );
    } on ApiException catch (e) {
      _maybeExpire(e);
      if (!_isCurrent(chat, gen)) return;
      final latest = chatOf(chat);
      // Уже загруженные сообщения остаются на экране.
      _setChat(chat, latest.copyWith(loadingOlder: false, olderError: e));
    } finally {
      _loadingOlder.remove(chat);
    }
  }

  bool _isCurrent(String chat, int gen) =>
      !_disposed && (_generations[chat] ?? 0) == gen && _epoch > 0;

  int get epoch => _epoch;

  /// Новое сообщение с WebSocket.
  void onNewMessage(ChatMessage message) {
    final chat = message.to;
    final current = chatOf(chat);
    if (!current.loaded) return;
    final gen = _generations[chat] ?? 0;
    if (!_isCurrent(chat, gen)) return;
    _setChat(
      chat,
      current.copyWith(messages: mergeMessages(current.messages, [message])),
    );
  }

  void setConnectionLost(bool lost) {
    if (state.connectionLost == lost) return;
    _set(state.copyWith(connectionLost: lost));
  }

  // -------------------------------------------------------------- черновики

  String draftOf(String chat) => state.drafts[chat] ?? '';

  /// Автосохранение черновика с небольшой задержкой.
  void updateDraft(String chat, String text) {
    final current = state.drafts[chat] ?? '';
    if (current == text) return;
    final next = Map<String, String>.of(state.drafts);
    if (text.trim().isEmpty) {
      next.remove(chat);
    } else {
      next[chat] = text;
    }
    _set(state.copyWith(drafts: next));
    _draftDebounce?.cancel();
    _draftDebounce = Timer(_draftDebounceDuration, () {
      if (!_disposed) {
        unawaited(_draftStorage.saveDrafts(username, state.drafts));
      }
    });
  }

  /// Немедленно сохранить черновики.
  Future<void> flushDrafts() async {
    _draftDebounce?.cancel();
    await _draftStorage.saveDrafts(username, state.drafts);
  }

  /// Немедленно сохранить неотправленные элементы.
  Future<void> flushOutgoing() async {
    final payload = <String, List<OutgoingMessage>>{};
    state.chats.forEach((chat, view) {
      if (view.outgoing.isNotEmpty) payload[chat] = view.outgoing;
    });
    await _outgoingStorage.save(username, payload);
  }

  // --------------------------------------------------------------- отправка

  /// Отправка текста.
  ///
  /// Повторный вызов с тем же [localId], пока запрос выполняется, ничего не
  /// делает. Повторная попытка обновляет тот же элемент, а не добавляет новый.
  Future<void> sendText(String chat, String text, String localId) async {
    if (text.trim().isEmpty) return;
    if (_sending.contains(localId)) return;
    final current = chatOf(chat);
    final existing = current.outgoing
        .where((m) => m.localId == localId)
        .firstOrNull;
    final item = existing != null
        ? existing.copyWith(kind: OutgoingKind.sending)
        : OutgoingMessage(
            localId: localId,
            chat: chat,
            text: text,
            kind: OutgoingKind.sending,
          );
    _sending.add(localId);
    _inflight[localId] = item;
    final gen = _generations[chat] ?? 0;
    _setChat(
      chat,
      current.copyWith(
        outgoing: [
          for (final m in current.outgoing)
            if (m.localId == localId) item else m,
          if (existing == null) item,
        ],
      ),
    );
    unawaited(flushOutgoing());
    try {
      final id = await _api.sendText(from: username, to: chat, text: text);
      if (!_isCurrent(chat, gen)) {
        // Чат закрыт/сменился — результат не показываем, элемент остаётся в
        // очереди как «не подтверждён».
        _inflight[localId] = item.copyWith(kind: OutgoingKind.failed);
        unawaited(flushOutgoing());
        return;
      }
      final latest = chatOf(chat);
      // Элемент остаётся в списке со статусом «Отправлено» и привязанным
      // серверным id; в историю он попадёт без дублирования (см. экран чата).
      final confirmed = item.copyWith(kind: OutgoingKind.sent, serverId: id);
      _inflight.remove(localId);
      _setChat(
        chat,
        latest.copyWith(
          outgoing: [
            for (final m in latest.outgoing)
              if (m.localId == localId) confirmed else m,
          ],
          messages: mergeMessages(latest.messages, [
            ChatMessage(
              id: id,
              from: username,
              to: chat,
              time: DateTime.now(),
              text: text,
            ),
          ]),
        ),
      );
      // Черновик очищается, только если в нём всё ещё ровно отправленный
      // текст. Если пользователь успел набрать новый — он сохраняется.
      if (draftOf(chat) == text) {
        updateDraft(chat, '');
      }
      unawaited(flushOutgoing());
    } on ApiException catch (e) {
      _maybeExpire(e);
      final failed = item.copyWith(kind: OutgoingKind.failed);
      _inflight[localId] = failed;
      if (!_isCurrent(chat, gen)) {
        unawaited(flushOutgoing());
        return;
      }
      final latest = chatOf(chat);
      _setChat(
        chat,
        latest.copyWith(
          outgoing: [
            for (final m in latest.outgoing)
              if (m.localId == localId) failed else m,
          ],
        ),
      );
      unawaited(flushOutgoing());
    } finally {
      _sending.remove(localId);
    }
  }

  /// Ручной повтор — только после подтверждения пользователем.
  Future<void> retrySend(String chat, String localId) async {
    final item = _inflight[localId];
    if (item == null) return;
    final current = chatOf(chat);
    if (!current.outgoing.any((m) => m.localId == localId)) {
      _setChat(chat, current.copyWith(outgoing: [...current.outgoing, item]));
    }
    await sendText(chat, item.text, localId);
  }

  /// Вернуть текст в редактор и убрать элемент из сообщений.
  void returnToEditor(String chat, String localId) {
    final item = _inflight.remove(localId);
    if (item == null) return;
    final current = chatOf(chat);
    _setChat(
      chat,
      current.copyWith(
        outgoing: current.outgoing
            .where((m) => m.localId != localId)
            .toList(),
      ),
    );
    updateDraft(chat, item.text);
    unawaited(flushOutgoing());
  }

  // ------------------------------------------------------------- картинки

  void openImage(String link) => _set(state.copyWith(openImage: link));

  void closeImage() => _set(state.copyWith(clearOpenImage: true));

  // -------------------------------------------------------- положение списка

  /// Положение прокрутки (не вызывает перерисовку; читается при создании
  /// экрана чата, например после поворота).
  double? scrollOffsetOf(String chat) => _scrollOffsets[chat];

  void setScrollOffset(String chat, double offset) {
    _scrollOffsets[chat] = offset;
  }

  // ---------------------------------------------------------------- сессия

  void _maybeExpire(ApiException e) {
    if (e.kind == ApiErrorKind.unauthorized) _onUnauthorized();
  }
}

/// Объединяет два списка сообщений по id, сохраняя порядок по возрастанию
/// и удаляя дубликаты.
List<ChatMessage> mergeMessages(
  List<ChatMessage> existing,
  List<ChatMessage> incoming,
) {
  final byId = <int, ChatMessage>{};
  for (final m in existing) {
    byId[m.id] = m;
  }
  for (final m in incoming) {
    byId[m.id] = m;
  }
  return byId.values.toList()..sort((a, b) => a.id.compareTo(b.id));
}

/// Держит WebSocket активной сессии и передаёт события в workspace.
class SocketListener {
  SocketListener({
    required this.username,
    required this.token,
    required this.factory,
    required this.wsBaseUrl,
    required this.workspace,
  });

  final String username;
  final String token;
  final ChatSocket Function() factory;
  final String wsBaseUrl;
  final WorkspaceNotifier Function() workspace;

  ChatSocket? _socket;
  StreamSubscription<ChatSocketEvent>? _subscription;

  void start() {
    final socket = factory();
    _socket = socket;
    _subscription = socket.events.listen((event) {
      switch (event) {
        case NewMessageEvent(:final message):
          workspace().onNewMessage(message);
        case ConnectionStateEvent(:final connected):
          workspace().setConnectionLost(!connected);
      }
    });
    socket.connect(
      baseWsUrl: wsBaseUrl,
      username: username,
      token: token,
    );
  }

  void sendTyping(String chat) => _socket?.sendTyping(chat);

  void sendEndTyping() => _socket?.sendEndTyping();

  void stop() {
    _subscription?.cancel();
    _subscription = null;
    _socket?.dispose();
    _socket = null;
  }
}
