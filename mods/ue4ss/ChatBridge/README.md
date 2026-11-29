# ChatBridge — generic UE4/UE5 chat panel (UE4SS Lua mod)

An in-game chat overlay for any UE4/UE5 game running UE4SS. It builds its own UMG panel from engine classes (no game assets), toggled with a keybind, and talks to the relay through the `chatbridge-agent` binary via files (UE4SS Lua has no socket client).

## Install

1. Install UE4SS into the game (e.g. the "UE4SS for <game>" package from Nexus/Thunderstore).
2. Copy this `ChatBridge` folder into `<game>/.../ue4ss/Mods/ChatBridge/` and add `ChatBridge : 1` to `ue4ss/Mods/mods.txt`.
3. Run the agent next to the game, pointing at a data dir:

   ```
   chatbridge-agent -relay wss://relay.example.com/ws -room lobby -name alice -password secret -source game -data "C:/full/path/to/ue4ss/ChatBridgeData"
   ```

4. Edit `ue4ss/Mods/ChatBridge/config.lua` so `dataDir` matches the agent's `-data` dir (absolute path recommended).

## Use

- Press the toggle key (default `F8`, set via `config.lua` `toggleKey`) to show/hide the panel. While open, the game input is switched to UI-only mode and the cursor is shown; closing restores game input and flushes pressed keys.
- Type in the bottom box, Enter to send (written to `outbox.txt`, picked up by the agent).
- Received messages land in `inbox.txt` and appear in the panel within ~250 ms.
- Panel position/size/opacity: `panel` table in `config.lua`; reload the mod (UE4SS console `Ctrl+R`) to apply.

## Notes

- The root canvas is `HitTestInvisible`, so the panel only intercepts clicks on its own widgets.
- Works on UE4 and UE5 games supported by UE4SS (Lua API, no compilation).
- Client-side only; games with anti-cheat that forbids DLL injection may ban — co-op/single-player games without AC are fine.
