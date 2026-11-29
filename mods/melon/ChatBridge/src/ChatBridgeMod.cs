using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Net.WebSockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using HarmonyLib;
using MelonLoader;
using UnityEngine;

[assembly: MelonInfo(typeof(ChatBridge.ChatBridgeMod), "ChatBridge", "1.0.0", "Phelcode")]
[assembly: MelonGame(null, null)]

namespace ChatBridge
{
    [Serializable]
    public class ChatMsg
    {
        public long id;
        public long ts;
        public string from = "";
        public string source = "";
        public string text = "";
    }

    [Serializable]
    public class RelayMsg
    {
        public string cmd = "";
        public string room = "";
        public string name = "";
        public string password = "";
        public string source = "";
        public string cid = "";
        public string text = "";
        public string message = "";
        public string you = "";
        public string type = "";
        public string from = "";
        public long id;
        public long ts;
        public ChatMsg[] history = new ChatMsg[0];
        public string[] clients = new string[0];
    }

    public class RelayClient
    {
        private ClientWebSocket? ws;
        private CancellationTokenSource? cts;
        private readonly ConcurrentQueue<ChatMsg> incoming = new();
        private readonly SemaphoreSlim sendLock = new(1, 1);
        private int cidCounter;
        private string name = "player";

        public bool Connected => ws != null && ws.State == WebSocketState.Open;

        public async Task ConnectAsync(string url, string room, string name, string password, string source)
        {
            await DisconnectAsync();
            this.name = name;
            cts = new CancellationTokenSource();
            ws = new ClientWebSocket();
            await ws.ConnectAsync(new Uri(url), cts.Token);
            await SendRawAsync(JsonUtility.ToJson(new RelayMsg { cmd = "hello", room = room, name = name, password = password, source = source }));
            _ = Task.Run(() => ReceiveLoop(ws, cts.Token));
        }

        public async Task DisconnectAsync()
        {
            try { cts?.Cancel(); } catch { }
            if (ws != null)
            {
                try { if (ws.State == WebSocketState.Open) await ws.CloseAsync(WebSocketCloseStatus.NormalClosure, "bye", CancellationToken.None); } catch { }
                ws.Dispose();
                ws = null;
            }
        }

        public async Task SendSayAsync(string text)
        {
            var msg = new RelayMsg { cmd = "say", cid = name + "-" + DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() + "-" + Interlocked.Increment(ref cidCounter), text = text };
            await SendRawAsync(JsonUtility.ToJson(msg));
        }

        private async Task SendRawAsync(string json)
        {
            var w = ws;
            if (w == null || w.State != WebSocketState.Open) return;
            var bytes = Encoding.UTF8.GetBytes(json);
            await sendLock.WaitAsync();
            try { await w.SendAsync(new ArraySegment<byte>(bytes), WebSocketMessageType.Text, true, CancellationToken.None); }
            catch { }
            finally { sendLock.Release(); }
        }

        private async Task ReceiveLoop(ClientWebSocket w, CancellationToken ct)
        {
            var buffer = new byte[64 * 1024];
            var sb = new StringBuilder();
            try
            {
                while (w.State == WebSocketState.Open && !ct.IsCancellationRequested)
                {
                    sb.Clear();
                    WebSocketReceiveResult result;
                    do
                    {
                        result = await w.ReceiveAsync(new ArraySegment<byte>(buffer), ct);
                        if (result.MessageType == WebSocketMessageType.Close) return;
                        sb.Append(Encoding.UTF8.GetString(buffer, 0, result.Count));
                    } while (!result.EndOfMessage);
                    Handle(JsonUtility.FromJson<RelayMsg>(sb.ToString()));
                }
            }
            catch { }
        }

        private void Handle(RelayMsg? m)
        {
            if (m == null) return;
            switch (m.cmd)
            {
                case "welcome":
                    ChatBridgeMod.Log($"relay: welcome as {m.you}, clients: {string.Join(", ", m.clients)}");
                    foreach (var h in m.history) incoming.Enqueue(h);
                    break;
                case "chat":
                    incoming.Enqueue(new ChatMsg { id = m.id, ts = m.ts, from = m.from, source = m.source, text = m.text });
                    break;
                case "presence":
                    ChatBridgeMod.Log($"relay: {m.from} {m.type}");
                    break;
                case "error":
                    ChatBridgeMod.Log($"relay error: {m.message}");
                    break;
            }
        }

        public bool TryDequeue(out ChatMsg msg) => incoming.TryDequeue(out msg!);
    }

    public class ChatBridgeMod : MelonMod
    {
        private static MelonPreferences_Category? cat;
        private static MelonPreferences_Entry<string>? relayUrl, room, password, name;
        private static MelonPreferences_Entry<KeyCode>? toggleKey, settingsKey;
        private static MelonPreferences_Entry<float>? winX, winY, winW, winH, opacity;
        private static MelonPreferences_Entry<int>? maxLines;
        private static MelonPreferences_Entry<bool>? blockInput;

        private static RelayClient relay = new();
        private static readonly List<ChatMsg> messages = new();
        private static bool visible;
        private static bool settingsOpen;
        private static string inputText = "";
        private static Vector2 scroll;
        private static Rect chatRect, settingsRect, lastChatRect;
        private static float reconnectAt;

        public static void Log(string s) => MelonLogger.Msg($"[ChatBridge] {s}");

        public override void OnInitializeMelon()
        {
            cat = MelonPreferences.CreateCategory("ChatBridge");
            relayUrl = cat.CreateEntry("RelayUrl", "ws://127.0.0.1:8080/ws", "Relay websocket URL");
            room = cat.CreateEntry("Room", "lobby", "Room");
            password = cat.CreateEntry("Password", "", "Room password");
            name = cat.CreateEntry("Name", Environment.MachineName, "Display name");
            toggleKey = cat.CreateEntry("ToggleKey", KeyCode.F8, "Key to toggle chat");
            settingsKey = cat.CreateEntry("SettingsKey", KeyCode.F9, "Key to toggle settings");
            winX = cat.CreateEntry("WindowX", 40f, "Window X");
            winY = cat.CreateEntry("WindowY", 40f, "Window Y");
            winW = cat.CreateEntry("WindowW", 460f, "Window width");
            winH = cat.CreateEntry("WindowH", 260f, "Window height");
            opacity = cat.CreateEntry("Opacity", 0.85f, "Panel opacity");
            maxLines = cat.CreateEntry("MaxLines", 50, "Max chat lines");
            blockInput = cat.CreateEntry("BlockGameInput", true, "Block game input while chat is open");

            chatRect = new Rect(winX.Value, winY.Value, winW.Value, winH.Value);
            lastChatRect = chatRect;
            settingsRect = new Rect(chatRect.x + 20, chatRect.y + 20, 380, 320);

            HarmonyInstance.PatchAll();
            Connect();
        }

        private static void Connect()
        {
            reconnectAt = Time.realtimeSinceStartup + 3f;
            _ = Task.Run(async () =>
            {
                try { await relay.ConnectAsync(relayUrl!.Value, room!.Value, name!.Value, password!.Value, "unity"); }
                catch (Exception e) { Log($"relay connect failed: {e.Message}"); }
            });
        }

        public static bool ChatVisible => visible && blockInput!.Value;

        public static bool ShouldBlockKeyPublic(KeyCode key) =>
            visible && blockInput!.Value && key != toggleKey!.Value && key != settingsKey!.Value;

        public override void OnUpdate()
        {
            if (Time.realtimeSinceStartup >= reconnectAt && !relay.Connected)
            {
                Connect();
            }
            if (Input.GetKeyDown(toggleKey!.Value))
            {
                visible = !visible;
                if (!visible) inputText = "";
            }
            if (Input.GetKeyDown(settingsKey!.Value))
            {
                settingsOpen = !settingsOpen;
            }
            while (relay.TryDequeue(out var m))
            {
                messages.Add(m);
                while (messages.Count > maxLines!.Value) messages.RemoveAt(0);
            }
        }

        public override void OnGUI()
        {
            var oldBg = GUI.backgroundColor;
            GUI.backgroundColor = new Color(0f, 0f, 0f, opacity!.Value);
            if (settingsOpen)
            {
                settingsRect = GUI.Window(9002, settingsRect, DrawSettingsWindow, "ChatBridge Settings");
            }
            if (visible)
            {
                chatRect = GUI.Window(9001, chatRect, DrawChatWindow, "ChatBridge");
                if (Event.current.type == EventType.MouseUp && chatRect != lastChatRect)
                {
                    lastChatRect = chatRect;
                    winX!.Value = chatRect.x; winY!.Value = chatRect.y;
                    winW!.Value = chatRect.width; winH!.Value = chatRect.height;
                    MelonPreferences.Save();
                }
            }
            GUI.backgroundColor = oldBg;
        }

        private void DrawChatWindow(int id)
        {
            var labelStyle = new GUIStyle(GUI.skin.label) { wordWrap = true, fontSize = 12, richText = false };
            scroll = GUILayout.BeginScrollView(scroll);
            foreach (var m in messages)
            {
                var ts = DateTimeOffset.FromUnixTimeSeconds(m.ts).LocalDateTime.ToString("HH:mm");
                GUILayout.Label($"[{ts}] [{m.source}] {m.from}: {m.text}", labelStyle);
            }
            GUILayout.EndScrollView();
            GUILayout.BeginHorizontal();
            GUI.SetNextControlName("cb_input");
            inputText = GUILayout.TextField(inputText);
            if (GUILayout.Button("Send", GUILayout.Width(50))) SendInput();
            GUILayout.EndHorizontal();
            var ev = Event.current;
            if (ev.type == EventType.KeyDown && (ev.keyCode == KeyCode.Return || ev.keyCode == KeyCode.KeypadEnter)
                && GUI.GetNameOfFocusedControl() == "cb_input")
            {
                SendInput();
                ev.Use();
            }
            GUI.DragWindow(new Rect(0, 0, 10000, 20));
        }

        private void SendInput()
        {
            var t = inputText.Trim();
            if (t.Length > 0) _ = relay.SendSayAsync(t);
            inputText = "";
        }

        private string keyText = "";
        private void DrawSettingsWindow(int id)
        {
            GUILayout.BeginVertical();
            GUILayout.Label("Relay URL"); relayUrl!.Value = GUILayout.TextField(relayUrl.Value);
            GUILayout.Label("Room"); room!.Value = GUILayout.TextField(room.Value);
            GUILayout.Label("Password"); password!.Value = GUILayout.TextField(password.Value);
            GUILayout.Label("Name"); name!.Value = GUILayout.TextField(name.Value);
            GUILayout.Label("Toggle key (e.g. F8)");
            var tk = GUILayout.TextField(toggleKey!.Value.ToString());
            if (Enum.TryParse<KeyCode>(tk, true, out var k1)) toggleKey.Value = k1;
            GUILayout.Label("Settings key (e.g. F9)");
            var sk = GUILayout.TextField(settingsKey!.Value.ToString());
            if (Enum.TryParse<KeyCode>(sk, true, out var k2)) settingsKey.Value = k2;
            GUILayout.Label($"Opacity {opacity!.Value:0.00}");
            opacity.Value = GUILayout.HorizontalSlider(opacity.Value, 0.2f, 1f);
            GUILayout.Label($"Max lines {maxLines!.Value}");
            maxLines.Value = (int)GUILayout.HorizontalSlider(maxLines.Value, 10, 200);
            blockInput!.Value = GUILayout.Toggle(blockInput.Value, "Block game input while chat open");
            if (GUILayout.Button("Save & Reconnect"))
            {
                MelonPreferences.Save();
                Connect();
            }
            GUILayout.EndVertical();
            GUI.DragWindow(new Rect(0, 0, 10000, 20));
        }
    }

    [HarmonyPatch(typeof(Input), nameof(Input.GetKey))]
    static class Patch_GetKey
    {
        static bool Prefix(KeyCode key, ref bool __result)
        {
            if (ChatBridgeMod.ShouldBlockKeyPublic(key)) { __result = false; return false; }
            return true;
        }
    }

    [HarmonyPatch(typeof(Input), nameof(Input.GetKeyDown))]
    static class Patch_GetKeyDown
    {
        static bool Prefix(KeyCode key, ref bool __result)
        {
            if (ChatBridgeMod.ShouldBlockKeyPublic(key)) { __result = false; return false; }
            return true;
        }
    }

    [HarmonyPatch(typeof(Input), nameof(Input.GetKeyUp))]
    static class Patch_GetKeyUp
    {
        static bool Prefix(KeyCode key, ref bool __result)
        {
            if (ChatBridgeMod.ShouldBlockKeyPublic(key)) { __result = false; return false; }
            return true;
        }
    }

    [HarmonyPatch(typeof(Input), nameof(Input.GetButton))]
    static class Patch_GetButton
    {
        static bool Prefix(ref bool __result)
        {
            if (ChatBridgeMod.ChatVisible) { __result = false; return false; }
            return true;
        }
    }

    [HarmonyPatch(typeof(Input), nameof(Input.GetButtonDown))]
    static class Patch_GetButtonDown
    {
        static bool Prefix(ref bool __result)
        {
            if (ChatBridgeMod.ChatVisible) { __result = false; return false; }
            return true;
        }
    }

    [HarmonyPatch(typeof(Input), nameof(Input.GetButtonUp))]
    static class Patch_GetButtonUp
    {
        static bool Prefix(ref bool __result)
        {
            if (ChatBridgeMod.ChatVisible) { __result = false; return false; }
            return true;
        }
    }

    [HarmonyPatch(typeof(Input), nameof(Input.GetMouseButton))]
    static class Patch_GetMouseButton
    {
        static bool Prefix(ref bool __result)
        {
            if (ChatBridgeMod.ChatVisible) { __result = false; return false; }
            return true;
        }
    }

    [HarmonyPatch(typeof(Input), nameof(Input.GetMouseButtonDown))]
    static class Patch_GetMouseButtonDown
    {
        static bool Prefix(ref bool __result)
        {
            if (ChatBridgeMod.ChatVisible) { __result = false; return false; }
            return true;
        }
    }

    [HarmonyPatch(typeof(Input), nameof(Input.GetMouseButtonUp))]
    static class Patch_GetMouseButtonUp
    {
        static bool Prefix(ref bool __result)
        {
            if (ChatBridgeMod.ChatVisible) { __result = false; return false; }
            return true;
        }
    }

    [HarmonyPatch(typeof(Input), nameof(Input.GetAxis))]
    static class Patch_GetAxis
    {
        static bool Prefix(ref float __result)
        {
            if (ChatBridgeMod.ChatVisible) { __result = 0f; return false; }
            return true;
        }
    }

    [HarmonyPatch(typeof(Input), nameof(Input.GetAxisRaw))]
    static class Patch_GetAxisRaw
    {
        static bool Prefix(ref float __result)
        {
            if (ChatBridgeMod.ChatVisible) { __result = 0f; return false; }
            return true;
        }
    }

    [HarmonyPatch(typeof(Input), nameof(Input.mouseScrollDelta), MethodType.Getter)]
    static class Patch_MouseScrollDelta
    {
        static bool Prefix(ref Vector2 __result)
        {
            if (ChatBridgeMod.ChatVisible) { __result = Vector2.zero; return false; }
            return true;
        }
    }
}
