part of 'state.dart';

extension Outbox on ChatState {
  void edit(Room r, String text) {
    if (rooms[r.name] != r) return;
    r.draft = text;
    unawaited(_persist(r));
    _changed();
  }

  Future<void> send(Room r) async {
    if (!authorized || rooms[r.name] != r || r.draft.trim().isEmpty) return;
    r.queue.add(Outgoing(r.draft));
    r.draft = '';
    _changed();
    if (await _persist(r)) await _drain(r);
  }

  void change(Room r, Outgoing item, String text) {
    if (item.status != Delivery.queued ||
        !r.queue.contains(item) ||
        text.trim().isEmpty) {
      return;
    }
    item.text = text;
    unawaited(_persist(r));
    _changed();
  }

  void remove(Room r, Outgoing item, {bool recover = false}) {
    if (item.status == Delivery.sending || !r.queue.remove(item)) return;
    if (recover) {
      r.draft = r.draft.isEmpty ? item.text : '${item.text}\n${r.draft}';
    }
    r.sendError = null;
    _changed();
    unawaited(_persist(r));
    unawaited(_drain(r));
  }

  Future<void> retry(Room r, Outgoing item) async {
    if (r.queue.firstOrNull != item || item.status != Delivery.unknown) return;
    item.status = Delivery.queued;
    _changed();
    if (await _persist(r)) await _drain(r);
  }

  Future<void> _drain(Room r, {bool verified = false}) async {
    if (!authorized ||
        !active ||
        r.draining ||
        rooms[r.name] != r ||
        r.queue.firstOrNull?.status != Delivery.queued) {
      return;
    }
    final epoch = _epoch, token = _token!;
    r.draining = true;
    try {
      // A failed read is safe to retry. Once POST starts its outcome may be unknown.
      if (!verified) await api.channels(token);
      while (epoch == _epoch &&
          active &&
          r.queue.firstOrNull?.status == Delivery.queued) {
        final item = r.queue.first;
        item.status = Delivery.sending;
        r.sendError = null;
        _changed();
        if (!await _persist(r)) {
          item.status = Delivery.queued;
          return;
        }
        if (epoch != _epoch) return;
        try {
          final id = await api.send(token, user, r.name, item.text);
          if (epoch != _epoch) return;
          r.messages[id] = Message(id, user, item.text);
          r.queue.removeAt(0);
          _changed();
          if (!await _persist(r)) return;
        } on Failure catch (e) {
          if (epoch != _epoch) return;
          item.status = e == Failure.expired
              ? Delivery.queued
              : Delivery.unknown;
          r.sendError = e;
          final write = _persist(r);
          if (e == Failure.expired) await logout(expired: true);
          await write;
          return;
        }
      }
    } on Failure catch (e) {
      if (epoch != _epoch) return;
      if (e == Failure.expired) {
        await logout(expired: true);
        return;
      }
      r.sendError = e;
    } finally {
      r.draining = false;
      if (epoch == _epoch) _changed();
    }
  }
}
