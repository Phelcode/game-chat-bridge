import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'config.dart';

class ChatMsg {
  final int id;
  final int ts;
  final String from;
  final String source;
  final String text;
  ChatMsg(this.id, this.ts, this.from, this.source, this.text);
}

class RelayClient {
  final OverlayConfig cfg;
  final void Function(ChatMsg) onChat;
  final void Function(String) onStatus;

  WebSocketChannel? _ch;
  Timer? _reconnect;
  bool _disposed = false;
  int _cid = 0;

  RelayClient(this.cfg, {required this.onChat, required this.onStatus});

  bool get connected => _ch != null;

  void connect() {
    if (_disposed) return;
    try {
      _ch = WebSocketChannel.connect(Uri.parse(cfg.relay));
      _ch!.sink.add(jsonEncode({
        'cmd': 'hello',
        'room': cfg.room,
        'name': cfg.name,
        'password': cfg.password,
        'source': cfg.source,
      }));
      _ch!.stream.listen(_handle,
          onDone: _scheduleReconnect, onError: (_) => _scheduleReconnect());
      onStatus('connected to ${cfg.relay}');
    } catch (e) {
      onStatus('connect failed: $e');
      _scheduleReconnect();
    }
  }

  void _handle(dynamic data) {
    Map<String, dynamic> m;
    try {
      m = jsonDecode(data as String) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (m['cmd']) {
      case 'welcome':
        onStatus('welcome as ${m['you']}, clients: ${(m['clients'] as List?)?.join(', ')}');
        for (final h in (m['history'] as List?) ?? const []) {
          final hm = h as Map<String, dynamic>;
          onChat(ChatMsg(
            (hm['id'] as num?)?.toInt() ?? 0,
            (hm['ts'] as num?)?.toInt() ?? 0,
            hm['from'] as String? ?? '?',
            hm['source'] as String? ?? '?',
            hm['text'] as String? ?? '',
          ));
        }
        break;
      case 'chat':
        onChat(ChatMsg(
          (m['id'] as num?)?.toInt() ?? 0,
          (m['ts'] as num?)?.toInt() ?? 0,
          m['from'] as String? ?? '?',
          m['source'] as String? ?? '?',
          m['text'] as String? ?? '',
        ));
        break;
      case 'presence':
        onStatus('${m['from']} ${m['type']}');
        break;
      case 'error':
        onStatus('relay error: ${m['message']}');
        break;
    }
  }

  void say(String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    _cid++;
    _ch?.sink.add(jsonEncode({
      'cmd': 'say',
      'cid': '${cfg.name}-${DateTime.now().microsecondsSinceEpoch}-$_cid',
      'text': t,
    }));
  }

  void _scheduleReconnect() {
    if (_disposed) return;
    _reconnect?.cancel();
    onStatus('disconnected, reconnecting in 3s');
    _reconnect = Timer(const Duration(seconds: 3), connect);
  }

  void dispose() {
    _disposed = true;
    _reconnect?.cancel();
    _ch?.sink.close();
  }
}
