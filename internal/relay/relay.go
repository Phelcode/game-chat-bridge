package relay

import (
	"context"
	"crypto/subtle"
	"encoding/json"
	"log"
	"net/http"
	"sync"
	"time"

	"chatbridge/internal/proto"

	"github.com/coder/websocket"
)

const (
	readLimit    = 16 << 10
	readTimeout  = 120 * time.Second
	writeTimeout = 10 * time.Second
	pingPeriod   = 30 * time.Second
	rateWindow   = time.Second
	rateBurst    = 10
	dedupeCap    = 256
)

type Hub struct {
	password string
	history  int

	mu    sync.Mutex
	rooms map[string]*room
}

func NewHub(password string, history int) *Hub {
	if history <= 0 {
		history = 100
	}
	return &Hub{password: password, history: history, rooms: make(map[string]*room)}
}

type room struct {
	mu      sync.Mutex
	clients map[*client]struct{}
	hist    []proto.Chat
	nextID  int64
}

type client struct {
	hub    *Hub
	conn   *websocket.Conn
	send   chan []byte
	done   chan struct{}
	r      *room
	name   string
	source string

	mu     sync.Mutex
	seen   map[string]struct{}
	rate   []time.Time
	closed bool
	once   sync.Once
}

func (h *Hub) Handler(path string) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc(path, h.serveWS)
	mux.HandleFunc("/healthz", func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte("ok"))
	})
	return mux
}

func (h *Hub) serveWS(w http.ResponseWriter, r *http.Request) {
	conn, err := websocket.Accept(w, r, &websocket.AcceptOptions{CompressionMode: websocket.CompressionDisabled})
	if err != nil {
		log.Printf("ws accept: %v", err)
		return
	}
	conn.SetReadLimit(readLimit)
	c := &client{hub: h, conn: conn, send: make(chan []byte, 64), done: make(chan struct{}), seen: make(map[string]struct{})}
	go c.writePump()
	c.readLoop()
}

func (c *client) readLoop() {
	defer c.close()
	helloed := false
	for {
		ctx, cancel := context.WithTimeout(context.Background(), readTimeout)
		_, data, err := c.conn.Read(ctx)
		cancel()
		if err != nil {
			return
		}
		var m proto.Msg
		if err := json.Unmarshal(data, &m); err != nil {
			c.sendMsg(proto.Msg{Cmd: "error", Message: "invalid json"})
			continue
		}
		if !helloed {
			if m.Cmd != "hello" {
				c.sendMsg(proto.Msg{Cmd: "error", Message: "first message must be hello"})
				return
			}
			if !c.join(m) {
				return
			}
			helloed = true
			continue
		}
		switch m.Cmd {
		case "say":
			c.handleSay(m)
		case "ping":
			c.sendMsg(proto.Msg{Cmd: "pong"})
		default:
			c.sendMsg(proto.Msg{Cmd: "error", Message: "unknown cmd: " + m.Cmd})
		}
	}
}

func (c *client) join(m proto.Msg) bool {
	if !proto.ValidRoom(m.Room) {
		c.sendMsg(proto.Msg{Cmd: "error", Message: "invalid room"})
		return false
	}
	if !proto.ValidName(m.Name) {
		c.sendMsg(proto.Msg{Cmd: "error", Message: "invalid name"})
		return false
	}
	if c.hub.password != "" && subtle.ConstantTimeCompare([]byte(m.Password), []byte(c.hub.password)) != 1 {
		c.sendMsg(proto.Msg{Cmd: "error", Message: "bad password"})
		return false
	}
	h := c.hub
	h.mu.Lock()
	r := h.rooms[m.Room]
	if r == nil {
		r = &room{clients: make(map[*client]struct{}), nextID: 1}
		h.rooms[m.Room] = r
	}
	h.mu.Unlock()

	c.r = r
	c.name = m.Name
	c.source = proto.CleanSource(m.Source)

	r.mu.Lock()
	r.clients[c] = struct{}{}
	hist := make([]proto.Chat, len(r.hist))
	copy(hist, r.hist)
	names := make([]string, 0, len(r.clients))
	for cl := range r.clients {
		names = append(names, cl.name)
	}
	r.mu.Unlock()

	c.sendMsg(proto.Msg{Cmd: "welcome", You: c.name, History: hist, Clients: names})
	c.broadcastExcept(proto.Msg{Cmd: "presence", Type: "join", From: c.name, Source: c.source}, c)
	log.Printf("join room=%s name=%s source=%s", m.Room, c.name, c.source)
	return true
}

func (c *client) handleSay(m proto.Msg) {
	if c.r == nil {
		return
	}
	if !proto.ValidText(m.Text) {
		c.sendMsg(proto.Msg{Cmd: "error", Message: "invalid text"})
		return
	}
	if !c.allow() {
		c.sendMsg(proto.Msg{Cmd: "error", Message: "rate limited"})
		return
	}
	if m.CID != "" {
		c.mu.Lock()
		if _, dup := c.seen[m.CID]; dup {
			c.mu.Unlock()
			return
		}
		c.seen[m.CID] = struct{}{}
		if len(c.seen) > dedupeCap {
			c.seen = make(map[string]struct{})
			c.seen[m.CID] = struct{}{}
		}
		c.mu.Unlock()
	}

	r := c.r
	r.mu.Lock()
	chat := proto.Chat{ID: r.nextID, TS: time.Now().Unix(), From: c.name, Source: c.source, Text: m.Text}
	r.nextID++
	r.hist = append(r.hist, chat)
	if len(r.hist) > c.hub.history {
		r.hist = r.hist[len(r.hist)-c.hub.history:]
	}
	clients := make([]*client, 0, len(r.clients))
	for cl := range r.clients {
		clients = append(clients, cl)
	}
	r.mu.Unlock()

	frame, _ := json.Marshal(proto.Msg{Cmd: "chat", ID: chat.ID, TS: chat.TS, From: chat.From, Source: chat.Source, Text: chat.Text})
	for _, cl := range clients {
		cl.enqueue(frame)
	}
}

func (c *client) allow() bool {
	c.mu.Lock()
	defer c.mu.Unlock()
	now := time.Now()
	cut := now.Add(-rateWindow)
	i := 0
	for i < len(c.rate) && c.rate[i].Before(cut) {
		i++
	}
	c.rate = append(c.rate[i:], now)
	return len(c.rate) <= rateBurst
}

func (c *client) broadcastExcept(m proto.Msg, except *client) {
	if c.r == nil {
		return
	}
	frame, _ := json.Marshal(m)
	c.r.mu.Lock()
	clients := make([]*client, 0, len(c.r.clients))
	for cl := range c.r.clients {
		clients = append(clients, cl)
	}
	c.r.mu.Unlock()
	for _, cl := range clients {
		if cl != except {
			cl.enqueue(frame)
		}
	}
}

func (c *client) sendMsg(m proto.Msg) {
	frame, _ := json.Marshal(m)
	c.enqueue(frame)
}

func (c *client) enqueue(frame []byte) {
	c.mu.Lock()
	closed := c.closed
	c.mu.Unlock()
	if closed {
		return
	}
	select {
	case c.send <- frame:
	default:
		c.close()
	}
}

func (c *client) writePump() {
	t := time.NewTicker(pingPeriod)
	defer t.Stop()
	write := func(b []byte) bool {
		ctx, cancel := context.WithTimeout(context.Background(), writeTimeout)
		defer cancel()
		return c.conn.Write(ctx, websocket.MessageText, b) == nil
	}
	for {
		select {
		case b := <-c.send:
			if !write(b) {
				c.close()
				return
			}
		case <-t.C:
			ctx, cancel := context.WithTimeout(context.Background(), writeTimeout)
			err := c.conn.Ping(ctx)
			cancel()
			if err != nil {
				c.close()
				return
			}
		case <-c.done:
			deadline := time.Now().Add(time.Second)
			for time.Now().Before(deadline) {
				select {
				case b := <-c.send:
					if !write(b) {
						break
					}
				default:
					_ = c.conn.Close(websocket.StatusNormalClosure, "bye")
					return
				}
			}
			_ = c.conn.Close(websocket.StatusNormalClosure, "bye")
			return
		}
	}
}

func (c *client) close() {
	c.once.Do(func() {
		c.mu.Lock()
		c.closed = true
		c.mu.Unlock()
		close(c.done)
		if c.r != nil {
			c.r.mu.Lock()
			delete(c.r.clients, c)
			empty := len(c.r.clients) == 0
			r := c.r
			c.r.mu.Unlock()
			if empty {
				c.hub.mu.Lock()
				for name, rr := range c.hub.rooms {
					if rr == r {
						delete(c.hub.rooms, name)
					}
				}
				c.hub.mu.Unlock()
			}
			c.broadcastExcept(proto.Msg{Cmd: "presence", Type: "leave", From: c.name, Source: c.source}, c)
			log.Printf("leave name=%s", c.name)
		}
	})
}
