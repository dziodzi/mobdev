import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/api/chat_api.dart';
import '../data/api/chat_socket_impl.dart' show WebChatSocket;
import '../data/api/image_downloader.dart';
import '../data/api/chat_socket.dart';
import '../data/models/cached_chat.dart';
import '../data/models/chat_message.dart';
import '../data/notifications/chat_notifier.dart';
import '../data/storage/draft_storage.dart';
import '../data/storage/image_cache_store.dart';
import '../data/storage/message_cache_store.dart';
import '../data/storage/notification_store.dart';
import '../data/storage/outgoing_storage.dart';
import 'chat_texts.dart';
import 'models/outgoing_message.dart';
import 'notification_payload.dart';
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
    this.fromCache = false,
    this.error,
    this.olderError,
    this.refreshError,
    this.bufferedNew = 0,
  });

  /// Подтверждённые сервером сообщения, по возрастанию id.
  final List<ChatMessage> messages;

  /// Локальные исходящие (очередь/отправка/неподтверждённые).
  final List<OutgoingMessage> outgoing;

  final bool loading;
  final bool refreshing;
  final bool loadingOlder;
  final bool hasMore;

  /// Сообщения канала получены (с сервера или из кэша).
  final bool loaded;

  /// Показываемые сейчас сообщения взяты из локального кэша (последнее
  /// успешное обновление с сервера не прошло или ещё не завершилось).
  final bool fromCache;

  /// Ошибка первой загрузки (когда ещё нечего показывать).
  final ApiException? error;

  /// Ошибка подгрузки старых (загруженные сообщения остаются).
  final ApiException? olderError;

  /// Ошибка обновления/повторной загрузки (загруженные остаются).
  final ApiException? refreshError;

  /// Сколько новых сообщений пришло в канал, пока пользователь читает
  /// историю выше (не в конце списка). Сбрасывается, когда он доходит до
  /// конца ленты (кнопка «Новые сообщения») или открывает чат.
  final int bufferedNew;

  ChatViewState copyWith({
    List<ChatMessage>? messages,
    List<OutgoingMessage>? outgoing,
    bool? loading,
    bool? refreshing,
    bool? loadingOlder,
    bool? hasMore,
    bool? loaded,
    bool? fromCache,
    ApiException? error,
    bool clearError = false,
    ApiException? olderError,
    bool clearOlderError = false,
    ApiException? refreshError,
    bool clearRefreshError = false,
    int? bufferedNew,
  }) => ChatViewState(
    messages: messages ?? this.messages,
    outgoing: outgoing ?? this.outgoing,
    loading: loading ?? this.loading,
    refreshing: refreshing ?? this.refreshing,
    loadingOlder: loadingOlder ?? this.loadingOlder,
    hasMore: hasMore ?? this.hasMore,
    loaded: loaded ?? this.loaded,
    fromCache: fromCache ?? this.fromCache,
    error: clearError ? null : (error ?? this.error),
    olderError: clearOlderError ? null : (olderError ?? this.olderError),
    refreshError: clearRefreshError ? null : (refreshError ?? this.refreshError),
    bufferedNew: bufferedNew ?? this.bufferedNew,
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
    this.notifications = const {},
    this.selectedChat,
    this.openImage,
    this.connectionLost = false,
    this.offline = false,
    this.pendingChat,
    this.notificationsAllowed = true,
  });

  final List<String> channels;
  final bool channelsLoading;
  final bool channelsLoaded;
  final ApiException? channelsError;
  final Map<String, ChatViewState> chats;
  final Map<String, String> drafts;

  /// Состояние прочтения и настроек уведомлений по каналам.
  final Map<String, ChannelNotificationState> notifications;

  /// Выбранный канал (ландшафт/планшет, а также открытый чат в портрете).
  final String? selectedChat;

  /// Ссылка на открытое на весь экран изображение.
  final String? openImage;

  /// Нет соединения WebSocket: новые сообщения могут не приходить.
  final bool connectionLost;

  /// Последняя проверка сервера не удалась из-за отсутствия связи —
  /// показываются сохранённые данные.
  final bool offline;

  /// Канал, который нужно открыть после входа (переход из уведомления,
  /// когда сессия истекла и показан экран входа, или запуск из
  /// уведомления). Открывается, когда сессия станет авторизованной под тем
  /// же аккаунтом.
  final String? pendingChat;

  /// Разрешение на уведомления выдано (false — пользователь отказал;
  /// счётчики при этом продолжают работать).
  final bool notificationsAllowed;

  WorkspaceState copyWith({
    List<String>? channels,
    bool? channelsLoading,
    bool? channelsLoaded,
    ApiException? channelsError,
    bool clearChannelsError = false,
    Map<String, ChatViewState>? chats,
    Map<String, String>? drafts,
    Map<String, ChannelNotificationState>? notifications,
    String? selectedChat,
    bool clearSelectedChat = false,
    String? openImage,
    bool clearOpenImage = false,
    bool? connectionLost,
    bool? offline,
    String? pendingChat,
    bool clearPendingChat = false,
    bool? notificationsAllowed,
  }) => WorkspaceState(
    channels: channels ?? this.channels,
    channelsLoading: channelsLoading ?? this.channelsLoading,
    channelsLoaded: channelsLoaded ?? this.channelsLoaded,
    channelsError: clearChannelsError
        ? null
        : (channelsError ?? this.channelsError),
    chats: chats ?? this.chats,
    drafts: drafts ?? this.drafts,
    notifications: notifications ?? this.notifications,
    selectedChat: clearSelectedChat ? null : (selectedChat ?? this.selectedChat),
    openImage: clearOpenImage ? null : (openImage ?? this.openImage),
    connectionLost: connectionLost ?? this.connectionLost,
    offline: offline ?? this.offline,
    pendingChat: clearPendingChat ? null : (pendingChat ?? this.pendingChat),
    notificationsAllowed: notificationsAllowed ?? this.notificationsAllowed,
  );
}

/// Фабрика WebSocket (переопределяется в `main()` и тестах).
final socketFactoryProvider = Provider<ChatSocket Function()>((ref) {
  return () => WebChatSocket();
});

/// Адрес WebSocket (переопределяется в `main()`).
final wsBaseUrlProvider = Provider<String>((ref) => 'wss://faerytea.name');

/// Загрузчик картинок для кэша.
final imageDownloaderProvider = Provider<ImageDownloader>((ref) {
  throw UnimplementedError('imageDownloaderProvider must be overridden');
});

/// Интервал фоновой проверки сервера, пока приложение активно.
final pollIntervalProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 30),
);

/// Очередь сообщений, ожидающих открытия после входа/запуска из
/// уведомления. Переживает смену сессии (401 → вход тем же аккаунтом).
class PendingOpen {
  const PendingOpen({
    required this.account,
    required this.chat,
    required this.accountGeneration,
  });

  final String account;
  final String chat;

  /// Поколение входа: уведомление, полученное до выхода/истечения сессии,
  /// относится к своему поколению аккаунта. Счётчик растёт при явном
  /// выходе, чтобы старые уведомления не открывали чат после нового входа.
  final int accountGeneration;
}

/// Глобальное (на всё приложение) состояние перехода из уведомления.
class PendingOpenController extends Notifier<PendingOpen?> {
  @override
  PendingOpen? build() => null;

  void set(PendingOpen value) => state = value;

  PendingOpen? takeFor(String account) {
    final current = state;
    if (current == null) return null;
    if (current.account != account) return null;
    state = null;
    return current;
  }

  void clear() => state = null;
}

final pendingOpenProvider =
    NotifierProvider<PendingOpenController, PendingOpen?>(PendingOpenController.new);

/// Номер поколения аккаунта: меняется при явном выходе, чтобы нажатия на
/// старые уведомления не открывали чат в новой сессии того же пользователя.
class AccountGeneration extends Notifier<int> {
  @override
  int build() => 0;

  void next() => state = state + 1;
}

final accountGenerationProvider = NotifierProvider<AccountGeneration, int>(
  AccountGeneration.new,
);

/// Глобальный слушатель нажатий на уведомления и запуска из уведомления.
///
/// Работает при любой сессии (в том числе когда показан экран входа после
/// 401): если сессия активна под тем же аккаунтом — открывает канал сразу,
/// иначе сохраняет запрос в [pendingOpenProvider], и он будет выполнен
/// после входа в тот же аккаунт. Создаётся один раз (watch в [ChatApp]).
class NotificationTapListener {
  NotificationTapListener(this._ref);

  final Ref _ref;
  StreamSubscription<String>? _sub;
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    final notifier = _ref.read(chatNotifierProvider);
    _sub = notifier.taps.listen(dispatch);
    _ref.onDispose(() {
      _sub?.cancel();
      _sub = null;
    });
    // Пользователь мог нажать на уведомление, когда приложение было
    // закрыто: проверяем, из него ли запуск.
    unawaited(
      notifier.consumeLaunchPayload().then((payload) {
        if (payload != null) dispatch(payload);
      }),
    );
  }

  void dispatch(String payload) {
    final parsed = parseNotificationPayload(payload);
    if (parsed == null) return;
    final session = _ref.read(sessionControllerProvider);
    if (session is SessionAuthorized && session.username == parsed.account) {
      _ref.read(workspaceProvider.notifier).openChat(parsed.chat);
      _ref.read(pendingOpenProvider.notifier).clear();
    } else {
      _ref
          .read(pendingOpenProvider.notifier)
          .set(
            PendingOpen(
              account: parsed.account,
              chat: parsed.chat,
              accountGeneration: _ref.read(accountGenerationProvider),
            ),
          );
    }
  }
}

/// Провайдер глобального слушателя нажатий на уведомления.
final notificationTapListenerProvider = Provider<NotificationTapListener>((ref) {
  final listener = NotificationTapListener(ref);
  listener.start();
  return listener;
});

/// Всё состояние авторизованного пользователя: каналы, сообщения по
/// каналам, черновики, очередь исходящих, уведомления, открытое
/// изображение.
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
  late MessageCacheStore _cache;
  late ImageCacheStore _imageCache;
  late NotificationStore _notificationStore;
  late ChatNotifier _notifier;
  late ImageDownloader _imageDownloader;
  late void Function() _onUnauthorized;
  late Duration _pollInterval;

  final Map<String, int> _generations = {};
  final Set<String> _loadingChannels = {};
  final Set<String> _loadingOlder = {};
  final Set<String> _refreshing = {};
  final Set<String> _sending = {};
  final Map<String, OutgoingMessage> _inflight = {};
  final Map<String, double> _scrollOffsets = {};

  /// Канал, в котором пользователь сейчас в конце ленты (читает новые).
  /// Для остальных открытых чатов новые сообщения буферизуются.
  final Set<String> _atBottom = {};

  /// Таймер фоновой проверки сервера.
  Timer? _pollTimer;

  /// Очередь отправки обрабатывается последовательно по каналам.
  final Set<String> _draining = {};

  /// Уже запущенные загрузки картинок (чтобы не качать одно и то же дважды).
  final Set<String> _downloadingImages = {};

  bool _disposed = false;
  /// Завершается, когда локальное состояние (кэш, очередь, черновики,
  /// отметки прочтения) прочитано. Сетевые операции ждут его, чтобы не
  /// перезаписать загруженные данные пустым состоянием.
  Completer<void> _localLoaded = Completer<void>()..complete();
  Timer? _draftDebounce;
  Timer? _notificationsSaveDebounce;
  int _channelGeneration = 0;
  int _epoch = 0;
  static const _draftDebounceDuration = Duration(milliseconds: 300);
  static const Duration _notificationsSaveDelay = Duration(milliseconds: 200);

  /// Идёт ли отправка (хоть в одном канале). Пока идёт отправка в канале,
  /// новые элементы этого канала ждут своей очереди.
  bool _drainScheduled = false;

  @override
  WorkspaceState build() {
    ref.onDispose(() {
      _disposed = true;
      _draftDebounce?.cancel();
      _notificationsSaveDebounce?.cancel();
      _pollTimer?.cancel();
    });
    final session = ref.watch(sessionControllerProvider);
    username = session is SessionAuthorized ? session.username : '';
    _api = ref.watch(chatApiProvider);
    _draftStorage = ref.watch(draftStorageProvider);
    _outgoingStorage = ref.watch(outgoingStorageProvider);
    _cache = ref.watch(messageCacheProvider);
    _imageCache = ref.watch(imageCacheProvider);
    _notificationStore = ref.watch(notificationStoreProvider);
    _notifier = ref.watch(chatNotifierProvider);
    _imageDownloader = ref.watch(imageDownloaderProvider);
    _pollInterval = ref.watch(pollIntervalProvider);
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
    _atBottom.clear();
    _draining.clear();
    _downloadingImages.clear();
    _draftDebounce?.cancel();
    _notificationsSaveDebounce?.cancel();
    _pollTimer?.cancel();
    _disposed = false;

    _localLoaded = Completer<void>();
    if (username.isNotEmpty) {
      Future<void>.microtask(_loadLocalState);
      Future<void>.microtask(_startSessionServices);
    } else {
      _localLoaded.complete();
    }
    return const WorkspaceState();
  }

  /// Отменяет все текущие запросы (вызывается при смене сессии).
  void cancelRequests() {
    _disposed = true;
    _epoch++;
    _draftDebounce?.cancel();
    _notificationsSaveDebounce?.cancel();
    _pollTimer?.cancel();
    _channelGeneration++;
    for (final chat in _generations.keys.toList()) {
      _generations[chat] = (_generations[chat] ?? 0) + 1;
    }
  }

  /// Разовые действия сессии: фоновая проверка, отправка очереди.
  Future<void> _startSessionServices() async {
    final epoch = _epoch;
    if (_disposed || epoch != _epoch) return;
    // После запуска с сессией начинаем отправлять очередь.
    _scheduleDrain();
    // Периодическая проверка сервера, пока приложение активно.
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(_pollInterval, (_) {
      if (!_disposed && epoch == _epoch) unawaited(pollOnce());
    });
  }

  Future<void> _loadLocalState() async {
    final epoch = _epoch;
    try {
      final drafts = await _draftStorage.loadDrafts(username);
      final outgoing = await _outgoingStorage.load(username);
      final notifications = await _notificationStore.load(username);
      final cached = await _cache.loadChats(username);
      final cachedChannels = await _cache.loadChannels(username);
      if (_disposed || epoch != _epoch) return;

      // Сохранённые данные показываем сразу, не дожидаясь сети.
      final chats = <String, ChatViewState>{...state.chats};
      for (final entry in cached.entries) {
        final view = chats[entry.key] ?? const ChatViewState();
        final restored =
            entry.value.messages.isNotEmpty || view.messages.isNotEmpty;
        chats[entry.key] = view.copyWith(
          messages: mergeMessages(view.messages, entry.value.messages),
          hasMore: entry.value.hasMore,
          loaded: restored || view.loaded,
          fromCache: restored || view.fromCache,
        );
      }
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
      final channels = state.channels.isNotEmpty
          ? state.channels
          : (cachedChannels ?? state.channels);
      state = state.copyWith(
        drafts: {...drafts, ...state.drafts},
        chats: chats,
        notifications: {...notifications, ...state.notifications},
        channels: channels,
        channelsLoaded: state.channelsLoaded || cachedChannels != null,
      );

      // Очередь, восстановленная после запуска: продолжаем отправку.
      await _flushOutgoing();
      if (!_disposed && epoch == _epoch) _scheduleDrain();
    } catch (_) {
      // Повреждённые локальные данные не должны ломать запуск.
    } finally {
      if (!_localLoaded.isCompleted) _localLoaded.complete();
    }
  }

  /// Дождаться загрузки локального состояния (кэша, очереди, отметок).
  Future<void> _awaitLocal() async {
    if (_localLoaded.isCompleted) return;
    try {
      await _localLoaded.future;
    } catch (_) {}
  }

  /// Продолжать ли работу после ожидания локального состояния.
  ///
  /// За время ожидания сессия могла смениться. Riverpod пересоздаёт провайдер
  /// лениво (при первом чтении состояния), поэтому одно чтение [state] перед
  /// проверкой поколения заставляет перестройку выполниться сейчас — иначе
  /// продолжение старого запроса успело бы записать данные в новую сессию.
  Future<bool> _stillCurrent(int startEpoch) async {
    await _awaitLocal();
    // Чтение состояния запускает отложенную перестройку провайдера.
    if (!_disposed) state;
    return !_disposed && startEpoch == _epoch;
  }

  void _set(WorkspaceState next) {
    if (_disposed) return;
    state = next;
  }

  bool get isDisposed => _disposed;

  // ---------------------------------------------------------------- каналы

  /// Загрузка списка каналов. [force] — обновление пользователем.
  ///
  /// При ошибке уже загруженные (в том числе из кэша) каналы не исчезают.
  Future<void> loadChannels({bool force = false}) async {
    if (state.channelsLoading) return;
    if (state.channelsLoaded && !force) return;
    final startEpoch = _epoch;
    // Пока ждали локальные данные, сессия могла смениться.
    if (!await _stillCurrent(startEpoch)) return;
    if (state.channelsLoading) return;
    if (state.channelsLoaded && !force) return;
    final gen = ++_channelGeneration;
    final epoch = _epoch;
    _set(state.copyWith(channelsLoading: true, clearChannelsError: true));
    try {
      final channels = await _api.channels();
      if (_disposed || gen != _channelGeneration || epoch != _epoch) return;
      final sorted = [...channels]
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      unawaited(_cache.saveChannels(username, sorted));
      _set(
        state.copyWith(
          channels: sorted,
          channelsLoading: false,
          channelsLoaded: true,
          offline: false,
          clearChannelsError: true,
        ),
      );
      // Для каналов из списка, которых нет в локальном кэше, подтягиваем
      // последние страницы в фоне, чтобы считать новые сообщения и
      // показывать их без открытия канала.
      unawaited(_syncChannelsInBackground(sorted));
    } on ApiException catch (e) {
      _maybeExpire(e);
      if (_disposed || gen != _channelGeneration || epoch != _epoch) return;
      // Уже загруженные каналы не исчезают.
      _set(
        state.copyWith(
          channelsLoading: false,
          channelsError: e,
          offline: e.kind == ApiErrorKind.network || state.offline,
        ),
      );
    }
  }

  /// Фоновая догрузка последних страниц для каналов, которые ещё ни разу
  /// не синхронизировались (нет базовой линии по уведомлениям). Дальше
  /// каналы обновляет периодическая проверка [pollOnce].
  Future<void> _syncChannelsInBackground(List<String> channels) async {
    for (final chat in channels) {
      if (_disposed) return;
      if (notificationOf(chat).synced) continue;
      await _syncChatHead(chat, fromPoll: false);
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
      unawaited(_cache.saveChannels(username, next));
    }
    return null;
  }

  // ----------------------------------------------------------------- чаты

  ChatViewState chatOf(String chat) =>
      state.chats[chat] ?? const ChatViewState();

  ChannelNotificationState notificationOf(String chat) =>
      state.notifications[chat] ?? const ChannelNotificationState();

  int unreadOf(String chat) => notificationOf(chat).unread;

  bool isMuted(String chat) => notificationOf(chat).muted;

  void _setChat(String chat, ChatViewState next) {
    if (_disposed) return;
    state = state.copyWith(chats: {...state.chats, chat: next});
  }

  void _setNotification(String chat, ChannelNotificationState next) {
    if (_disposed) return;
    state = state.copyWith(
      notifications: {...state.notifications, chat: next},
    );
    _scheduleNotificationsSave();
  }

  void _scheduleNotificationsSave() {
    _notificationsSaveDebounce?.cancel();
    _notificationsSaveDebounce = Timer(_notificationsSaveDelay, () {
      if (!_disposed) {
        unawaited(_notificationStore.save(username, state.notifications));
      }
    });
  }

  Future<void> flushNotifications() async {
    _notificationsSaveDebounce?.cancel();
    await _notificationStore.save(username, state.notifications);
  }

  /// Открытие чата: новое поколение, показ кэша сразу, обновление в фоне.
  ///
  /// Канал считается прочитанным, когда пользователь дошёл до конца
  /// загруженной переписки; при открытии чат прокручивается к концу, поэтому
  /// счётчик нового сбрасывается и все показанные сообщения считаются
  /// прочитанными.
  void openChat(String chat) {
    _generations[chat] = (_generations[chat] ?? 0) + 1;
    if (state.selectedChat != chat) {
      _set(state.copyWith(selectedChat: chat));
    }
    // В помещении: пользователь открывает канал и видит конец переписки.
    _atBottom.add(chat);
    final view = chatOf(chat);
    if (view.bufferedNew > 0) {
      _setChat(chat, view.copyWith(bufferedNew: 0));
    }
    // Открыть чат = прочитать всё, что уже загружено и показано.
    _markReadUpTo(chat, _currentMaxId(chat), fromOpen: true);
    if (!view.loaded && !view.loading) {
      unawaited(loadFirstPage(chat));
    } else if (!view.loading && !view.refreshing) {
      // Обновляем в фоне (пользователь уже читает сохранённое).
      unawaited(refreshChat(chat, background: true));
    }
  }

  /// Закрыть выбранный чат (ландшафт).
  void closeChat() {
    final chat = state.selectedChat;
    if (chat == null) return;
    _generations[chat] = (_generations[chat] ?? 0) + 1;
    _atBottom.remove(chat);
    _set(state.copyWith(clearSelectedChat: true));
  }

  /// Отметить прочитанным всё до [maxId] включительно (если оно больше уже
  /// прочитанного). [fromOpen] — пользователь дошёл до конца ленты
  /// открытого чата: счётчик сбрасывается полностью.
  void _markReadUpTo(String chat, int maxId, {bool fromOpen = false}) {
    final current = notificationOf(chat);
    final nextRead = maxId > current.lastReadId ? maxId : current.lastReadId;
    final nextUnread = fromOpen ? 0 : current.unread;
    if (nextRead == current.lastReadId && nextUnread == current.unread) return;
    _setNotification(
      chat,
      current.copyWith(lastReadId: nextRead, unread: nextUnread),
    );
  }

  int _currentMaxId(String chat) {
    final view = chatOf(chat);
    var max = notificationOf(chat).lastReadId;
    for (final m in view.messages) {
      if (m.id > max) max = m.id;
    }
    return max;
  }

  /// Пользователь находится в конце ленты (видит новые сообщения).
  void setAtBottom(String chat, bool atBottom) {
    if (atBottom) {
      _atBottom.add(chat);
      final view = chatOf(chat);
      if (view.bufferedNew > 0) {
        _setChat(chat, view.copyWith(bufferedNew: 0));
      }
      // Дошёл до конца — прочитал всё загруженное.
      _markReadUpTo(chat, _currentMaxId(chat), fromOpen: true);
    } else {
      _atBottom.remove(chat);
    }
  }

  bool isAtBottom(String chat) => _atBottom.contains(chat);

  /// Первая загрузка канала (или повтор после ошибки).
  ///
  /// Если в кэше уже есть переписка, она показывается сразу, а загрузка с
  /// сервера идёт в фоне и при ошибке кэш не стирает.
  Future<void> loadFirstPage(String chat) async {
    if (_loadingChannels.contains(chat)) return;
    final startEpoch = _epoch;
    await _awaitLocal();
    if (!await _stillCurrent(startEpoch)) return;
    if (_loadingChannels.contains(chat)) return;
    _loadingChannels.add(chat);
    final gen = _generations[chat] ?? 0;
    final epoch = _epoch;
    final current = chatOf(chat);
    _setChat(chat, current.copyWith(loading: true, clearError: true));
    try {
      final page = await _api.channelMessages(chat, limit: 20);
      if (!_isCurrent(chat, gen, epoch)) return;
      final latest = chatOf(chat);
      final merged = mergeMessages(latest.messages, page.messages);
      final updated = latest.copyWith(
        messages: merged,
        hasMore: latest.messages.isEmpty ? page.hasMore : latest.hasMore,
        loaded: true,
        loading: false,
        fromCache: false,
        clearError: true,
        clearRefreshError: true,
      );
      _setChat(chat, updated);
      unawaited(_cache.saveChat(username, CachedChat(
        chat: chat,
        messages: merged,
        hasMore: updated.hasMore,
        syncedAt: DateTime.now(),
      )));
      _set(state.copyWith(offline: false));
      _processIncoming(chat, page.messages);
      _downloadImagesFrom(chat, merged);
    } on ApiException catch (e) {
      _maybeExpire(e);
      if (!_isCurrent(chat, gen, epoch)) return;
      final latest = chatOf(chat);
      if (latest.loaded || latest.messages.isNotEmpty) {
        _setChat(
          chat,
          latest.copyWith(
            loading: false,
            fromCache: true,
            refreshError: e,
          ),
        );
      } else {
        _setChat(chat, latest.copyWith(loading: false, error: e));
      }
      if (e.kind == ApiErrorKind.network) {
        _set(state.copyWith(offline: true));
      }
    } finally {
      _loadingChannels.remove(chat);
    }
  }

  /// Обновление сообщений: пользователем (pull-to-refresh/кнопка) или в
  /// фоне (при открытии чата, проверке сервера).
  ///
  /// Несколько одновременных обновлений одного канала не запускаются.
  /// Ошибка не стирает уже загруженные/кэшированные сообщения.
  Future<void> refreshChat(String chat, {bool background = false}) async {
    if (_refreshing.contains(chat)) return;
    final startEpoch = _epoch;
    if (!await _stillCurrent(startEpoch)) return;
    if (_refreshing.contains(chat)) return;
    _refreshing.add(chat);
    final gen = _generations[chat] ?? 0;
    final epoch = _epoch;
    final current = chatOf(chat);
    if (!background || !current.loaded) {
      _setChat(chat, current.copyWith(refreshing: true, clearRefreshError: true));
    } else {
      _setChat(chat, current.copyWith(clearRefreshError: true));
    }
    try {
      final page = await _api.channelMessages(chat, limit: 20);
      if (!_isCurrent(chat, gen, epoch)) return;
      final latest = chatOf(chat);
      final merged = mergeMessages(latest.messages, page.messages);
      final updated = latest.copyWith(
        messages: merged,
        loaded: true,
        refreshing: false,
        fromCache: false,
        hasMore: latest.messages.isEmpty ? page.hasMore : latest.hasMore,
        clearRefreshError: true,
      );
      _setChat(chat, updated);
      unawaited(_cache.saveChat(username, CachedChat(
        chat: chat,
        messages: merged,
        hasMore: updated.hasMore,
        syncedAt: DateTime.now(),
      )));
      _set(state.copyWith(offline: false));
      _processIncoming(chat, page.messages);
      _downloadImagesFrom(chat, merged);
    } on ApiException catch (e) {
      _maybeExpire(e);
      if (!_isCurrent(chat, gen, epoch)) return;
      final latest = chatOf(chat);
      // Уже загруженные данные остаются.
      _setChat(
        chat,
        latest.copyWith(
          refreshing: false,
          fromCache: latest.messages.isNotEmpty,
          refreshError: e,
        ),
      );
      if (e.kind == ApiErrorKind.network) {
        _set(state.copyWith(offline: true));
      }
    } finally {
      _refreshing.remove(chat);
    }
  }

  /// Подгрузка более старых сообщений. Не увеличивает счётчик
  /// непрочитанного и не создаёт уведомлений.
  Future<void> loadOlder(String chat) async {
    if (_loadingOlder.contains(chat) || _loadingChannels.contains(chat)) return;
    final startEpoch = _epoch;
    if (!await _stillCurrent(startEpoch)) return;
    if (_loadingOlder.contains(chat) || _loadingChannels.contains(chat)) return;
    final current = chatOf(chat);
    if (!current.hasMore || current.messages.isEmpty) return;
    _loadingOlder.add(chat);
    final gen = _generations[chat] ?? 0;
    final epoch = _epoch;
    final oldestId = current.messages.first.id;
    _setChat(chat, current.copyWith(loadingOlder: true, clearOlderError: true));
    try {
      final page = await _api.channelMessages(
        chat,
        beforeId: oldestId,
        limit: 20,
      );
      if (!_isCurrent(chat, gen, epoch)) return;
      final latest = chatOf(chat);
      final merged = mergeMessages(latest.messages, page.messages);
      final updated = latest.copyWith(
        messages: merged,
        loadingOlder: false,
        hasMore: page.hasMore && page.messages.isNotEmpty,
        clearOlderError: true,
      );
      _setChat(chat, updated);
      unawaited(_cache.saveChat(username, CachedChat(
        chat: chat,
        messages: merged,
        hasMore: updated.hasMore,
        syncedAt: DateTime.now(),
      )));
      _downloadImagesFrom(chat, page.messages);
    } on ApiException catch (e) {
      _maybeExpire(e);
      if (!_isCurrent(chat, gen, epoch)) return;
      final latest = chatOf(chat);
      // Уже загруженные сообщения остаются на экране.
      _setChat(chat, latest.copyWith(loadingOlder: false, olderError: e));
    } finally {
      _loadingOlder.remove(chat);
    }
  }

  bool _isCurrent(String chat, int gen, int epoch) =>
      !_disposed && (_generations[chat] ?? 0) == gen && _epoch == epoch && _epoch > 0;

  int get epoch => _epoch;

  /// Обработка сообщений, полученных с сервера с последней страницы.
  ///
  /// * Первая загрузка канала (`lastNotifiedId == 0`, канал ещё ни разу не
  ///   синхронизировался) задаёт базовую линию: старая история не
  ///   уведомляет и не увеличивается в счётчике. Базовая линия хранится
  ///   на устройстве, поэтому повторная загрузка тех же сообщений (в том
  ///   числе после перезапуска) новых уведомлений не создаёт.
  /// * Собственные сообщения не уведомляют и не считаются новыми.
  /// * Сообщения в открытом чате, где пользователь в конце ленты, сразу
  ///   прочитаны. Если он читает старые сообщения, новые копятся в
  ///   счётчике и в буфере «Новые сообщения», не сдвигая прокрутку.
  ///
  /// Возвращает `true`, если базовая линия была установлена (первая
  /// загрузка).
  bool _processIncoming(String chat, List<ChatMessage> incoming) {
    final current = notificationOf(chat);
    if (!current.synced) {
      // Первая синхронизация канала (в т.ч. пустого): задаём базовую линию.
      // Старая история не уведомляет и не увеличивает счётчик.
      var maxKnown = current.lastNotifiedId;
      for (final m in incoming) {
        if (m.id > maxKnown) maxKnown = m.id;
      }
      _setNotification(
        chat,
        current.copyWith(
          synced: true,
          lastNotifiedId: maxKnown,
          lastReadId: current.lastReadId > maxKnown
              ? current.lastReadId
              : maxKnown,
        ),
      );
      return true;
    }
    if (incoming.isEmpty) return false;
    // Базовая линия: самое большое id, о котором приложение уже знает
    // (уведомило или посчитало). Всё, что не больше, — не новое.
    var maxKnown = current.lastNotifiedId;
    for (final m in incoming) {
      if (m.id > maxKnown) maxKnown = m.id;
    }
    final fresh = incoming
        .where((m) => m.id > current.lastNotifiedId && m.from != username)
        .toList(growable: false);
    if (fresh.isEmpty) {
      if (maxKnown > current.lastNotifiedId) {
        _setNotification(chat, current.copyWith(lastNotifiedId: maxKnown));
      }
      return false;
    }
    final isOpen = state.selectedChat == chat;
    final atBottom = isOpen && _atBottom.contains(chat);
    final next = current.copyWith(
      lastNotifiedId: maxKnown,
      unread: atBottom ? current.unread : current.unread + fresh.length,
      lastReadId: atBottom && maxKnown > current.lastReadId
          ? maxKnown
          : current.lastReadId,
    );
    _setNotification(chat, next);
    if (isOpen && !atBottom) {
      final view = chatOf(chat);
      _setChat(chat, view.copyWith(bufferedNew: view.bufferedNew + fresh.length));
    }
    // Уведомление: только для закрытых каналов, не собственных, и если
    // уведомления канала не отключены.
    if (!isOpen && !next.muted) {
      unawaited(_notifyNewMessages(chat, fresh.length));
    }
    return false;
  }

  Future<void> _notifyNewMessages(String chat, int count) async {
    final allowed = await _notifier.ensurePermission();
    if (_disposed) return;
    if (state.notificationsAllowed != allowed) {
      _set(state.copyWith(notificationsAllowed: allowed));
    }
    if (!allowed) return;
    final l10n = await ChatTexts.load();
    final payload = buildNotificationPayload(username, chat);
    await _notifier.show(
      id: notificationIdFor(chat),
      channelId: notificationsSystemChannelId,
      title: l10n.newMessagesTitle(chat),
      body: l10n.newMessagesBody(count),
      payload: payload,
    );
  }

  /// Проверка сервера в фоне (раз в 30 секунд и при возвращении в
  /// приложение): обновляет список каналов и «головы» каналов, чтобы
  /// заметить новые сообщения и показать уведомления.
  ///
  /// Для открытого канала обновление не запускается, если оно уже идёт
  /// (см. [refreshChat]).
  Future<void> pollOnce() async {
    if (_disposed) return;
    final startEpoch = _epoch;
    if (!await _stillCurrent(startEpoch)) return;
    await loadChannels(force: true);
    if (_disposed) return;
    // Связь могла восстановиться — продолжаем отправку очередей.
    _scheduleDrain();
    final selected = state.selectedChat;
    for (final chat in state.channels) {
      if (_disposed) return;
      if (chat == selected) {
        // Открытый канал обновляем через refreshChat (он сам защищён от
        // параллельных обновлений), но не в фоне-без-спиннера, чтобы
        // пользователь видел индикатор только при ручном обновлении.
        unawaited(refreshChat(chat, background: true));
      } else {
        await _syncChatHead(chat, fromPoll: true);
      }
    }
  }

  /// Приложение вернулось в активное состояние — проверяем обновления
  /// сразу.
  void onAppResumed() {
    if (_disposed || username.isEmpty) return;
    unawaited(pollOnce());
    _scheduleDrain();
  }

  /// Приложение ушло в фон: сохраняем черновики и очередь.
  void onAppPaused() {
    if (_disposed || username.isEmpty) return;
    unawaited(flushDrafts());
    unawaited(flushOutgoing());
    unawaited(flushNotifications());
  }

  /// Тихая проверка «головы» канала: последняя страница с сервера
  /// объединяется с кэшем, новые сообщения считаются/уведомляют.
  /// Не трогает состояние загрузки открытого чата и не перетирает его.
  Future<void> _syncChatHead(String chat, {required bool fromPoll}) async {
    if (_disposed) return;
    final startEpoch = _epoch;
    if (!await _stillCurrent(startEpoch)) return;
    if (_loadingChannels.contains(chat) || _refreshing.contains(chat)) return;
    final gen = _generations[chat] ?? 0;
    final epoch = _epoch;
    try {
      final page = await _api.channelMessages(chat, limit: 20);
      if (!_isCurrent(chat, gen, epoch)) return;
      final latest = chatOf(chat);
      final merged = mergeMessages(latest.messages, page.messages);
      final updated = latest.copyWith(
        messages: merged,
        loaded: true,
        fromCache: false,
        hasMore: latest.messages.isEmpty ? page.hasMore : latest.hasMore,
        clearRefreshError: fromPoll,
      );
      _setChat(chat, updated);
      unawaited(_cache.saveChat(username, CachedChat(
        chat: chat,
        messages: merged,
        hasMore: updated.hasMore,
        syncedAt: DateTime.now(),
      )));
      _set(state.copyWith(offline: false));
      _processIncoming(chat, page.messages);
      _downloadImagesFrom(chat, merged);
    } on ApiException catch (e) {
      _maybeExpire(e);
      if (!_isCurrent(chat, gen, epoch)) return;
      if (e.kind == ApiErrorKind.network) {
        _set(state.copyWith(offline: true));
      }
      // Ошибка фоновой проверки не стирает кэш и не показывает ошибку
      // открытому чату (для него есть refreshChat).
    }
  }

  // ------------------------------------------------------ загрузка картинок

  /// Скачивает миниатюры (и полные картинки) сообщений в локальный кэш,
  /// чтобы они были доступны офлайн. Повторно не качает то, что уже есть.
  void _downloadImagesFrom(String chat, List<ChatMessage> messages) {
    final account = username;
    for (final m in messages) {
      final link = m.imageLink;
      if (link == null) continue;
      final key = '$account|$link';
      if (_downloadingImages.contains(key)) continue;
      _downloadingImages.add(key);
      unawaited(_cacheImage(account, link, thumb: true));
      unawaited(_cacheImage(account, link, thumb: false));
    }
  }

  Future<void> _cacheImage(
    String account,
    String link, {
    required bool thumb,
  }) async {
    try {
      if (thumb) {
        if (await _imageCache.readThumb(account, link) != null) return;
      } else {
        if (await _imageCache.readFull(account, link) != null) return;
      }
      final url = thumb
          ? _api.thumbUrl(link)
          : _api.imgUrl(link);
      final bytes = await _imageDownloader.download(url);
      if (_disposed) return;
      if (thumb) {
        await _imageCache.saveThumb(account, link, bytes);
      } else {
        await _imageCache.saveFull(account, link, bytes);
      }
    } on ApiException catch (e) {
      _maybeExpire(e);
    } catch (_) {
      // Кэширование картинок — best effort.
    } finally {
      _downloadingImages.remove('$account|$link');
    }
  }

  // -------------------------------------------------------------- вебсокет

  /// Новое сообщение с WebSocket.
  void onNewMessage(ChatMessage message) {
    final chat = message.to;
    final current = chatOf(chat);
    // Обновляем только уже загруженные (или кэшированные) каналы: иначе
    // сообщение попадёт в ленту при открытии.
    if (!current.loaded && current.messages.isEmpty) return;
    final gen = _generations[chat] ?? 0;
    final epoch = _epoch;
    if (!_isCurrent(chat, gen, epoch)) return;
    if (current.messages.any((m) => m.id == message.id)) return;
    final isOpen = state.selectedChat == chat;
    final atBottom = isOpen && _atBottom.contains(chat);
    final merged = mergeMessages(current.messages, [message]);
    final updated = current.copyWith(
      messages: merged,
      bufferedNew: (isOpen && !atBottom) ? current.bufferedNew + 1 : current.bufferedNew,
    );
    _setChat(chat, updated);
    unawaited(_cache.saveChat(username, CachedChat(
      chat: chat,
      messages: merged,
      hasMore: updated.hasMore,
      syncedAt: DateTime.now(),
    )));
    _downloadImagesFrom(chat, [message]);

    final notif = notificationOf(chat);
    final own = message.from == username;
    final maxKnown = message.id > notif.lastNotifiedId ? message.id : notif.lastNotifiedId;
    if (isOpen && atBottom) {
      // Пользователь в конце открытого чата — сообщение сразу прочитано.
      if (!own || notif.lastReadId < message.id) {
        _setNotification(
          chat,
          notif.copyWith(lastNotifiedId: maxKnown, lastReadId: maxKnown),
        );
      }
      return;
    }
    if (own) {
      // Своё сообщение не уведомляет и не считается новым.
      if (maxKnown > notif.lastNotifiedId) {
        _setNotification(chat, notif.copyWith(lastNotifiedId: maxKnown));
      }
      return;
    }
    if (message.id <= notif.lastNotifiedId) return;
    final next = notif.copyWith(
      lastNotifiedId: message.id,
      unread: notif.unread + 1,
    );
    _setNotification(chat, next);
    if (!isOpen && !next.muted) {
      unawaited(_notifyNewMessages(chat, 1));
    }
  }

  void setConnectionLost(bool lost) {
    if (state.connectionLost == lost) return;
    _set(state.copyWith(connectionLost: lost));
    if (!lost) {
      // WebSocket снова подключён — похоже, связь восстановилась: сразу
      // проверяем обновления и продолжаем отправку очереди.
      onAppResumed();
    }
  }

  // ------------------------------------------------- настройки уведомлений

  /// Запомнить, разрешены ли уведомления на устройстве (для баннера).
  void setNotificationsAllowed(bool allowed) {
    if (state.notificationsAllowed == allowed) return;
    _set(state.copyWith(notificationsAllowed: allowed));
  }

  /// Включить/выключить уведомления канала (сохраняется после перезапуска;
  /// счётчик непрочитанного продолжает работать).
  void setMuted(String chat, bool muted) {
    final current = notificationOf(chat);
    if (current.muted == muted) return;
    _setNotification(chat, current.copyWith(muted: muted));
    if (muted) {
      unawaited(_notifier.cancel(notificationIdFor(chat)));
    }
  }

  void toggleMuted(String chat) => setMuted(chat, !isMuted(chat));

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

  /// Немедленно сохранить очередь исходящих.
  Future<void> flushOutgoing() async {
    await _flushOutgoing();
  }

  Future<void> _flushOutgoing() async {
    final payload = <String, List<OutgoingMessage>>{};
    state.chats.forEach((chat, view) {
      final pending = view.outgoing.where((m) => !m.isSent).toList();
      if (pending.isNotEmpty) payload[chat] = pending;
    });
    await _outgoingStorage.save(username, payload);
  }

  // ------------------------------------------------------- очередь отправки

  /// Добавить сообщение в очередь и (если можно) начать отправку.
  ///
  /// Пока нет связи, сообщение сразу появляется в переписке со статусом
  /// «В очереди» и сохраняется на устройстве. Отправка начинается, когда
  /// есть связь; в каждом канале сообщения отправляются по одному в
  /// порядке добавления.
  Future<void> enqueueText(String chat, String text, String localId) async {
    if (text.trim().isEmpty) return;
    final current = chatOf(chat);
    if (current.outgoing.any((m) => m.localId == localId)) return;
    final item = OutgoingMessage(
      localId: localId,
      chat: chat,
      text: text,
      kind: OutgoingKind.queued,
      createdAt: DateTime.now(),
    );
    _inflight[localId] = item;
    _setChat(chat, current.copyWith(outgoing: [...current.outgoing, item]));
    await _flushOutgoing();
    _scheduleDrain();
  }

  /// Совместимость с lab3: поставить сообщение в очередь и, если связь есть,
  /// сразу отправить. Повторный вызов с тем же [localId] ничего не добавляет.
  Future<void> sendText(String chat, String text, String localId) async {
    if (_sending.contains(localId)) return;
    final existing =
        chatOf(chat).outgoing.where((m) => m.localId == localId).firstOrNull;
    if (existing == null) {
      await enqueueText(chat, text, localId);
    } else if (!existing.isSending && !existing.isSent) {
      await retrySend(chat, localId);
    }
    // Дожидаемся, пока элемент попробуют отправить в этой попытке.
    await _waitForSettled(chat, localId);
  }

  /// Дождаться, пока элемент [localId] перестанет быть «В очереди» /
  /// «Отправляется» (для тестов и совместимости с lab3).
  Future<void> _waitForSettled(String chat, String localId) async {
    for (var i = 0; i < 50; i++) {
      final item = chatOf(chat).outgoing
          .where((m) => m.localId == localId)
          .firstOrNull;
      if (item == null || (!item.isQueued && !item.isSending)) return;
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Изменить текст сообщения, пока его отправка не началась.
  /// Возвращает `true`, если удалось.
  bool editQueued(String chat, String localId, String newText) {
    if (newText.trim().isEmpty) return false;
    final current = chatOf(chat);
    final index = current.outgoing.indexWhere((m) => m.localId == localId);
    if (index < 0) return false;
    final item = current.outgoing[index];
    if (!item.canEdit) return false;
    final updated = item.copyWith(text: newText);
    _inflight[localId] = updated;
    final list = [...current.outgoing];
    list[index] = updated;
    _setChat(chat, current.copyWith(outgoing: list));
    unawaited(_flushOutgoing());
    return true;
  }

  /// Отменить сообщение из очереди, пока его отправка не началась.
  /// Удаляет элемент из ленты (сообщения на сервере ещё нет).
  bool cancelQueued(String chat, String localId) {
    final current = chatOf(chat);
    final index = current.outgoing.indexWhere((m) => m.localId == localId);
    if (index < 0) return false;
    final item = current.outgoing[index];
    if (!item.canEdit) return false;
    _inflight.remove(localId);
    final list = [...current.outgoing]..removeAt(index);
    _setChat(chat, current.copyWith(outgoing: list));
    unawaited(_flushOutgoing());
    return true;
  }

  /// Убрать неподтверждённое/отклонённое сообщение из очереди (оно не
  /// удаляется с сервера — если сервер его принял, оно останется в
  /// переписке).
  void removeFromQueue(String chat, String localId) {
    final current = chatOf(chat);
    final item = current.outgoing.where((m) => m.localId == localId).firstOrNull;
    if (item == null || item.isSending) return;
    _inflight.remove(localId);
    final list = current.outgoing.where((m) => m.localId != localId).toList();
    _setChat(chat, current.copyWith(outgoing: list));
    unawaited(_flushOutgoing());
    _scheduleDrain();
  }

  /// Ручной повтор после «Не удалось подтвердить отправку» или ошибки.
  ///
  /// Повтор обновляет тот же элемент (`localId`), а не добавляет копию.
  /// Перед повтором вызывающий код должен показать предупреждение о
  /// возможном дубле, если [OutgoingMessage.retryNeedsWarning].
  Future<void> retrySend(String chat, String localId) async {
    final item = _inflight[localId] ??
        chatOf(chat).outgoing.where((m) => m.localId == localId).firstOrNull;
    if (item == null) return;
    if (_sending.contains(localId)) return;
    final current = chatOf(chat);
    final updated = item.copyWith(kind: OutgoingKind.queued);
    _inflight[localId] = updated;
    final exists = current.outgoing.any((m) => m.localId == localId);
    _setChat(
      chat,
      current.copyWith(
        outgoing: exists
            ? [
                for (final m in current.outgoing)
                  if (m.localId == localId) updated else m,
              ]
            : [...current.outgoing, updated],
      ),
    );
    await _flushOutgoing();
    _scheduleDrain(force: true);
    await _waitForSettled(chat, localId);
  }

  /// Вернуть текст в редактор и убрать элемент из ленты (совместимость с
  /// лаб. 3; для элементов в очереди доступна отмена).
  void returnToEditor(String chat, String localId) {
    final item = _inflight.remove(localId) ??
        chatOf(chat).outgoing.where((m) => m.localId == localId).firstOrNull;
    if (item == null || item.isSending) return;
    final current = chatOf(chat);
    _setChat(
      chat,
      current.copyWith(
        outgoing: current.outgoing.where((m) => m.localId != localId).toList(),
      ),
    );
    updateDraft(chat, item.text);
    unawaited(_flushOutgoing());
  }

  /// Запуск обработки очереди (после запуска с сессией, восстановления
  /// связи, добавления/повтора сообщения). Выполняется сразу; защита от
  /// повторного входа — [_draining]/[_drainScheduled].
  void _scheduleDrain({bool force = false}) {
    if (_disposed || _drainScheduled) return;
    if (username.isEmpty) return;
    _drainScheduled = true;
    unawaited(_drainQueues().whenComplete(() => _drainScheduled = false));
  }

  /// Очереди всех каналов: в каждом канале сообщения отправляются по
  /// одному в порядке добавления; если первое сообщение канала не
  /// подтверждено (неопределённый результат или ошибка), очередь этого
  /// канала ждёт, а в других каналах отправка продолжается.
  Future<void> _drainQueues() async {
    if (_disposed) return;
    final epoch = _epoch;
    final chats = state.chats.keys.toList();
    // В каждом канале — своя независимая очередь; запускаем параллельно,
    // внутри канала сообщения уходят строго по одному.
    await Future.wait([
      for (final chat in chats)
        if (!_disposed && epoch == _epoch) _drainChannel(chat, epoch),
    ]);
  }

  Future<void> _drainChannel(String chat, int epoch) async {
    while (!_disposed && epoch == _epoch) {
      if (_draining.contains(chat)) return;
      final view = chatOf(chat);
      // Первый неподтверждённый элемент в порядке добавления.
      final index = view.outgoing.indexWhere((m) => m.isQueued);
      if (index < 0) return;
      // До него не должно быть элементов, ожидающих выяснения результата
      // (indeterminate/failed/sending) — очередь канала ждёт.
      final blocker = view.outgoing.take(index).any(
        (m) => m.isIndeterminate || m.isFailed || m.isSending,
      );
      if (blocker) return;
      final item = view.outgoing[index];
      _draining.add(chat);
      try {
        await _sendQueued(chat, item, epoch);
      } finally {
        _draining.remove(chat);
      }
      // После ошибки/неопределённого результата очередь канала стоит.
      final after = chatOf(chat);
      final sent = after.outgoing.where((m) => m.localId == item.localId).firstOrNull;
      if (sent == null || sent.isSent) {
        // Переходим к следующему в очереди (если сервер подтвердил).
        continue;
      }
      return;
    }
  }

  Future<void> _sendQueued(String chat, OutgoingMessage item, int epoch) async {
    if (_sending.contains(item.localId)) return;
    _sending.add(item.localId);
    // Перед запросом сохраняем статус «Отправляется»: если приложение
    // закроется во время запроса, после перезапуска элемент будет
    // «Не удалось подтвердить отправку».
    final sending = item.copyWith(kind: OutgoingKind.sending);
    _inflight[item.localId] = sending;
    _replaceOutgoing(chat, item.localId, sending);
    await _flushOutgoing();
    try {
      final id = await _api.sendText(
        from: username,
        to: chat,
        text: sending.text,
      );
      if (_disposed || epoch != _epoch) {
        // Сессия закончилась/сменилась: элемент остаётся в очереди как
        // неопределённый — его сохранили как sending при запросе, и при
        // чтении с диска он станет indeterminate.
        return;
      }
      final latest = chatOf(chat);
      final confirmed = sending.copyWith(kind: OutgoingKind.sent, serverId: id);
      _inflight.remove(item.localId);
      final message = ChatMessage(
        id: id,
        from: username,
        to: chat,
        time: DateTime.now(),
        text: sending.text,
      );
      final merged = mergeMessages(latest.messages, [message]);
      _setChat(
        chat,
        latest.copyWith(
          messages: merged,
          outgoing: [
            for (final m in latest.outgoing)
              if (m.localId == item.localId) confirmed else m,
          ],
        ),
      );
      // Черновик очищается, только если в нём всё ещё ровно отправленный
      // текст. Если пользователь успел набрать новый — он сохраняется.
      if (draftOf(chat) == sending.text) {
        updateDraft(chat, '');
      }
      unawaited(_cache.saveChat(username, CachedChat(
        chat: chat,
        messages: merged,
        hasMore: latest.hasMore,
        syncedAt: DateTime.now(),
      )));
      await _flushOutgoing();
    } on ApiException catch (e) {
      if (e.kind == ApiErrorKind.unauthorized) {
        // 401: сервер явно не принял сообщение. Возвращаем его в очередь и
        // сохраняем на диск, чтобы после повторного входа в тот же аккаунт
        // отправка продолжилась. Только после этого завершаем сессию.
        final queued = sending.copyWith(kind: OutgoingKind.queued);
        _inflight[item.localId] = queued;
        _replaceOutgoing(chat, item.localId, queued);
        await _flushOutgoing();
        _maybeExpire(e);
        return;
      }
      if (_disposed || epoch != _epoch) return;
      // Классификация результата:
      // * network / request (4xx) — запрос точно не принят: возвращаем в
      //   очередь, ждём связи или ручного действия;
      // * indeterminate (таймаут/обрыв после отправки) или server (5xx) —
      //   сервер мог уже принять сообщение: «Не удалось подтвердить
      //   отправку», повтор только вручную с предупреждением о дубле.
      final OutgoingKind kind;
      if (e.kind == ApiErrorKind.network || e.kind == ApiErrorKind.request) {
        kind = OutgoingKind.queued;
      } else {
        kind = OutgoingKind.indeterminate;
      }
      if (kind == OutgoingKind.queued) {
        // Сообщение не ушло — оставляем в очереди (в конце, чтобы не
        // блокировать остальные? Нет: порядок сохраняем — элемент на своём
        // месте, очередь канала ждёт восстановления связи).
        final queued = sending.copyWith(kind: OutgoingKind.queued);
        _inflight[item.localId] = queued;
        _replaceOutgoing(chat, item.localId, queued);
        await _flushOutgoing();
        return;
      }
      final failed = sending.copyWith(kind: kind);
      _inflight[item.localId] = failed;
      _replaceOutgoing(chat, item.localId, failed);
      await _flushOutgoing();
    } finally {
      _sending.remove(item.localId);
    }
  }

  void _replaceOutgoing(String chat, String localId, OutgoingMessage next) {
    final latest = chatOf(chat);
    _setChat(
      chat,
      latest.copyWith(
        outgoing: [
          for (final m in latest.outgoing)
            if (m.localId == localId) next else m,
        ],
      ),
    );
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
