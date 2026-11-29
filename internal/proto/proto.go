package proto

import (
	"regexp"
	"strings"
	"unicode/utf8"
)

const (
	MaxTextLen   = 512
	MaxNameLen   = 24
	MaxRoomLen   = 32
	MaxSourceLen = 16
)

var (
	nameRe   = regexp.MustCompile(`^[A-Za-z0-9_\-]{1,24}$`)
	roomRe   = regexp.MustCompile(`^[a-z0-9][a-z0-9\-]{0,31}$`)
	sourceRe = regexp.MustCompile(`^[a-z0-9\-]{1,16}$`)
)

type Chat struct {
	ID     int64  `json:"id"`
	TS     int64  `json:"ts"`
	From   string `json:"from"`
	Source string `json:"source"`
	Text   string `json:"text"`
}

type Msg struct {
	Cmd      string   `json:"cmd"`
	Room     string   `json:"room,omitempty"`
	Name     string   `json:"name,omitempty"`
	Password string   `json:"password,omitempty"`
	Source   string   `json:"source,omitempty"`
	CID      string   `json:"cid,omitempty"`
	Text     string   `json:"text,omitempty"`
	Message  string   `json:"message,omitempty"`
	You      string   `json:"you,omitempty"`
	Type     string   `json:"type,omitempty"`
	From     string   `json:"from,omitempty"`
	ID       int64    `json:"id,omitempty"`
	TS       int64    `json:"ts,omitempty"`
	History  []Chat   `json:"history,omitempty"`
	Clients  []string `json:"clients,omitempty"`
}

func ValidName(s string) bool   { return nameRe.MatchString(s) }
func ValidRoom(s string) bool   { return roomRe.MatchString(s) }
func ValidSource(s string) bool { return sourceRe.MatchString(s) }

func ValidText(s string) bool {
	return utf8.ValidString(s) && len(s) <= MaxTextLen && strings.TrimSpace(s) != ""
}

func CleanSource(s string) string {
	if !ValidSource(s) {
		return "other"
	}
	return s
}
