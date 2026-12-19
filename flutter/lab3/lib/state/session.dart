import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/api/chat_api.dart';
import '../data/storage/auth_storage.dart';
import '../data/storage/draft_storage.dart';
import '../data/storage/outgoing_storage.dart';
import 'workspace.dart';

/// Провайдеры внешних зависимостей. Переопределяются в `main()` и тестах.
final authStorageProvider = Provider<AuthStorage>((ref) {
  throw UnimplementedError('authStorageProvider must be overridden');
});

final chatApiProvider = Provider<ChatApi>((ref) {
  throw UnimplementedError('chatApiProvider must be overridden');
});

final draftStorageProvider = Provider<DraftStorage>((ref) {
  throw UnimplementedError('draftStorageProvider must be overridden');
});

final outgoingStorageProvider = Provider<OutgoingStorage>((ref) {
  throw UnimplementedError('outgoingStorageProvider must be overridden');
});

/// Текущая сессия.
sealed class SessionState {
  const SessionState();
}

/// Идёт восстановление сохранённой сессии.
class SessionRestoring extends SessionState {
  const SessionRestoring();
}

/// Пользователь не авторизован.
class SessionAnonymous extends SessionState {
  const SessionAnonymous({this.expired = false});

  /// Сессия была завершена сервером (401) или сохранённый токен истёк.
  final bool expired;
}

/// Вход выполнен.
class SessionAuthorized extends SessionState {
  const SessionAuthorized({required this.username, required this.token});

  final String username;
  final String token;
}

/// Проверка токена без изменения состояния чатов.
/// Реализуется [ChatApi] (см. `isTokenValid`).
typedef TokenProbe = ChatApi;

/// Номер поколения сессии: увеличивается при каждом входе/выходе/истечении.
/// От него зависит жизнь [workspaceProvider].
class SessionEpoch extends Notifier<int> {
  @override
  int build() => 0;

  void next() => state = state + 1;
}

final sessionEpochProvider = NotifierProvider<SessionEpoch, int>(
  SessionEpoch.new,
);

/// Управляет сессией: восстановление, вход, выход, завершение по 401.
///
/// Пароль нигде не хранится; в защищённом хранилище лежит только токен.
class SessionController extends Notifier<SessionState> {
  AuthStorage get _storage => ref.read(authStorageProvider);
  ChatApi get _api => ref.read(chatApiProvider);

  bool _busy = false;
  int _generation = 0;
  Future<void>? _ending;

  @override
  SessionState build() {
    Future<void>.microtask(restore);
    return const SessionRestoring();
  }

  /// Восстановление сессии при запуске.
  Future<void> restore() async {
    final generation = _generation;
    final Credentials? saved;
    try {
      saved = await _storage.read();
    } catch (_) {
      if (ref.mounted && generation == _generation) {
        state = const SessionAnonymous();
      }
      return;
    }
    if (saved == null) {
      if (ref.mounted && generation == _generation) {
        state = const SessionAnonymous();
      }
      return;
    }
    final valid = await _probeToken(saved);
    if (generation != _generation || !ref.mounted) return;
    if (valid) {
      state = SessionAuthorized(username: saved.username, token: saved.token);
    } else {
      // Сохранённый токен больше не действует — удаляем его и локальные данные.
      await _clearLocalData(saved.username);
      if (ref.mounted && generation == _generation) {
        state = const SessionAnonymous(expired: true);
      }
    }
  }

  /// 401 — недействителен; сетевые ошибки и 5xx не разлогинивают.
  Future<bool> _probeToken(Credentials saved) async {
    try {
      return await _api.isTokenValid(
        username: saved.username,
        token: saved.token,
      );
    } on ApiException catch (e) {
      return e.kind != ApiErrorKind.unauthorized;
    } catch (_) {
      return true;
    }
  }

  /// Вход. Возвращает ошибку последней попытки или null при успехе.
  /// Повторное нажатие во время запроса не отправляет новый запрос.
  Future<ApiException?> login(String username, String password) async {
    if (_busy) return null;
    _busy = true;
    try {
      final token = await _api.login(name: username, password: password);
      await _storage.save(Credentials(username: username, token: token));
      _generation++;
      ref.read(sessionEpochProvider.notifier).next();
      if (!ref.mounted) return null;
      state = SessionAuthorized(username: username, token: token);
      return null;
    } on ApiException catch (e) {
      return e;
    } finally {
      _busy = false;
    }
  }

  /// Выход по кнопке: отменяет запросы, удаляет сохранённые данные и
  /// (по возможности) сообщает серверу.
  Future<void> logout() => _endSession(expired: false);

  /// Сервер вернул 401. Сколько бы запросов одновременно ни получили 401,
  /// сессия завершается один раз.
  Future<void> expire() => _endSession(expired: true);

  Future<void> _endSession({required bool expired}) {
    final pending = _ending;
    if (pending != null) {
      // Второй одновременный 401 или повторное нажатие ничего не делают.
      return expired ? Future.value() : pending;
    }
    final current = state;
    if (current is! SessionAuthorized) return Future.value();
    final future = _doEnd(current, expired);
    _ending = future;
    future.whenComplete(() => _ending = null);
    return future;
  }

  Future<void> _doEnd(SessionAuthorized current, bool expired) async {
    _busy = true;
    _generation++;
    // Меняем поколение сразу: ответы незавершённых запросов отбрасываются,
    // а рабочее пространство уничтожается.
    ref.read(sessionEpochProvider.notifier).next();
    try {
      await _clearLocalData(current.username);
      if (!expired) {
        await _api.logout();
      }
    } finally {
      if (ref.mounted) {
        state = SessionAnonymous(expired: expired);
      }
      _busy = false;
    }
  }

  Future<void> _clearLocalData(String username) async {
    await _storage.clear();
    await ref.read(draftStorageProvider).clearUser(username);
    await ref.read(outgoingStorageProvider).clearUser(username);
  }
}

final sessionControllerProvider =
    NotifierProvider<SessionController, SessionState>(SessionController.new);

/// Рабочее пространство активной сессии.
///
/// Следит за сессией: при входе/выходе/истечении `build()` перезапускается,
/// состояние сбрасывается, а ответы незавершённых запросов отбрасываются,
/// поэтому данные прошлого пользователя не попадают на экран.
final workspaceProvider = NotifierProvider<WorkspaceNotifier, WorkspaceState>(
  WorkspaceNotifier.new,
);

/// Слушатель WebSocket активной сессии. Пересоздаётся при смене сессии.
final activeSocketProvider = Provider<SocketListener?>((ref) {
  final session = ref.watch(sessionControllerProvider);
  if (session is! SessionAuthorized) return null;
  final workspace = ref.watch(workspaceProvider.notifier);
  final listener = SocketListener(
    username: session.username,
    token: session.token,
    factory: ref.watch(socketFactoryProvider),
    wsBaseUrl: ref.watch(wsBaseUrlProvider),
    workspace: () => workspace,
  )..start();
  ref.onDispose(listener.stop);
  return listener;
});
