import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'clinicflow_api_client.dart';

enum QueueConnection { disconnected, connecting, connected, reconnecting }

class QueueUpdate {
  const QueueUpdate({
    required this.facilityId,
    required this.queueId,
    required this.audience,
    required this.payload,
  });
  final String facilityId;
  final String? queueId;
  final String audience;

  /// Staff payload may include patient names; display payload is
  /// privacy-safe (tokens only) — enforced by the backend.
  final Map<String, dynamic> payload;

  static QueueUpdate? tryParse(dynamic raw) {
    try {
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      if (map['type'] != 'queue.updated' && map['event'] != 'queue.updated') {
        // Tolerate bare payloads from older gateways.
        if (map['facilityId'] == null) return null;
      }
      final data = asMap(map['data'] ?? map['payload'] ?? map);
      return QueueUpdate(
        facilityId: '${data['facilityId'] ?? map['facilityId'] ?? ''}',
        queueId: (data['queueId'] ?? map['queueId'])?.toString(),
        audience: '${map['audience'] ?? data['audience'] ?? 'staff'}',
        payload: data,
      );
    } catch (_) {
      return null;
    }
  }
}

abstract interface class QueueSocketTransport {
  Stream<dynamic> get messages;
  void send(String message);
  Future<void> close();
}

class WebSocketQueueTransport implements QueueSocketTransport {
  WebSocketQueueTransport(Uri uri) : _channel = WebSocketChannel.connect(uri);
  final WebSocketChannel _channel;
  @override
  Stream<dynamic> get messages => _channel.stream;
  @override
  void send(String message) => _channel.sink.add(message);
  @override
  Future<void> close() => _channel.sink.close();
}

typedef QueueTransportFactory = QueueSocketTransport Function(Uri uri);

/// Live queue synchronisation with reconnect backoff. Abstracted
/// behind a transport factory so tests drive it with a fake socket.
class QueueSocketService {
  QueueSocketService({
    required this.config,
    required this.accessTokenProvider,
    QueueTransportFactory? transportFactory,
    Future<void> Function(Duration)? sleeper,
    this.maxBackoff = const Duration(seconds: 30),
  })  : _factory = transportFactory ?? WebSocketQueueTransport.new,
        _sleep = sleeper ?? ((d) => Future<void>.delayed(d));

  final ApiConfig config;
  final String? Function() accessTokenProvider;
  final QueueTransportFactory _factory;
  final Future<void> Function(Duration) _sleep;
  final Duration maxBackoff;

  final _updates = StreamController<QueueUpdate>.broadcast();
  final _status = StreamController<QueueConnection>.broadcast();
  Stream<QueueUpdate> get updates => _updates.stream;
  Stream<QueueConnection> get statusStream => _status.stream;
  QueueConnection status = QueueConnection.disconnected;

  QueueSocketTransport? _transport;
  StreamSubscription<dynamic>? _subscription;
  bool _closed = false;
  int _attempt = 0;
  String? _facilityId;
  String? _queueId;
  String _audience = 'staff';

  Duration backoffForAttempt(int attempt) {
    final seconds = 1 << attempt.clamp(0, 5);
    final delay = Duration(seconds: seconds);
    return delay > maxBackoff ? maxBackoff : delay;
  }

  void _setStatus(QueueConnection next) {
    status = next;
    if (!_status.isClosed) _status.add(next);
  }

  Future<void> connect({
    required String facilityId,
    String? queueId,
    String audience = 'staff',
  }) async {
    _facilityId = facilityId;
    _queueId = queueId;
    _audience = audience;
    _closed = false;
    await _open();
  }

  Future<void> _open() async {
    final token = accessTokenProvider();
    if (token == null || _facilityId == null) {
      _setStatus(QueueConnection.disconnected);
      return;
    }
    _setStatus(
      _attempt == 0 ? QueueConnection.connecting : QueueConnection.reconnecting,
    );
    try {
      _transport = _factory(config.queueStreamUri(token));
      _transport!.send(
        jsonEncode({
          'type': 'subscribe',
          'facilityId': _facilityId,
          if (_queueId != null) 'queueId': _queueId,
          'audience': _audience,
        }),
      );
      _attempt = 0;
      _setStatus(QueueConnection.connected);
      _subscription = _transport!.messages.listen(
        (raw) {
          final update = QueueUpdate.tryParse(raw);
          if (update != null && !_updates.isClosed) _updates.add(update);
        },
        onError: (_) => _scheduleReconnect(),
        onDone: _scheduleReconnect,
        cancelOnError: true,
      );
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_closed) return;
    _setStatus(QueueConnection.reconnecting);
    final delay = backoffForAttempt(_attempt);
    _attempt++;
    unawaited(
      _sleep(delay).then((_) {
        if (!_closed) return _open();
      }),
    );
  }

  Future<void> disconnect() async {
    _closed = true;
    await _subscription?.cancel();
    await _transport?.close();
    _transport = null;
    _setStatus(QueueConnection.disconnected);
  }
}
