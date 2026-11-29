# game-chat-bridge

A cross-game text chat bridge, Archipelago-style: one shared room, many clients. A tiny WebSocket relay fans messages out to every connected client — in-game mods (Unreal via UE4SS, Unity IL2CPP via MelonLoader), a standalone desktop overlay for games you can't mod, a Discord bot, and a CLI.

```
                ┌────────────┐
   UE4SS mod ──►│ agent (Go) ├────┐
 (file IPC)    └────────────┘    │      ┌─────────┐     ┌──────────────┐
                                  ├─────►│ relay   ├────►│ overlay      │
   MelonLoader mod ───────────────┤      │ (Go)    │◄────┤ (Flutter,    │
                                  ├─────►│         │     │  win/lnx/mac)│
   Discord bot ───────────────────┤      │         │◄────┤              │
                                  │      └────┬────┘     └──────────────┘
   CLI (chatcli) ─────────────────┘           │
                                     wss://…  ▼
```

## Components

| path | what | language |
| --- | --- | --- |
| `cmd/relay` | the bouncer: rooms, auth, rate limit, history | Go |
| `cmd/agent` | local relay client that exposes file IPC for the UE mod | Go |
| `cmd/chatcli` | terminal client (also handy for testing) | Go |
| `clients/discord-bot` | bridges one Discord channel to a room | TypeScript (discord.js) |
| `mods/ue4ss/ChatBridge` | generic in-game chat panel for any UE4/UE5 game on UE4SS | Lua |
| `mods/melon/ChatBridge` | generic in-game chat panel for any IL2CPP Unity game on MelonLoader | C# |
| `apps/overlay` | standalone transparent always-on-top overlay for any game | Dart/Flutter |

Protocol: see [PROTOCOL.md](PROTOCOL.md).

## Quick start

1. Run the relay (set a password; use `wss://` behind a reverse proxy for anything beyond LAN):

   ```
   chatbridge-relay -addr :8080 -password hunter2
   # or: CHATBRIDGE_PASSWORD=hunter2 chatbridge-relay -addr :8080
   # TLS: chatbridge-relay -addr :443 -tls-cert cert.pem -tls-key key.pem
   ```

2. Connect any clients — all with the same room + password:

   - CLI: `chatbridge-chatcli -relay ws://127.0.0.1:8080/ws -room lobby -name alice -password hunter2`
   - Discord bot: see `clients/discord-bot/README.md`
   - Overlay: download from the nightly release, or build: `apps/overlay/README.md`
   - UE game: install UE4SS, drop `mods/ue4ss/ChatBridge` into `ue4ss/Mods/`, enable it in `mods.txt`, run `chatbridge-agent -data <dir>` pointing at the same `dataDir` as the mod's `config.lua`
   - Unity IL2CPP game: install MelonLoader, drop `ChatBridge.dll` into `Mods/`, configure in `UserData/ChatBridge.cfg` or in-game with the settings key

## Downloads

Every push to **any branch** rebuilds everything and commits the artifacts into [`bin/`](bin/) on that branch (executables, `ChatBridge.dll`, overlay zips). On `main` they are additionally published as a **nightly release** (tag `nightly`) with:

- `chatbridge-go-<os>-<arch>.zip` — relay + agent binaries (windows/linux/macos, amd64/arm64)
- `chatbridge-bot.zip` — Discord bot (needs Node.js 22+)
- `chatbridge-ue4ss-mod.zip` — UE4SS Lua mod
- `chatbridge-unity-mod.zip` — MelonLoader mod DLL
- `chatbridge-overlay-<os>.zip` — Flutter overlay (windows/linux/macos)

## Notes

- **Anti-cheat:** the overlay and the Discord bot/CLI never touch the game process, so they are invisible to anti-cheat. The in-game mods inject into the game (UE4SS/MelonLoader) and are fine for co-op/single-player games without AC; kernel-level AC (e.g. Vanguard) may flag even overlays — your own risk.
- **Security:** use `wss://` (TLS) and a password for anything exposed beyond a trusted LAN. The password is a single shared secret per relay; names/rooms are validated and messages are length-capped and rate-limited.
- Run games in **borderless windowed** for the overlay to show over them.
- The overlay does not read game memory or inject input — it only renders the bridge chat in its own window.
