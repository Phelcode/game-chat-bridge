package main

import (
	"bufio"
	"context"
	"flag"
	"fmt"
	"os"
	"time"

	"chatbridge/internal/client"
	"chatbridge/internal/proto"
)

func main() {
	relayURL := flag.String("relay", "ws://127.0.0.1:8080/ws", "relay websocket URL")
	room := flag.String("room", "lobby", "room name")
	name := flag.String("name", "", "display name (default: hostname)")
	password := flag.String("password", os.Getenv("CHATBRIDGE_PASSWORD"), "room password")
	source := flag.String("source", "cli", "source tag")
	flag.Parse()

	if *name == "" {
		h, err := os.Hostname()
		if err != nil || h == "" {
			h = "player"
		}
		*name = h
	}

	c := client.New(client.Config{Relay: *relayURL, Room: *room, Name: *name, Password: *password, Source: *source})
	c.OnWelcome = func(m proto.Msg) {
		fmt.Printf("joined room as %s, clients: %v\n", m.You, m.Clients)
		for _, h := range m.History {
			printChat(h)
		}
	}
	c.OnChat = printChat
	c.OnPresence = func(m proto.Msg) { fmt.Printf("-- %s %s\n", m.From, m.Type) }
	c.OnError = func(s string) { fmt.Printf("!! %s\n", s) }

	go c.Run(context.Background())
	<-c.Ready()

	sc := bufio.NewScanner(os.Stdin)
	for sc.Scan() {
		text := sc.Text()
		if text == "" {
			continue
		}
		if err := c.Send(text); err != nil {
			fmt.Printf("!! send: %v\n", err)
		}
	}
}

func printChat(ch proto.Chat) {
	t := time.Unix(ch.TS, 0).Format("15:04")
	fmt.Printf("[%s] [%s] %s: %s\n", t, ch.Source, ch.From, ch.Text)
}
