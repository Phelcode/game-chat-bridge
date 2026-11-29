import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class OverlayConfig {
  String relay;
  String room;
  String password;
  String name;
  String source;
  String hotkey;
  double x;
  double y;
  double w;
  double h;
  double opacity;
  int maxLines;
  bool locked;

  OverlayConfig({
    this.relay = 'ws://127.0.0.1:8080/ws',
    this.room = 'lobby',
    this.password = '',
    this.name = 'player',
    this.source = 'overlay',
    this.hotkey = 'ctrl+alt+c',
    this.x = 40,
    this.y = 40,
    this.w = 460,
    this.h = 280,
    this.opacity = 0.85,
    this.maxLines = 50,
    this.locked = true,
  });

  factory OverlayConfig.fromJson(Map<String, dynamic> j) => OverlayConfig(
        relay: j['relay'] as String? ?? 'ws://127.0.0.1:8080/ws',
        room: j['room'] as String? ?? 'lobby',
        password: j['password'] as String? ?? '',
        name: j['name'] as String? ?? 'player',
        source: j['source'] as String? ?? 'overlay',
        hotkey: j['hotkey'] as String? ?? 'ctrl+alt+c',
        x: (j['x'] as num?)?.toDouble() ?? 40,
        y: (j['y'] as num?)?.toDouble() ?? 40,
        w: (j['w'] as num?)?.toDouble() ?? 460,
        h: (j['h'] as num?)?.toDouble() ?? 280,
        opacity: (j['opacity'] as num?)?.toDouble() ?? 0.85,
        maxLines: j['maxLines'] as int? ?? 50,
        locked: j['locked'] as bool? ?? true,
      );

  Map<String, dynamic> toJson() => {
        'relay': relay,
        'room': room,
        'password': password,
        'name': name,
        'source': source,
        'hotkey': hotkey,
        'x': x,
        'y': y,
        'w': w,
        'h': h,
        'opacity': opacity,
        'maxLines': maxLines,
        'locked': locked,
      };

  static Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/chatbridge_overlay.json');
  }

  static Future<OverlayConfig> load() async {
    try {
      final f = await _file();
      if (await f.exists()) {
        return OverlayConfig.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>);
      }
    } catch (_) {}
    return OverlayConfig();
  }

  Future<void> save() async {
    final f = await _file();
    await f.writeAsString(jsonEncode(toJson()));
  }
}
