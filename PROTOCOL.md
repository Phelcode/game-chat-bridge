# chatbridge wire protocol

One JSON object per WebSocket text frame. Server endpoint: `ws://host:port/ws` (or `wss://` when the relay runs with TLS).

## Client -> server

| cmd | fields | notes |
| --- | --- | --- |
| `hello` | `room`, `name`, `password`, `source` | must be the first frame. `room`: `^[a-z0-9][a-z0-9-]{0,31}$`, `name`: `^[A-Za-z0-9_-]{1,24}$`, `source`: `^[a-z0-9-]{1,16}$` (e.g. `overlay`, `game`, `unity`, `discord`, `cli`) |
| `say` | `cid`, `text` | `cid` = client-generated unique id, used to dedupe retries. `text` <= 512 bytes, non-empty |
| `ping` | | answered with `pong` |

## Server -> client

| cmd | fields | notes |
| --- | --- | --- |
| `welcome` | `you`, `history[]`, `clients[]` | sent after a successful `hello`; `history` is the room's recent chat |
| `chat` | `id`, `ts`, `from`, `source`, `text` | broadcast to everyone in the room, including the sender (echo = delivery confirmation) |
| `presence` | `type` (`join`/`leave`), `from`, `source` | broadcast to the other room members |
| `error` | `message` | e.g. `bad password`, `rate limited`, `invalid text` |
| `pong` | | answer to `ping` |

`history[]` entries have the same shape as `chat`.

## Limits

- 16 KiB max frame size.
- 10 messages per rolling 1s per connection (`say` beyond that gets `rate limited`).
- 120s read timeout; the server sends a protocol-level ping every 30s.
- Per-room history of the last 100 messages, sent on `welcome`.

## Agent file IPC (used by the UE4SS Lua mod)

The `agent` binary owns the websocket and exchanges plain-text lines with game mods that cannot open sockets:

- `<data>/inbox.txt`: agent appends one line per received chat message: `id \t ts \t from \t source \t text` (`\`, newline, tab are escaped as `\\`, `\n`, `\t`).
- `<data>/outbox.txt`: the mod appends one escaped line per message to send; the agent reads newline-terminated lines, sends them, and tracks its offset in `<data>/outbox.pos`.
