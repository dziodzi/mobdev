import 'dart:async';
import 'dart:convert';

import 'package:channels/api.dart';
import 'package:channels/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

import 'fakes.dart';

void main() {
  late ChatState m;
  late Memory vault;
  late Store db;
  late Inbox inbox;
  late Future<Response> Function(Request) handler;
  late Room r;
  late Api api;
  late int posts;
  late bool offline;
  Response page(List<int> ids) => Response(
    jsonEncode([
      for (final id in ids)
        {
          'id': '$id',
          'from': id == 13 ? 'A' : 'B',
          'data': {
            'Text': {'text': 'ok'},
          },
        },
    ]),
    200,
  );
  Future<void> idle() async {
    await Future<void>.delayed(Duration.zero);
    await m.saved;
  }

  setUp(() async {
    posts = 0;
    offline = false;
    vault = Memory();
    db = Store();
    inbox = Inbox();
    handler = (req) async => page([10]);
    api = Api(
      MockClient((req) async {
        if (offline) throw ClientException('offline');
        switch (req.url.path) {
          case '/login':
            return Response('ok', 200);
          case '/logout':
          case '/channels':
            return Response('[]', 200);
          case '/messages':
            posts++;
        }
        return handler(req);
      }),
    );
    m = ChatState(api, vault, db, alerts: inbox);
    await m.login('A', 'test');
    m.select('a');
    r = m.current!;
    await idle();
  });
  test('Reject blanks and double taps, persist sending before POST, keep later edits', () async {
    final result = Completer<Response>();
    handler = (req) {
      expect(
        db.records[m.account]!['room:a']!['queue'][0]['status'],
        'sending',
      );
      return result.future;
    };
    m.edit(r, ' \n ');
    await m.send(r);
    expect(posts, 0);
    m.edit(r, 'first');
    final sent = m.send(r);
    await m.send(r);
    await idle();
    final recovered = ChatState(api, vault, db, alerts: inbox);
    await recovered.restore();
    expect(recovered.rooms['a']!.queue.single.status, Delivery.unknown);
    m.edit(r, 'second');
    result.complete(Response('42', 200));
    await sent;
    expect(posts, 1);
    expect(r.messages[42]!.text, 'first');
    expect(r.draft, 'second');
  });
  test('Uncertain head blocks just one room until manual retry', () async {
    handler = (req) async {
      if (req.method == 'GET') return page([10]);
      if (posts == 1) throw ClientException('lost');
      return Response('${posts + 10}', 200);
    };
    m.edit(r, 'first');
    await m.send(r);
    m.edit(r, 'second');
    await m.send(r);
    await m.check();
    expect(posts, 1);
    final other = m.room('b');
    m.edit(other, 'independent');
    await m.send(other);
    expect(posts, 2);
    expect(r.queue.first.status, Delivery.unknown);
    await m.retry(r, r.queue.first);
    expect(posts, 4);
    expect(r.queue, isEmpty);
    expect(r.messages[13]!.text, 'first');
    expect(r.messages[14]!.text, 'second');
  });
  test(
    'Queue edit, cancellation, offline restart, reconnect in FIFO order',
    () async {
      offline = true;
      for (final text in ['x', 'y', 'z']) {
        m.edit(r, text);
        await m.send(r);
      }
      m.change(r, r.queue.first, 'changed');
      m.remove(r, r.queue[1]);
      await idle();
      m = ChatState(api, vault, db, alerts: inbox);
      await m.restore();
      await idle();
      r = m.rooms['a']!;
      expect(r.queue.map((i) => i.text), ['changed', 'z']);
      expect(r.messages.keys, [10]);
      handler = (req) async => Response('${posts + 10}', 200);
      offline = false;
      await m.check();
      await idle();
      expect(r.history.map((x) => x.text), ['z', 'changed', 'ok']);
      expect(r.queue, isEmpty);
    },
  );
  test('Older pages preserve messages on 503 and merge by id', () async {
    final urls = <Uri>[];
    handler = (req) async {
      urls.add(req.url);
      if (urls.length == 2) return Response('', 503);
      return page([for (int i = 29; i >= 10; i--) i]);
    };
    await m.load(r);
    await m.load(r, older: true);
    expect(r.error, Failure.server);
    expect(r.messages.length, 20);
    await m.load(r, older: true);
    expect(urls.last.queryParameters, {
      'reverse': 'true',
      'limit': '20',
      'lastKnownId': '10',
    });
    expect(r.messages.length, 20);
    expect(r.unread, 0);
  });
  test('Batched alerts exclude first load, own, muted and already received after restart', () async {
    await m.toggleAlerts();
    m.select(null);
    final b = m.room('b');
    await m.load(b);
    expect(inbox.events, isEmpty);
    handler = (req) async => page([13, 12, 11, 10]);
    await m.load(b);
    expect(b.unread, 2);
    expect(inbox.events.single, endsWith('· 2'));
    m.mute(b);
    await idle();
    m = ChatState(api, vault, db, alerts: inbox);
    await m.restore();
    await idle();
    final next = m.rooms['b']!;
    await m.load(next);
    expect(next.unread, 2);
    expect(next.muted, isTrue);
    handler = (req) async => page([14, 13, 12, 11, 10]);
    await m.load(next);
    expect(next.unread, 3);
    expect(inbox.events.length, 1);
    m.select('b');
    await idle();
    expect(next.unread, 0);
  });
  test(
    'Scrolling up holds the visible tail, read only on reaching bottom',
    () async {
      await m.toggleAlerts();
      r.offset = 140;
      handler = (req) async => page([12, 11, 10]);
      await m.load(r);
      expect(r.anchor, 10);
      expect(r.unread, 2);
      expect(inbox.events, isEmpty);
      r.offset = 0;
      m.markRead(r);
      expect(r.anchor, isNull);
      expect(r.unread, 0);
    },
  );
  test(
    'Denied permission still counts, logout clears cache and notifications',
    () async {
      inbox.granted = false;
      await m.toggleAlerts();
      m.select(null);
      handler = (req) async => page([11]);
      await m.load(r);
      expect(r.unread, 1);
      expect(inbox.events, isEmpty);
      expect(m.denied, isTrue);
      await m.logout();
      expect(db.records, isEmpty);
      expect(vault.value, isNull);
    },
  );
  test('401 retains work privately, resumes only after matching login and alert tap', () async {
    handler = (req) async => Response('', 401);
    m.edit(r, 'private');
    await m.send(r);
    expect(m.authorized, isFalse);
    expect(m.rooms, isEmpty);
    m.openFromAlert('test:A', 'a');
    handler = (req) async =>
        req.method == 'POST' ? Response('42', 200) : page([10]);
    await m.login('B', 'test');
    await idle();
    expect(m.current, isNull);
    expect(posts, 1);
    await m.logout();
    await m.login('A', 'test');
    await idle();
    expect(m.current!.name, 'a');
    expect(posts, 2);
    expect(m.current!.messages[42]!.text, 'private');
    m.openFromAlert('test:A', 'b');
    expect(m.current!.name, 'b');
  });
  test('Parallel load deduplication and late result after logout', () async {
    final result = Completer<Response>();
    int calls = 0;
    handler = (req) {
      calls++;
      return result.future;
    };
    final future = m.load(r);
    await m.load(r);
    await m.logout();
    result.complete(page([12]));
    await future;
    expect(calls, 1);
    expect(m.rooms, isEmpty);
    expect(db.records, isEmpty);
  });
  test('Latest 200 IDs survive eviction', () {
    for (int i = 1; i <= 240; i++) {
      r.messages[i] = Message(i, 'B', 'test');
    }
    final restored = Room.restore('a', r.snapshot());
    expect(restored.messages.length, 200);
    expect(restored.before, 41);
    expect(restored.more, isTrue);
  });
}
