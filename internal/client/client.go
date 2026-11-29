package client

import (
	"context"
	"encoding/json"
	"log"
	"strconv"
	"sync"
	"time"

	"chatbridge/internal/proto"

	"github.com/coder/websocket"
)

type Config struct {
	Relay    string
	Room     string
	Name     string
	Password string
	Source   string
}

type Client struct {
	cfg Config

	mu        sync.Mutex
	conn      *websocket.Conn
	cid       int64
	ready     chan struct{}
	readyOnce sync.Once

	OnChat     func(proto.Chat)
	OnPresence func(proto.Msg)
	OnWelcome  func(proto.Msg)
	OnError    func(string)
	OnStatus   func(string)
}

func New(cfg Config) *Client {
	return &Client{cfg: cfg, ready: make(chan struct{})}
}

func (c *Client) Ready() <-chan struct{} { return c.ready }

func (c *Client) nextCID() string {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.cid++
	return c.cfg.Name + "-" + time.Now().Format("150405.000000000") + "-" + strconv.FormatInt(c.cid, 10)
}

func (c *Client) Send(text string) error {
	c.mu.Lock()
	conn := c.conn
	c.mu.Unlock()
	if conn == nil {
		return context.Canceled
	}
	frame, _ := json.Marshal(proto.Msg{Cmd: "say", CID: c.nextCID(), Text: text})
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	return conn.Write(ctx, websocket.MessageText, frame)
}

func (c *Client) Run(ctx context.Context) {
	for {
		if ctx.Err() != nil {
			return
		}
		err := c.runOnce(ctx)
		log.Printf("relay: disconnected (%v), reconnecting in 3s", err)
		select {
		case <-ctx.Done():
			return
		case <-time.After(3 * time.Second):
		}
	}
}

func (c *Client) runOnce(ctx context.Context) error {
	dctx, cancel := context.WithTimeout(ctx, 15*time.Second)
	defer cancel()
	conn, _, err := websocket.Dial(dctx, c.cfg.Relay, nil)
	if err != nil {
		return err
	}
	conn.SetReadLimit(1 << 20)
	c.mu.Lock()
	c.conn = conn
	c.mu.Unlock()
	defer func() {
		c.mu.Lock()
		c.conn = nil
		c.mu.Unlock()
		_ = conn.Close(websocket.StatusNormalClosure, "bye")
	}()

	hello, _ := json.Marshal(proto.Msg{Cmd: "hello", Room: c.cfg.Room, Name: c.cfg.Name, Password: c.cfg.Password, Source: c.cfg.Source})
	wctx, wcancel := context.WithTimeout(ctx, 5*time.Second)
	err = conn.Write(wctx, websocket.MessageText, hello)
	wcancel()
	if err != nil {
		return err
	}
	if c.OnStatus != nil {
		c.OnStatus("connected to " + c.cfg.Relay + " room=" + c.cfg.Room)
	}

	ping := time.NewTicker(20 * time.Second)
	defer ping.Stop()
	done := make(chan struct{})
	go func() {
		for {
			select {
			case <-done:
				return
			case <-ping.C:
				pctx, pcancel := context.WithTimeout(context.Background(), 5*time.Second)
				_ = conn.Write(pctx, websocket.MessageText, []byte(`{"cmd":"ping"}`))
				pcancel()
			}
		}
	}()
	defer close(done)

	for {
		rctx, rcancel := context.WithTimeout(ctx, 120*time.Second)
		_, data, err := conn.Read(rctx)
		rcancel()
		if err != nil {
			return err
		}
		var m proto.Msg
		if err := json.Unmarshal(data, &m); err != nil {
			continue
		}
		switch m.Cmd {
		case "welcome":
			c.readyOnce.Do(func() { close(c.ready) })
			if c.OnWelcome != nil {
				c.OnWelcome(m)
			}
		case "chat":
			if c.OnChat != nil {
				c.OnChat(proto.Chat{ID: m.ID, TS: m.TS, From: m.From, Source: m.Source, Text: m.Text})
			}
		case "presence":
			if c.OnPresence != nil {
				c.OnPresence(m)
			}
		case "error":
			if c.OnError != nil {
				c.OnError(m.Message)
			}
		}
	}
}
