import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'chat_panel.dart';
import 'config.dart';
import 'relay.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final cfg = await OverlayConfig.load();
  final window = WindowManager.instance.getCurrent();
  if (window != null) {
    window.titleBarStyle = TitleBarStyle.hidden;
    window.isAlwaysOnTop = true;
    window.backgroundColor = Colors.transparent.toNative();
    window.isVisibleInTaskbar = false;
    window.minimumSize = const Size(280, 160).toNative();
    window.setSize(Size(cfg.w, cfg.h).toNative(), false);
    window.position = Offset(cfg.x, cfg.y).toNative();
    window.setIgnoreMouseEvents(cfg.locked, true);
  }
  runApp(OverlayApp(cfg: cfg));
}

HotKey parseHotkey(String spec) {
  final parts = spec.toLowerCase().split('+').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  final mods = <HotKeyModifier>[];
  PhysicalKeyboardKey? key;
  for (final p in parts) {
    switch (p) {
      case 'ctrl':
      case 'control':
        mods.add(HotKeyModifier.control);
        break;
      case 'alt':
        mods.add(HotKeyModifier.alt);
        break;
      case 'shift':
        mods.add(HotKeyModifier.shift);
        break;
      case 'meta':
      case 'win':
      case 'super':
        mods.add(HotKeyModifier.meta);
        break;
      default:
        key = parseKey(p);
    }
  }
  return HotKey(
    key: key ?? PhysicalKeyboardKey.keyC,
    modifiers: mods,
    scope: HotKeyScope.system,
  );
}

PhysicalKeyboardKey parseKey(String p) {
  if (p.length == 1) {
    final c = p.codeUnitAt(0);
    if (c >= 0x61 && c <= 0x7A) return PhysicalKeyboardKey(0x04 + (c - 0x61));
    if (c >= 0x31 && c <= 0x39) return PhysicalKeyboardKey(0x1E + (c - 0x31));
    if (c == 0x30) return PhysicalKeyboardKey(0x27);
  }
  switch (p) {
    case 'f1': return PhysicalKeyboardKey.f1;
    case 'f2': return PhysicalKeyboardKey.f2;
    case 'f3': return PhysicalKeyboardKey.f3;
    case 'f4': return PhysicalKeyboardKey.f4;
    case 'f5': return PhysicalKeyboardKey.f5;
    case 'f6': return PhysicalKeyboardKey.f6;
    case 'f7': return PhysicalKeyboardKey.f7;
    case 'f8': return PhysicalKeyboardKey.f8;
    case 'f9': return PhysicalKeyboardKey.f9;
    case 'f10': return PhysicalKeyboardKey.f10;
    case 'f11': return PhysicalKeyboardKey.f11;
    case 'f12': return PhysicalKeyboardKey.f12;
  }
  return PhysicalKeyboardKey.keyC;
}

class OverlayApp extends StatefulWidget {
  final OverlayConfig cfg;
  const OverlayApp({super.key, required this.cfg});

  @override
  State<OverlayApp> createState() => _OverlayAppState();
}

class _OverlayAppState extends State<OverlayApp> {
  late RelayClient relay;
  final messages = <ChatMsg>[];
  final input = TextEditingController();
  final inputFocus = FocusNode();
  bool interactive = false;
  HotKey? hotkey;
  String status = 'connecting...';

  WindowManager get _wm => WindowManager.instance;

  Window? get _window => _wm.getCurrent();

  @override
  void initState() {
    super.initState();
    interactive = !widget.cfg.locked;
    relay = RelayClient(widget.cfg,
        onChat: (m) {
          setState(() {
            messages.add(m);
            if (messages.length > widget.cfg.maxLines) {
              messages.removeRange(0, messages.length - widget.cfg.maxLines);
            }
          });
        },
        onStatus: (s) => setState(() => status = s));
    relay.connect();
    _registerHotkey();
  }

  Future<void> _registerHotkey() async {
    await hotKeyManager.unregisterAll();
    hotkey = parseHotkey(widget.cfg.hotkey);
    try {
      await hotKeyManager.register(hotkey!, keyDownHandler: (_) => _toggleInteractive());
    } catch (e) {
      setState(() => status = 'hotkey registration failed: $e (using in-app keys)');
    }
  }

  void _toggleInteractive() {
    setState(() {
      interactive = !interactive;
      widget.cfg.locked = !interactive;
    });
    _window?.setIgnoreMouseEvents(!interactive, true);
    if (interactive) {
      _window?.focus();
      inputFocus.requestFocus();
    }
  }

  void _persistGeometry() {
    final w = _window;
    if (w == null) return;
    widget.cfg.x = w.position.toOffset().dx;
    widget.cfg.y = w.position.toOffset().dy;
    widget.cfg.w = w.size.toSize().width;
    widget.cfg.h = w.size.toSize().height;
    widget.cfg.save();
  }

  @override
  void dispose() {
    relay.dispose();
    input.dispose();
    inputFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: Colors.transparent,
        canvasColor: Colors.transparent,
        dialogBackgroundColor: const Color(0xFF1E1E22),
      ),
      home: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            ChatPanel(
              cfg: widget.cfg,
              relay: relay,
              messages: messages,
              interactive: interactive,
              input: input,
              inputFocus: inputFocus,
              onToggleLock: _toggleInteractive,
              onMovedOrResized: _persistGeometry,
              onOpenSettings: () {
                showDialog(
                  context: context,
                  builder: (ctx) => SettingsDialog(
                    cfg: widget.cfg,
                    onSaved: () {
                      relay.dispose();
                      relay = RelayClient(widget.cfg,
                          onChat: (m) => setState(() {
                            messages.add(m);
                            if (messages.length > widget.cfg.maxLines) {
                              messages.removeRange(0, messages.length - widget.cfg.maxLines);
                            }
                          }),
                          onStatus: (s) => setState(() => status = s));
                      relay.connect();
                      _registerHotkey();
                    },
                  ),
                );
              },
            ),
            Positioned(
              left: 4,
              bottom: 2,
              child: Text(
                status,
                style: const TextStyle(color: Colors.white38, fontSize: 9),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
