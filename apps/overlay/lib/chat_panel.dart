import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import 'config.dart';
import 'relay.dart';

class ChatPanel extends StatefulWidget {
  final OverlayConfig cfg;
  final RelayClient relay;
  final List<ChatMsg> messages;
  final bool interactive;
  final VoidCallback onToggleLock;
  final VoidCallback onOpenSettings;
  final VoidCallback onMovedOrResized;
  final TextEditingController input;
  final FocusNode inputFocus;

  const ChatPanel({
    super.key,
    required this.cfg,
    required this.relay,
    required this.messages,
    required this.interactive,
    required this.onToggleLock,
    required this.onOpenSettings,
    required this.onMovedOrResized,
    required this.input,
    required this.inputFocus,
  });

  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> {
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(covariant ChatPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.messages.length > oldWidget.messages.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    }
  }

  Future<void> _drag(DragUpdateDetails d) async {
    final window = WindowManager.instance.getCurrent();
    if (window == null) return;
    window.position = (window.position.toOffset() + d.delta).toNative();
    widget.onMovedOrResized();
  }

  Future<void> _resize(DragUpdateDetails d) async {
    final window = WindowManager.instance.getCurrent();
    if (window == null) return;
    final size = window.size.toSize();
    window.setSize(Size(size.width + d.delta.dx, size.height + d.delta.dy).toNative(), false);
    widget.onMovedOrResized();
  }

  @override
  Widget build(BuildContext context) {
    final cfg = widget.cfg;
    return Container(
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(cfg.opacity),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white24),
      ),
      child: Stack(
        children: [
          Column(
            children: [
              GestureDetector(
                onPanUpdate: widget.interactive ? _drag : null,
                child: Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.chat_bubble_outline, size: 14, color: Colors.white70),
                      const SizedBox(width: 6),
                      const Text('ChatBridge', style: TextStyle(color: Colors.white70, fontSize: 12)),
                      const Spacer(),
                      if (widget.interactive)
                        IconButton(
                          iconSize: 14,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          icon: const Icon(Icons.settings, color: Colors.white70),
                          onPressed: widget.onOpenSettings,
                        ),
                      IconButton(
                        iconSize: 14,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        icon: Icon(widget.interactive ? Icons.lock_open : Icons.lock, color: Colors.white70),
                        onPressed: widget.onToggleLock,
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  controller: _scroll,
                  itemCount: widget.messages.length,
                  itemBuilder: (context, i) {
                    final m = widget.messages[i];
                    final ts = DateTime.fromMillisecondsSinceEpoch(m.ts * 1000, isUtc: true).toLocal();
                    final stamp = '${ts.hour.toString().padLeft(2, '0')}:${ts.minute.toString().padLeft(2, '0')}';
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                      child: Text(
                        '[$stamp] [${m.source}] ${m.from}: ${m.text}',
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                        softWrap: true,
                      ),
                    );
                  },
                ),
              ),
              if (widget.interactive)
                Padding(
                  padding: const EdgeInsets.all(6),
                  child: TextField(
                    controller: widget.input,
                    focusNode: widget.inputFocus,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: 'message...',
                      hintStyle: TextStyle(color: Colors.white38),
                      filled: true,
                      fillColor: Color(0xFF2A2A2E),
                      border: OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.all(Radius.circular(4))),
                      contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    ),
                    onSubmitted: (v) {
                      widget.relay.say(v);
                      widget.input.clear();
                    },
                  ),
                ),
            ],
          ),
          if (widget.interactive)
            Positioned(
              right: 0,
              bottom: 0,
              width: 16,
              height: 16,
              child: GestureDetector(
                onPanUpdate: _resize,
                child: const Icon(Icons.open_in_full, size: 12, color: Colors.white38),
              ),
            ),
        ],
      ),
    );
  }
}

class SettingsDialog extends StatefulWidget {
  final OverlayConfig cfg;
  final VoidCallback onSaved;
  const SettingsDialog({super.key, required this.cfg, required this.onSaved});

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  late final TextEditingController relay;
  late final TextEditingController room;
  late final TextEditingController password;
  late final TextEditingController name;
  late final TextEditingController hotkey;
  late double opacity;
  late int maxLines;

  @override
  void initState() {
    super.initState();
    relay = TextEditingController(text: widget.cfg.relay);
    room = TextEditingController(text: widget.cfg.room);
    password = TextEditingController(text: widget.cfg.password);
    name = TextEditingController(text: widget.cfg.name);
    hotkey = TextEditingController(text: widget.cfg.hotkey);
    opacity = widget.cfg.opacity;
    maxLines = widget.cfg.maxLines;
  }

  @override
  Widget build(BuildContext context) {
    final field = InputDecoration(
      isDense: true,
      filled: true,
      fillColor: const Color(0xFF2A2A2E),
      border: OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.circular(4)),
    );
    return AlertDialog(
      backgroundColor: const Color(0xFF1E1E22),
      title: const Text('ChatBridge settings', style: TextStyle(fontSize: 16)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: relay, decoration: field.copyWith(labelText: 'Relay URL'), style: const TextStyle(fontSize: 12)),
            TextField(controller: room, decoration: field.copyWith(labelText: 'Room'), style: const TextStyle(fontSize: 12)),
            TextField(controller: password, decoration: field.copyWith(labelText: 'Password'), obscureText: true, style: const TextStyle(fontSize: 12)),
            TextField(controller: name, decoration: field.copyWith(labelText: 'Name'), style: const TextStyle(fontSize: 12)),
            TextField(controller: hotkey, decoration: field.copyWith(labelText: 'Global hotkey (e.g. ctrl+alt+c)'), style: const TextStyle(fontSize: 12)),
            Row(children: [
              const Text('Opacity', style: TextStyle(fontSize: 12)),
              Expanded(child: Slider(value: opacity, min: 0.2, max: 1.0, onChanged: (v) => setState(() => opacity = v))),
            ]),
            Row(children: [
              const Text('Max lines', style: TextStyle(fontSize: 12)),
              Expanded(child: Slider(value: maxLines.toDouble(), min: 10, max: 200, divisions: 19, onChanged: (v) => setState(() => maxLines = v.toInt()))),
            ]),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: () async {
            widget.cfg.relay = relay.text.trim();
            widget.cfg.room = room.text.trim();
            widget.cfg.password = password.text;
            widget.cfg.name = name.text.trim().isEmpty ? 'player' : name.text.trim();
            widget.cfg.hotkey = hotkey.text.trim();
            widget.cfg.opacity = opacity;
            widget.cfg.maxLines = maxLines;
            await widget.cfg.save();
            widget.onSaved();
            if (context.mounted) Navigator.of(context).pop();
          },
          child: const Text('Save & reconnect'),
        ),
      ],
    );
  }
}
