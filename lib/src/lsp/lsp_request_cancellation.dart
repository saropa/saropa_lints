/// `$/cancelRequest` support for the language server's long requests.
///
/// The server handles one message at a time, so a cancel sent while a
/// request runs waits in the queue behind it and was only logged after the
/// request had finished. A long request (the whole-workspace Fix All
/// summary re-analyzing every file changed since its last analysis) could
/// therefore not be stopped. The request now asks [isCanceled] between
/// steps, which looks at cancels already handled AND at cancels still
/// waiting in the queue.
library;

/// LSP error code for a request the client canceled (the spec's
/// "request canceled" code).
const int lspRequestCanceledCode = -32800;

/// Cancel bookkeeping keyed by JSON-RPC request id.
class LspRequestCancellation {
  /// Watches [queue], the server's pending-message list (read, never
  /// modified: the cancel message is still handled in order).
  LspRequestCancellation(this._queue);

  final List<Map<String, dynamic>> _queue;

  /// Ids canceled by a `$/cancelRequest` already handled. Bounded: an id is
  /// added for every cancel, including cancels of requests that already
  /// finished, and nothing else would ever remove those.
  final _canceled = <Object>{};

  /// Oldest entries are dropped past this many remembered ids.
  static const int _maxRemembered = 256;

  /// Records a handled `$/cancelRequest` for [id] (null is ignored).
  void noteCanceled(Object? id) {
    if (id == null) return;
    _canceled.add(id);
    if (_canceled.length > _maxRemembered) _canceled.remove(_canceled.first);
  }

  /// True when request [id] was canceled, by a handled cancel or one still
  /// queued. The queue is scanned because the running request is what holds
  /// the queue up; waiting for the cancel to be handled defeats it.
  bool isCanceled(Object? id) {
    if (id == null) return false;
    if (_canceled.contains(id)) return true;
    for (final message in _queue) {
      if (message['method'] != r'$/cancelRequest') continue;
      final params = message['params'];
      if (params is Map && params['id'] == id) return true;
    }
    return false;
  }

  /// Forgets [id] once its response is sent: ids may be reused by a client.
  void finish(Object? id) => _canceled.remove(id);
}
