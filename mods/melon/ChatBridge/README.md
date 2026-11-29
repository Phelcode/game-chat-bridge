# ChatBridge — generic Unity IL2CPP chat panel (MelonLoader mod)

An in-game chat overlay for any IL2CPP Unity game on MelonLoader (e.g. Schedule I). Drawn with IMGUI (`OnGUI`), so it needs no TMP/UGUI assets from the game. Connects to the relay directly over WebSocket.

## Build

```
bash scripts/fetch-melonloader.sh          # downloads MelonLoader v0.7.3 managed libs into libs/
dotnet build mods/melon/ChatBridge/ChatBridge.csproj -c Release
```

Output: `mods/melon/ChatBridge/bin/Release/ChatBridge.dll`.

## Install

1. Install MelonLoader (x64, IL2CPP) into the game.
2. Copy `ChatBridge.dll` into the game's `Mods/` folder.
3. Run the game once; edit `MelonLoader/UserData/ChatBridge.cfg` (relay URL, room, password, name) or press the settings key in-game.

## Use

- `F8` (configurable, `ToggleKey`) toggles the chat window; `F9` opens settings (relay/room/password/name/keys/opacity/max lines). Drag the title bar to move, bottom-right corner to resize; geometry persists in the cfg.
- While the chat is open, legacy-`Input` calls (`GetKey*`, `GetButton*`, `GetMouseButton*`, `GetAxis*`, `mouseScrollDelta`) are neutralized via Harmony patches so keystrokes don't reach the game (`BlockGameInput` to disable; the toggle/settings keys are always exempt). Games on the new Input System may still see keys — those need a game-specific check.
- Messages are rendered `[HH:mm] [source] name: text`; Enter in the input box sends.

## Notes

- IL2CPP only (default Steam branch of games like Schedule I). For the Mono branch, build with Mono refs instead.
- Client-side only; see the root README for the anti-cheat note.
