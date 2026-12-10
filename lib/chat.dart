import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const apiRoot = 'https://faerytea.name';

class ChatMessage {
  ChatMessage(this.id, this.from, this.to, this.text, this.image, this.time);
  final String id, from, to, text, image, time;
  factory ChatMessage.fromJson(Map<String, dynamic> j) {
    final data = (j['data'] as Map?)?.cast<String, dynamic>() ?? {};
    return ChatMessage(
      '${j['id'] ?? ''}',
      '${j['from'] ?? ''}',
      '${j['to'] ?? ''}',
      '${(data['Text'] as Map?)?['text'] ?? ''}',
      '${(data['Image'] as Map?)?['link'] ?? ''}',
      '${j['time'] ?? ''}',
    );
  }
  Map<String, dynamic> toJson() => {
    'id': id,
    'from': from,
    'to': to,
    'data': image.isNotEmpty
        ? {
            'Image': {'link': image},
          }
        : {
            'Text': {'text': text},
          },
    'time': time,
  };
}

class Outgoing {
  Outgoing(this.localId, this.channel, this.text, this.state);
  final String localId, channel;
  String text, state; // queued, sending, uncertain
  factory Outgoing.fromJson(Map<String, dynamic> j) => Outgoing(
    '${j['localId']}',
    '${j['channel']}',
    '${j['text']}',
    '${j['state']}',
  );
  Map<String, dynamic> toJson() => {
    'localId': localId,
    'channel': channel,
    'text': text,
    'state': state,
  };
}

class ApiError implements Exception {
  ApiError(this.code, this.message);
  final int code;
  final String message;
  @override
  String toString() => message;
}

class ChatApi {
  final _client = http.Client();
  Future<http.Response> _request(
    String method,
    String path, {
    String? token,
    Object? body,
    Map<String, String>? query,
  }) async {
    final uri = Uri.parse('$apiRoot$path').replace(queryParameters: query);
    try {
      final headers = <String, String>{
        'X-Auth-Token': ?token,
        if (body != null) 'Content-Type': 'application/json',
      };
      final response = method == 'POST'
          ? await _client
                .post(uri, headers: headers, body: jsonEncode(body))
                .timeout(const Duration(seconds: 12))
          : await _client
                .get(uri, headers: headers)
                .timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiError(
          response.statusCode,
          response.body.isEmpty ? 'HTTP ${response.statusCode}' : response.body,
        );
      }
      return response;
    } on ApiError {
      rethrow;
    } on Exception catch (e) {
      throw ApiError(0, 'Нет связи с сервером: $e');
    }
  }

  Future<String> login(String name, String password) async => (await _request(
    'POST',
    '/login',
    body: {'name': name, 'pwd': password},
  )).body.trim();
  Future<List<String>> channels() async =>
      (jsonDecode((await _request('GET', '/channels')).body) as List)
          .map((e) => '$e')
          .toList();
  Future<List<ChatMessage>> messages(String channel, {String? before}) async {
    final query = {'limit': '20', 'reverse': 'true', 'lastKnownId': ?before};
    final data = jsonDecode(
      (await _request(
        'GET',
        '/channel/${Uri.encodeComponent(channel)}',
        query: query,
      )).body,
    ) as List;
    return data
        .map((e) => ChatMessage.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<String> send(
    String token,
    String name,
    String channel,
    String text,
  ) async {
    final r = await _request(
      'POST',
      '/messages',
      token: token,
      body: {
        'from': name,
        'to': channel,
        'data': {
          'Text': {'text': text},
        },
      },
    );
    return r.body.trim();
  }

  Future<void> logout(String token) async {
    try {
      await _request('POST', '/logout', token: token);
    } catch (_) {}
  }

  Future<List<int>> image(
    String path, {
    required bool thumbnail,
  }) async => (await _request(
    'GET',
    '/${thumbnail ? 'thumb' : 'img'}/${path.split('/').map(Uri.encodeComponent).join('/')}',
  )).bodyBytes;
}

class ChatStore extends ChangeNotifier with WidgetsBindingObserver {
  ChatStore({ChatApi? api}) : api = api ?? ChatApi();
  final ChatApi api;
  final _secure = const FlutterSecureStorage();
  final notifications = FlutterLocalNotificationsPlugin();
  SharedPreferences? _prefs;
  String? user, token, activeChannel, pendingChannel;
  bool initialized = false,
      loadingChannels = false,
      refreshing = false,
      notificationPermission = false;
  String? error;
  final channels = <String>[];
  final messages = <String, List<ChatMessage>>{};
  final loaded = <String>{};
  final olderEnd = <String>{};
  final updating = <String>{};
  final unread = <String, int>{};
  final quiet = <String>{};
  final drafts = <String, String>{};
  final queue = <Outgoing>[];
  final imagePaths = <String, String>{};
  final imageOrder = <String>[];
  final newestSeen = <String, String>{};
  final atBottom = <String, bool>{};
  Timer? _timer;
  StreamSubscription<List<ConnectivityResult>>? _connectivity;
  int _epoch = 0;
  bool _checking = false;
  bool _foreground = true;
  String get accountKey => 'lab4_${Uri.encodeComponent(user ?? '')}';
  bool get loggedIn => user != null && token != null;

  Future<void> init() async {
    WidgetsBinding.instance.addObserver(this);
    _prefs = await SharedPreferences.getInstance();
    const settings = AndroidInitializationSettings('@mipmap/ic_launcher');
    await notifications.initialize(
      settings: const InitializationSettings(android: settings),
      onDidReceiveNotificationResponse: (r) => _notificationTap(r.payload),
    );
    final details = await notifications.getNotificationAppLaunchDetails();
    if (details?.didNotificationLaunchApp ?? false) {
      pendingChannel = details?.notificationResponse?.payload;
    }
    user = await _secure.read(key: 'user');
    token = await _secure.read(key: 'token');
    notificationPermission =
        await notifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.areNotificationsEnabled() ??
        false;
    if (loggedIn) {
      await _loadAccount();
      checkUpdates();
    }
    _connectivity = Connectivity().onConnectivityChanged.listen((event) {
      if (!event.contains(ConnectivityResult.none) && loggedIn && _foreground) {
        checkUpdates();
        drainQueue();
      }
    });
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (loggedIn && _foreground) checkUpdates();
    });
    initialized = true;
    notifyListeners();
  }

  Future<void> _notificationTap(String? payload) async {
    if (payload == null || payload.isEmpty) return;
    pendingChannel = payload;
    await _prefs?.setString('pending_channel', payload);
    notifyListeners();
  }

  String? takePendingChannel() {
    final raw = pendingChannel ?? _prefs?.getString('pending_channel');
    if (raw == null) return null;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (data['user'] != user) return null;
      pendingChannel = null;
      _prefs?.remove('pending_channel');
      return '${data['channel']}';
    } catch (_) {
      pendingChannel = null;
      _prefs?.remove('pending_channel');
      return raw;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && loggedIn) {
      checkUpdates();
      drainQueue();
    }
  }

  Future<bool> login(String name, String password) async {
    error = null;
    notifyListeners();
    try {
      final result = await api.login(name, password);
      user = name;
      token = result;
      _epoch++;
      await _secure.write(key: 'user', value: name);
      await _secure.write(key: 'token', value: result);
      await _loadAccount();
      checkUpdates();
      drainQueue();
      notifyListeners();
      return true;
    } catch (e) {
      error = 'Не удалось войти: $e';
      notifyListeners();
      return false;
    }
  }

  Future<void> _loadAccount() async {
    channels.clear();
    messages.clear();
    loaded.clear();
    olderEnd.clear();
    unread.clear();
    quiet.clear();
    drafts.clear();
    queue.clear();
    imagePaths.clear();
    imageOrder.clear();
    newestSeen.clear();
    final raw = _prefs?.getString(accountKey);
    if (raw != null) {
      try {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        channels.addAll((j['channels'] as List? ?? []).map((e) => '$e'));
        (j['messages'] as Map? ?? {}).forEach((key, value) {
          messages['$key'] = (value as List)
              .map(
                (e) =>
                    ChatMessage.fromJson(Map<String, dynamic>.from(e as Map)),
              )
              .toList();
        });
        loaded.addAll((j['loaded'] as List? ?? []).map((e) => '$e'));
        (j['unread'] as Map? ?? {}).forEach(
          (key, value) => unread['$key'] = (value as num).toInt(),
        );
        quiet.addAll((j['quiet'] as List? ?? []).map((e) => '$e'));
        (j['drafts'] as Map? ?? {}).forEach(
          (key, value) => drafts['$key'] = '$value',
        );
        queue.addAll(
          (j['queue'] as List? ?? []).map(
            (e) => Outgoing.fromJson(Map<String, dynamic>.from(e as Map)),
          ),
        );
        for (final item in queue) {
          if (item.state == 'sending') item.state = 'uncertain';
        }
        (j['newestSeen'] as Map? ?? {}).forEach(
          (key, value) => newestSeen['$key'] = '$value',
        );
        (j['imagePaths'] as Map? ?? {}).forEach(
          (key, value) => imagePaths['$key'] = '$value',
        );
        imageOrder.addAll((j['imageOrder'] as List? ?? []).map((e) => '$e'));
      } catch (_) {
        error = 'Локальный кэш повреждён';
      }
    }
    notifyListeners();
  }

  Future<void> _save() async {
    if (user == null) return;
    final j = {
      'channels': channels,
      'messages': messages.map(
        (k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()),
      ),
      'loaded': loaded.toList(),
      'unread': unread,
      'quiet': quiet.toList(),
      'drafts': drafts,
      'queue': queue.map((e) => e.toJson()).toList(),
      'newestSeen': newestSeen,
      'imagePaths': imagePaths,
      'imageOrder': imageOrder,
    };
    await _prefs?.setString(accountKey, jsonEncode(j));
  }

  Future<void> logout({bool expired = false}) async {
    final oldUser = user, oldToken = token;
    _epoch++;
    user = null;
    token = null;
    activeChannel = null;
    await _secure.delete(key: 'token');
    await _secure.delete(key: 'user');
    if (!expired && oldUser != null) {
      await _prefs?.remove('lab4_${Uri.encodeComponent(oldUser)}');
      await clearImages(oldUser);
      await notifications.cancelAll();
      if (oldToken != null) api.logout(oldToken);
      channels.clear();
      messages.clear();
      queue.clear();
      unread.clear();
      drafts.clear();
    }
    error = expired ? 'Сессия истекла. Войдите в тот же аккаунт.' : null;
    notifyListeners();
  }

  void _authError(Object e) {
    if (e is ApiError && e.code == 401) logout(expired: true);
  }

  Future<void> checkUpdates() async {
    if (!loggedIn || _checking) return;
    _checking = true;
    error = null;
    loadingChannels = channels.isEmpty;
    refreshing = true;
    notifyListeners();
    final epoch = _epoch;
    try {
      final names = await api.channels();
      if (epoch != _epoch) return;
      channels
        ..clear()
        ..addAll(names);
      await _save();
      notifyListeners();
      for (var start = 0; start < names.length; start += 8) {
        if (epoch != _epoch) return;
        await Future.wait(
          names
              .skip(start)
              .take(8)
              .map((c) => refreshChannel(c, background: true)),
        );
      }
    } catch (e) {
      _authError(e);
      if (epoch == _epoch) {
        error = 'Показаны сохранённые данные. Обновление не удалось: $e';
      }
    } finally {
      _checking = false;
      refreshing = false;
      loadingChannels = false;
      notifyListeners();
    }
    await drainQueue();
  }

  Future<void> refreshChannel(String channel, {bool background = false}) async {
    if (updating.contains(channel) || !loggedIn) return;
    updating.add(channel);
    notifyListeners();
    final epoch = _epoch;
    try {
      final fresh = await api.messages(channel);
      if (epoch != _epoch) return;
      final wasLoaded = loaded.contains(channel);
      final prior = messages[channel] ?? [];
      final ids = prior.map((e) => e.id).toSet();
      final seen = newestSeen[channel];
      final arrived = wasLoaded
          ? fresh
                .where(
                  (m) =>
                      !ids.contains(m.id) &&
                      (seen == null || _idCompare(m.id, seen) > 0) &&
                      m.from != user,
                )
                .toList()
          : <ChatMessage>[];
      messages[channel] = _merge(prior, fresh);
      loaded.add(channel);
      if (fresh.isNotEmpty) {
        final highest = fresh
            .map((e) => e.id)
            .reduce((a, b) => _idCompare(a, b) > 0 ? a : b);
        if (seen == null || _idCompare(highest, seen) > 0) {
          newestSeen[channel] = highest;
        }
      }
      if (arrived.isNotEmpty &&
          (activeChannel != channel || atBottom[channel] != true)) {
        unread[channel] = (unread[channel] ?? 0) + arrived.length;
        if (!quiet.contains(channel) && notificationPermission) {
          await notifications.show(
            id: channel.hashCode & 0x7fffffff,
            title: 'Новые сообщения: $channel',
            body: '${arrived.length} новых сообщений',
            notificationDetails: const NotificationDetails(
              android: AndroidNotificationDetails(
                'chat_updates',
                'Новые сообщения',
                importance: Importance.high,
                priority: Priority.high,
              ),
            ),
            payload: jsonEncode({'user': user, 'channel': channel}),
          );
        }
      }
      await _save();
    } catch (e) {
      _authError(e);
      if (epoch == _epoch) {
        error = 'Показаны сохранённые данные. Обновление не удалось: $e';
      }
    } finally {
      updating.remove(channel);
      notifyListeners();
    }
  }

  int _idCompare(String a, String b) =>
      (int.tryParse(a) ?? 0).compareTo(int.tryParse(b) ?? 0);
  List<ChatMessage> _merge(List<ChatMessage> a, List<ChatMessage> b) {
    final map = <String, ChatMessage>{
      for (final m in a) m.id: m,
      for (final m in b) m.id: m,
    };
    final result = map.values.toList()..sort((x, y) => _idCompare(x.id, y.id));
    if (result.length > 200) return result.sublist(result.length - 200);
    return result;
  }

  Future<void> older(String channel) async {
    if (updating.contains(channel) ||
        olderEnd.contains(channel) ||
        !loaded.contains(channel)) {
      return;
    }
    final list = messages[channel] ?? [];
    if (list.isEmpty) {
      olderEnd.add(channel);
      notifyListeners();
      return;
    }
    updating.add(channel);
    notifyListeners();
    final epoch = _epoch;
    try {
      final page = await api.messages(channel, before: list.first.id);
      if (epoch != _epoch) return;
      if (page.length < 20) olderEnd.add(channel);
      messages[channel] = _merge(list, page);
      await _save();
    } catch (e) {
      _authError(e);
      error = 'Не удалось загрузить старые сообщения: $e';
    } finally {
      updating.remove(channel);
      notifyListeners();
    }
  }

  void openChannel(String channel) {
    activeChannel = channel;
    atBottom[channel] = true;
    notifyListeners();
    if (loggedIn) refreshChannel(channel);
  }

  void setAtBottom(String channel, bool value) {
    atBottom[channel] = value;
    if (value) markRead(channel);
  }

  Future<void> markRead(String channel) async {
    unread[channel] = 0;
    await _save();
    notifyListeners();
  }

  Future<void> setQuiet(String channel, bool value) async {
    value ? quiet.add(channel) : quiet.remove(channel);
    await _save();
    notifyListeners();
  }

  Future<void> setDraft(String channel, String value) async {
    drafts[channel] = value;
    await _save();
    notifyListeners();
  }

  Future<void> enableNotifications() async {
    notificationPermission =
        await notifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.requestNotificationsPermission() ??
        false;
    notifyListeners();
  }

  Future<void> enqueue(String channel, String text) async {
    if (text.trim().isEmpty || user == null) return;
    queue.add(
      Outgoing(
        DateTime.now().microsecondsSinceEpoch.toString(),
        channel,
        text.trim(),
        'queued',
      ),
    );
    drafts.remove(channel);
    await _save();
    notifyListeners();
    drainQueue();
  }

  Future<void> editOutgoing(Outgoing item, String text) async {
    if (item.state == 'queued') {
      item.text = text;
      await _save();
      notifyListeners();
    }
  }

  Future<void> removeOutgoing(Outgoing item) async {
    if (item.state != 'sending') {
      queue.remove(item);
      await _save();
      notifyListeners();
      drainQueue();
    }
  }

  Future<void> retryOutgoing(Outgoing item) async {
    if (item.state == 'uncertain') {
      item.state = 'queued';
      await _save();
      notifyListeners();
      drainQueue();
    }
  }

  final _sendingChannels = <String>{};
  Future<void> drainQueue() async {
    if (!loggedIn) return;
    final connection = await Connectivity().checkConnectivity();
    if (connection.contains(ConnectivityResult.none)) return;
    for (final channel in queue.map((e) => e.channel).toSet()) {
      _drainChannel(channel);
    }
  }

  Future<void> _drainChannel(String channel) async {
    if (_sendingChannels.contains(channel) || !loggedIn) return;
    _sendingChannels.add(channel);
    final epoch = _epoch;
    try {
      while (epoch == _epoch) {
        final items = queue.where((e) => e.channel == channel).toList();
        if (items.isEmpty ||
            items.first.state == 'uncertain' ||
            items.first.state == 'sending') {
          break;
        }
        final item = items.first;
        item.state = 'sending';
        await _save();
        notifyListeners();
        try {
          await api.send(token!, user!, channel, item.text);
          if (epoch != _epoch) break;
          queue.remove(item);
          await _save();
          notifyListeners();
          await refreshChannel(channel);
        } catch (e) {
          if (epoch != _epoch) break;
          item.state = 'uncertain';
          await _save();
          notifyListeners();
          _authError(e);
          break;
        }
      }
    } finally {
      _sendingChannels.remove(channel);
    }
  }

  Future<File?> cacheImage(String path, {required bool thumbnail}) async {
    if (user == null) return null;
    final key = '${thumbnail ? 't' : 'f'}:$path';
    final existing = imagePaths[key];
    if (existing != null && await File(existing).exists()) {
      return File(existing);
    }
    try {
      final bytes = await api.image(path, thumbnail: thumbnail);
      final dir = Directory(
        '${(await getApplicationDocumentsDirectory()).path}/lab4_images/${Uri.encodeComponent(user!)}',
      );
      await dir.create(recursive: true);
      final file = File(
        '${dir.path}/${DateTime.now().microsecondsSinceEpoch}_${thumbnail ? 't' : 'f'}.img',
      );
      await file.writeAsBytes(bytes);
      imagePaths[key] = file.path;
      imageOrder.remove(key);
      imageOrder.add(key);
      while (imageOrder.length > 40 || await _imageBytes() > 15 * 1024 * 1024) {
        final old = imageOrder.removeAt(0);
        final oldPath = imagePaths.remove(old);
        if (oldPath != null) {
          try {
            await File(oldPath).delete();
          } catch (_) {}
        }
      }
      await _save();
      notifyListeners();
      return file;
    } catch (_) {
      return null;
    }
  }

  Future<int> _imageBytes() async {
    var total = 0;
    for (final path in imagePaths.values) {
      try {
        total += await File(path).length();
      } catch (_) {}
    }
    return total;
  }

  Future<void> clearImages(String name) async {
    final dir = Directory(
      '${(await getApplicationDocumentsDirectory()).path}/lab4_images/${Uri.encodeComponent(name)}',
    );
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _connectivity?.cancel();
    super.dispose();
  }
}
