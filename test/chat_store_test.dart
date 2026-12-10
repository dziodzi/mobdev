import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mobdev/data/chat_api.dart';
import 'package:mobdev/data/local_store.dart';
import 'package:mobdev/data/models.dart';
import 'package:mobdev/state/chat_store.dart';

ChatMessage message(int id) => ChatMessage(
  id: '$id',
  from: 'tester',
  to: 'test@channel',
  text: 'message $id',
  imagePath: null,
  time: DateTime.fromMillisecondsSinceEpoch(0),
);

class FakeApi extends ChatApi {
  FakeApi() : super(http.Client());
  bool failSend = false;
  bool unauthorizedMessages = false;
  Completer<List<ChatMessage>>? delayedPage;
  final calls = <int?>[];
  @override
  Future<String> login(String username, String password) async => 'token';
  @override
  Future<List<String>> channels(String token) async => ['test@channel'];
  @override
  Future<List<ChatMessage>> messages(
    String channel,
    String token, {
    int? before,
  }) async {
    calls.add(before);
    if (unauthorizedMessages) {
      throw const ApiFailure(FailureKind.unauthorized);
    }
    if (delayedPage != null) return delayedPage!.future;
    if (before == null) {
      return List.generate(20, (index) => message(40 - index));
    }
    return [message(21), ...List.generate(19, (index) => message(20 - index))];
  }

  @override
  Future<String> send(
    String channel,
    String username,
    String token,
    String text,
  ) async {
    if (failSend) throw const ApiFailure(FailureKind.network);
    return '42';
  }

  @override
  Future<void> logout(String token) async {}
}

class MemoryStore extends LocalStore {
  MemoryStore() : super(const FlutterSecureStorage());
  (String, String)? session;
  final Map<String, Map<String, String>> savedDrafts = {};
  final Map<String, Map<String, List<OutgoingMessage>>> savedOutbox = {};
  @override
  Future<(String, String)?> readSession() async => session;
  @override
  Future<void> saveSession(String user, String token) async =>
      session = (user, token);
  @override
  Future<void> clearSession() async => session = null;
  @override
  Future<Map<String, String>> readDrafts(String user) async =>
      Map.of(savedDrafts[user] ?? {});
  @override
  Future<void> saveDrafts(String user, Map<String, String> drafts) async =>
      savedDrafts[user] = Map.of(drafts);
  @override
  Future<void> clearDrafts(String user) async => savedDrafts.remove(user);
  @override
  Future<Map<String, List<OutgoingMessage>>> readOutbox(String user) async =>
      savedOutbox[user]?.map((key, value) => MapEntry(key, List.of(value))) ??
      {};
  @override
  Future<void> saveOutbox(
    String user,
    Map<String, List<OutgoingMessage>> outbox,
  ) async => savedOutbox[user] = outbox.map(
    (key, value) => MapEntry(key, List.of(value)),
  );
  @override
  Future<void> clearOutbox(String user) async => savedOutbox.remove(user);
}

void main() {
  test(
    'pagination deduplicates messages and requests at most 20 per page',
    () async {
      final api = FakeApi();
      final store = ChatStore(api, MemoryStore());
      await store.bootstrap();
      await store.login('tester', 'password');
      await store.loadMessages('test@channel');
      expect(store.stateFor('test@channel').messages.length, 20);
      await store.loadOlder('test@channel');
      expect(api.calls, [null, 21]);
      expect(store.stateFor('test@channel').messages.length, 39);
      expect(
        store.stateFor('test@channel').messages.map((m) => m.id).toSet().length,
        39,
      );
    },
  );

  test('failed send stays visible; retry updates the same item', () async {
    final api = FakeApi()..failSend = true;
    final local = MemoryStore();
    final store = ChatStore(api, local);
    await store.bootstrap();
    await store.login('tester', 'password');
    store.setDraft('test@channel', '  hello  ');
    await store.send('test@channel');
    final state = store.stateFor('test@channel');
    expect(state.outgoing.single.status, DeliveryStatus.unconfirmed);
    expect(state.outgoing.single.text, 'hello');
    expect(store.drafts['test@channel'], '');
    final restarted = ChatStore(api, local);
    await restarted.bootstrap();
    expect(restarted.stateFor('test@channel').outgoing.single.text, 'hello');
    expect(
      restarted.stateFor('test@channel').outgoing.single.status,
      DeliveryStatus.unconfirmed,
    );
    api.failSend = false;
    await store.retrySend('test@channel', state.outgoing.single.localId);
    expect(state.outgoing.length, 1);
    expect(state.outgoing.single.status, DeliveryStatus.sent);
    expect(state.outgoing.single.serverId, '42');
    expect(local.savedOutbox['tester'], isEmpty);
  });

  test('drafts are separated and cleared on logout', () async {
    final local = MemoryStore();
    final store = ChatStore(FakeApi(), local);
    await store.bootstrap();
    await store.login('alice', 'password');
    store.setDraft('one', 'first');
    store.setDraft('two', 'second');
    await Future<void>.delayed(Duration.zero);
    expect(local.savedDrafts['alice'], {'one': 'first', 'two': 'second'});
    await store.logout();
    expect(local.savedDrafts['alice'], isNull);
    await store.login('bob', 'password');
    expect(store.drafts, isEmpty);
  });

  test('late channel response cannot restore data after logout', () async {
    final api = FakeApi();
    final store = ChatStore(api, MemoryStore());
    await store.bootstrap();
    await store.login('tester', 'password');
    api.delayedPage = Completer<List<ChatMessage>>();
    final pending = store.loadMessages('test@channel');
    await store.logout();
    api.delayedPage!.complete([message(1)]);
    await pending;
    expect(store.loggedIn, false);
    expect(store.chats, isEmpty);
  });

  test('a protected 401 ends the session once', () async {
    final api = FakeApi();
    final local = MemoryStore();
    final store = ChatStore(api, local);
    await store.bootstrap();
    await store.login('tester', 'password');
    api.unauthorizedMessages = true;
    await Future.wait([
      store.loadMessages('one@channel'),
      store.loadMessages('two@channel'),
    ]);
    expect(store.loggedIn, false);
    expect(store.sessionExpired, true);
    expect(store.chats, isEmpty);
  });
}
