package main

import (
	"bufio"
	"context"
	"flag"
	"fmt"
	"log"
	"os"
	"path/filepath"
	"strings"
	"time"

	"chatbridge/internal/client"
	"chatbridge/internal/proto"
)

func escape(s string) string {
	r := strings.NewReplacer(`\`, `\\`, "\n", `\n`, "\t", `\t`)
	return r.Replace(s)
}

func unescape(s string) string {
	var b strings.Builder
	for i := 0; i < len(s); i++ {
		if s[i] == '\\' && i+1 < len(s) {
			switch s[i+1] {
			case 'n':
				b.WriteByte('\n')
			case 't':
				b.WriteByte('\t')
			case '\\':
				b.WriteByte('\\')
			default:
				b.WriteByte('\\')
				b.WriteByte(s[i+1])
			}
			i++
		} else {
			b.WriteByte(s[i])
		}
	}
	return b.String()
}

func main() {
	relayURL := flag.String("relay", "ws://127.0.0.1:8080/ws", "relay websocket URL")
	room := flag.String("room", "lobby", "room name")
	name := flag.String("name", "", "display name (default: hostname)")
	password := flag.String("password", os.Getenv("CHATBRIDGE_PASSWORD"), "room password")
	source := flag.String("source", "game", "source tag")
	data := flag.String("data", "chatbridge-data", "directory for inbox.txt / outbox.txt")
	flag.Parse()

	if *name == "" {
		h, err := os.Hostname()
		if err != nil || h == "" {
			h = "player"
		}
		*name = h
	}
	if err := os.MkdirAll(*data, 0o755); err != nil {
		log.Fatal(err)
	}
	inbox := filepath.Join(*data, "inbox.txt")
	outbox := filepath.Join(*data, "outbox.txt")
	posFile := filepath.Join(*data, "outbox.pos")

	c := client.New(client.Config{Relay: *relayURL, Room: *room, Name: *name, Password: *password, Source: *source})
	c.OnStatus = func(s string) { log.Printf("agent: %s", s) }
	c.OnWelcome = func(m proto.Msg) { log.Printf("agent: welcome as %s, %d history, clients: %v", m.You, len(m.History), m.Clients) }
	c.OnError = func(s string) { log.Printf("agent: relay error: %s", s) }
	c.OnPresence = func(m proto.Msg) { log.Printf("agent: %s %s", m.From, m.Type) }
	c.OnChat = func(ch proto.Chat) {
		line := fmt.Sprintf("%d\t%d\t%s\t%s\t%s\n", ch.ID, ch.TS, escape(ch.From), escape(ch.Source), escape(ch.Text))
		f, err := os.OpenFile(inbox, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644)
		if err != nil {
			log.Printf("agent: inbox write: %v", err)
			return
		}
		_, _ = f.WriteString(line)
		_ = f.Close()
	}

	go watchOutbox(c, outbox, posFile)
	c.Run(context.Background())
}

func watchOutbox(c *client.Client, outbox, posFile string) {
	var offset int64
	for {
		time.Sleep(200 * time.Millisecond)
		st, err := os.Stat(outbox)
		if err != nil {
			offset = 0
			continue
		}
		if st.Size() < offset {
			offset = 0
		}
		if st.Size() == offset {
			continue
		}
		f, err := os.Open(outbox)
		if err != nil {
			continue
		}
		if _, err := f.Seek(offset, 0); err != nil {
			_ = f.Close()
			continue
		}
		r := bufio.NewReaderSize(f, 64*1024)
		var lines []string
		consumed := offset
		for {
			chunk, err := r.ReadBytes('\n')
			if len(chunk) > 0 && chunk[len(chunk)-1] == '\n' {
				lines = append(lines, string(chunk[:len(chunk)-1]))
				consumed += int64(len(chunk))
			}
			if err != nil {
				break
			}
		}
		_ = f.Close()
		if len(lines) == 0 {
			continue
		}
		_ = os.WriteFile(posFile, []byte(fmt.Sprintf("%d", consumed)), 0o644)
		offset = consumed
		for _, ln := range lines {
			text := unescape(ln)
			if strings.TrimSpace(text) == "" {
				continue
			}
			if err := c.Send(text); err != nil {
				log.Printf("agent: send failed: %v", err)
			}
		}
	}
}
