# chatbridge Discord bot

Bridges one Discord channel to a chatbridge room, both directions. Messages appear in Discord as `**name** `[source]` text`; messages from the room appear in the channel unless their source is `discord` (loop prevention).

## Setup

1. Create a bot at <https://discord.com/developers/applications>, enable the **Message Content Intent**, invite it to your server, copy the token and the channel ID to bridge.
2. Copy `config.example.json` to `config.json` and fill it in, or use env vars:

   | env var | config key | meaning |
   | --- | --- | --- |
   | `DISCORD_TOKEN` | `discordToken` | bot token (required) |
   | `CHANNEL_ID` | `channelId` | channel to bridge |
   | `RELAY_URL` | `relay` | e.g. `wss://relay.example.com/ws` |
   | `ROOM` | `room` | room name |
   | `PASSWORD` | `password` | room password |
   | `NAME` | `name` | display name (default `discord`) |

3. Run: `./run.sh` (or `run.bat` on Windows). Requires Node.js 22+.

From the nightly release zip: `npm ci && npm run build && node dist/bot.js`.
