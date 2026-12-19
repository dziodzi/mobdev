import 'api.dart';
import 'cache.dart';

enum Delivery { queued, sending, unknown }

class Outgoing {
  String text;
  Delivery status;
  Outgoing(this.text, [this.status = Delivery.queued]);
  Json toJson() => {'text': text, 'status': status.name};
  // A crash cannot tell us whether the POST reached the server.
  factory Outgoing.restore(Json data) => Outgoing(
    data['text'],
    data['status'] == 'queued' ? Delivery.queued : Delivery.unknown,
  );
}

class Room {
  static const limit = 200;
  final String name;
  Room(this.name);
  String draft = '';
  bool loading = false,
      more = true,
      initialized = false,
      olderFailed = false,
      muted = false,
      draining = false;
  Failure? error, sendError;
  final messages = <int, Message>{};
  final queue = <Outgoing>[];
  int? latest;
  int unread = 0;
  double offset = 0;
  // Freeze the visible tail while the reader is looking at earlier messages.
  int? anchor;
  List<Message> get history =>
      messages.values.toList()..sort((a, b) => b.id.compareTo(a.id));
  int get before => history.lastOrNull?.id ?? 2147483647;
  Json snapshot() => {
    'draft': draft,
    'more': more || messages.length > limit,
    'initialized': initialized,
    'latest': latest,
    'unread': unread,
    'muted': muted,
    'queue': [for (final item in queue) item.toJson()],
    'messages': [
      for (final m in history.take(limit)) [m.id, m.author, m.text, m.link],
    ],
  };
  Room.restore(this.name, Json data) {
    draft = data['draft'];
    more = data['more'];
    initialized = data['initialized'];
    latest = data['latest'];
    unread = data['unread'];
    muted = data['muted'];
    for (final entry in data['queue']) {
      queue.add(Outgoing.restore(entry));
    }
    for (final item in data['messages']) {
      messages[item[0]] = Message(item[0], item[1], item[2], item[3]);
    }
  }
}
