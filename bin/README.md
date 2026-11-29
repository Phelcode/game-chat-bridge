# bin/ — prebuilt artifacts

Built automatically by CI (`.github/workflows/release.yml`) on every push to any branch and committed back here. Do not edit by hand.

- `relay-<os>-<arch>[.exe]`, `agent-...`, `chatcli-...` — Go binaries (windows/linux/macos, amd64/arm64)
- `ChatBridge.dll` — MelonLoader (Unity IL2CPP) mod; copy into the game's `Mods/` folder
- `chatbridge-overlay-<os>.zip` — Flutter overlay (windows/linux/macos)
- `chatbridge-bot.zip` — Discord bot (needs Node.js 22+; `run.sh`/`run.bat` inside)
- `chatbridge-ue4ss-mod.zip` — UE4SS Lua mod; unzip into `ue4ss/Mods/`

On `main`, the same artifacts are also attached to the `nightly` GitHub release.
