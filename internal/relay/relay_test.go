package relay

import (
	"context"
	"encoding/json"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"time"

	"chatbridge/internal/proto"

	"github.com/coder/websocket"
)

type testClient struct {
	t    *testing.T
	conn *websocket.Conn
}

func startHub(t *testing.T, password string) (string, *Hub) {
	t.Helper()
	hub := NewHub(password, 100)
	srv := httptest.NewServer(hub.Handler("/ws"))
	t.Cleanup(srv.Close)
	return "ws" + strings.TrimPrefix(srv.URL, "http") + "/ws", hub
}

func dial(t *testing.T, url string) *testClient {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	conn, _, err := websocket.Dial(ctx, url, nil)
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	t.Cleanup(func() { _ = conn.Close(websocket.StatusNormalClosure, "") })
	return &testClient{t: t, conn: conn}
}

func (c *testClient) send(m proto.Msg) {
	c.t.Helper()
	frame, _ := json.Marshal(m)
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	if err := c.conn.Write(ctx, websocket.MessageText, frame); err != nil {
		c.t.Fatalf("write: %v", err)
	}
}

func (c *testClient) read(t *testing.T) proto.Msg {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_, data, err := c.conn.Read(ctx)
	if err != nil {
		t.Fatalf("read: %v", err)
	}
	var m proto.Msg
	if err := json.Unmarshal(data, &m); err != nil {
		t.Fatalf("unmarshal: %v", err)
	}
	return m
}

func (c *testClient) hello(t *testing.T, room, name, password string) proto.Msg {
	c.send(proto.Msg{Cmd: "hello", Room: room, Name: name, Password: password, Source: "test"})
	return c.readUntil(t, "welcome")
}

func (c *testClient) readUntil(t *testing.T, cmd string) proto.Msg {
	t.Helper()
	for i := 0; i < 20; i++ {
		m := c.read(t)
		if m.Cmd == cmd {
			return m
		}
	}
	t.Fatalf("never got cmd %q", cmd)
	return proto.Msg{}
}

func TestBroadcastAndHistory(t *testing.T) {
	url, _ := startHub(t, "pw")

	a := dial(t, url)
	w := a.hello(t, "lobby", "alice", "pw")
	if w.Cmd != "welcome" || w.You != "alice" {
		t.Fatalf("welcome: %+v", w)
	}

	b := dial(t, url)
	b.hello(t, "lobby", "bob", "pw")

	a.send(proto.Msg{Cmd: "say", CID: "a1", Text: "hello world"})

	gotA := a.readUntil(t, "chat")
	gotB := b.readUntil(t, "chat")
	if gotA.Cmd != "chat" || gotA.Text != "hello world" || gotA.From != "alice" {
		t.Fatalf("a got %+v", gotA)
	}
	if gotB.Cmd != "chat" || gotB.ID != gotA.ID {
		t.Fatalf("b got %+v, ids differ from a: %d", gotB, gotA.ID)
	}

	c := dial(t, url)
	wc := c.hello(t, "lobby", "carol", "pw")
	if len(wc.History) != 1 || wc.History[0].Text != "hello world" {
		t.Fatalf("history: %+v", wc.History)
	}
	if len(wc.Clients) != 3 {
		t.Fatalf("clients: %v", wc.Clients)
	}
}

func TestBadPassword(t *testing.T) {
	url, _ := startHub(t, "pw")
	a := dial(t, url)
	a.send(proto.Msg{Cmd: "hello", Room: "lobby", Name: "alice", Password: "wrong"})
	m := a.read(t)
	if m.Cmd != "error" {
		t.Fatalf("expected error, got %+v", m)
	}
}

func TestHelloRequired(t *testing.T) {
	url, _ := startHub(t, "")
	a := dial(t, url)
	a.send(proto.Msg{Cmd: "say", Text: "hi"})
	m := a.read(t)
	if m.Cmd != "error" {
		t.Fatalf("expected error, got %+v", m)
	}
}

func TestRateLimit(t *testing.T) {
	url, _ := startHub(t, "")
	a := dial(t, url)
	a.hello(t, "lobby", "alice", "")
	b := dial(t, url)
	b.hello(t, "lobby", "bob", "")

	const n = 25
	for i := 0; i < n; i++ {
		a.send(proto.Msg{Cmd: "say", CID: "spam-" + strconv.Itoa(i), Text: "spam"})
	}
	received := 0
	ratelimited := 0
	deadline := time.After(3 * time.Second)
	for received+ratelimited < n {
		select {
		case <-deadline:
			t.Fatalf("only %d/%d frames processed", received+ratelimited, n)
		default:
		}
		ctx, cancel := context.WithTimeout(context.Background(), 500*time.Millisecond)
		_, data, err := a.conn.Read(ctx)
		cancel()
		if err != nil {
			continue
		}
		var m proto.Msg
		_ = json.Unmarshal(data, &m)
		if m.Cmd == "chat" {
			received++
		} else if m.Cmd == "error" && m.Message == "rate limited" {
			ratelimited++
		}
	}
	if received > rateBurst {
		t.Fatalf("rate limit not enforced: %d chats delivered", received)
	}
	if ratelimited == 0 {
		t.Fatalf("expected some rate-limit errors, got none")
	}
	_ = b
}

func TestDedupe(t *testing.T) {
	url, _ := startHub(t, "")
	a := dial(t, url)
	a.hello(t, "lobby", "alice", "")
	a.send(proto.Msg{Cmd: "say", CID: "dup", Text: "once"})
	a.send(proto.Msg{Cmd: "say", CID: "dup", Text: "once"})

	first := a.readUntil(t, "chat")
	if first.Text != "once" {
		t.Fatalf("first: %+v", first)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 500*time.Millisecond)
	_, _, err := a.conn.Read(ctx)
	cancel()
	if err == nil {
		t.Fatalf("duplicate message was broadcast")
	}
}

func TestInvalidInput(t *testing.T) {
	url, _ := startHub(t, "")
	a := dial(t, url)
	a.send(proto.Msg{Cmd: "hello", Room: "BAD ROOM", Name: "alice", Password: ""})
	m := a.read(t)
	if m.Cmd != "error" {
		t.Fatalf("expected error for bad room, got %+v", m)
	}
}
