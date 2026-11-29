import { randomUUID } from "crypto";
import * as fs from "fs";
import * as path from "path";
import { Client, Events, GatewayIntentBits, Message } from "discord.js";
import WebSocket from "ws";

interface BotConfig {
  discordToken: string;
  channelId?: string;
  relay: string;
  room: string;
  password?: string;
  name: string;
  source: string;
}

interface RelayMsg {
  cmd: string;
  text?: string;
  from?: string;
  source?: string;
  type?: string;
  message?: string;
  you?: string;
  clients?: string[];
  history?: Array<{ id: number; ts: number; from: string; source: string; text: string }>;
}

function loadConfig(): BotConfig {
  const filePath = path.join(__dirname, "..", "config.json");
  const fileCfg: Partial<BotConfig> = fs.existsSync(filePath)
    ? JSON.parse(fs.readFileSync(filePath, "utf8"))
    : {};
  const e = process.env;
  const cfg: BotConfig = {
    discordToken: e.DISCORD_TOKEN ?? fileCfg.discordToken ?? "",
    channelId: e.CHANNEL_ID ?? fileCfg.channelId,
    relay: e.RELAY_URL ?? fileCfg.relay ?? "ws://127.0.0.1:8080/ws",
    room: e.ROOM ?? fileCfg.room ?? "lobby",
    password: e.PASSWORD ?? fileCfg.password,
    name: e.NAME ?? fileCfg.name ?? "discord",
    source: fileCfg.source ?? "discord",
  };
  if (!cfg.discordToken) {
    console.error("error: set DISCORD_TOKEN env var or discordToken in config.json");
    process.exit(1);
  }
  return cfg;
}

const cfg = loadConfig();

function sanitize(text: string): string {
  return text.replace(/@everyone|@here/g, (m) => "@​" + m.slice(1));
}

class Relay {
  private ws: WebSocket | null = null;

  connect() {
    const ws = new WebSocket(cfg.relay);
    this.ws = ws;
    ws.on("open", () => {
      console.log(`relay: connected to ${cfg.relay}`);
      this.send({ cmd: "hello", room: cfg.room, name: cfg.name, password: cfg.password, source: cfg.source });
    });
    ws.on("message", (data) => {
      let m: RelayMsg;
      try {
        m = JSON.parse(data.toString());
      } catch {
        return;
      }
      if (m.cmd === "welcome") {
        console.log(`relay: welcome as ${m.you}, clients: ${(m.clients ?? []).join(", ")}`);
        for (const h of m.history ?? []) this.postToDiscord(h.from ?? "?", h.source ?? "?", h.text ?? "");
      } else if (m.cmd === "chat") {
        if ((m.source ?? "") === cfg.source) return;
        this.postToDiscord(m.from ?? "?", m.source ?? "?", m.text ?? "");
      } else if (m.cmd === "presence") {
        console.log(`relay: ${m.from} ${m.type}`);
      } else if (m.cmd === "error") {
        console.error(`relay: error: ${m.message}`);
      }
    });
    ws.on("close", () => {
      console.log("relay: disconnected, reconnecting in 3s");
      this.ws = null;
      setTimeout(() => this.connect(), 3000);
    });
    ws.on("error", (err) => console.error(`relay: ${err.message}`));
  }

  private send(obj: object) {
    if (this.ws && this.ws.readyState === WebSocket.OPEN) {
      this.ws.send(JSON.stringify(obj));
    }
  }

  say(text: string) {
    this.send({ cmd: "say", cid: randomUUID(), text });
  }

  private async postToDiscord(from: string, source: string, text: string) {
    if (!cfg.channelId || !client) return;
    try {
      const channel = await client.channels.fetch(cfg.channelId);
      if (!channel || !channel.isTextBased() || channel.isDMBased()) return;
      const body = `**${sanitize(from)}** \`[${sanitize(source)}]\` ${sanitize(text)}`;
      await channel.send(body.slice(0, 1900));
    } catch (err) {
      console.error(`discord: send failed: ${err}`);
    }
  }
}

const relay = new Relay();
const client = new Client({
  intents: [GatewayIntentBits.Guilds, GatewayIntentBits.GuildMessages, GatewayIntentBits.MessageContent],
});

client.once(Events.ClientReady, () => {
  console.log(`discord: logged in as ${client.user?.tag}`);
  relay.connect();
});

client.on(Events.MessageCreate, (msg: Message) => {
  if (msg.author.bot) return;
  if (cfg.channelId && msg.channelId !== cfg.channelId) return;
  const text = msg.content.trim();
  if (!text) return;
  relay.say(text);
});

client.login(cfg.discordToken);
