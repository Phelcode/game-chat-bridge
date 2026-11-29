package main

import (
	"flag"
	"log"
	"net/http"
	"os"

	"chatbridge/internal/relay"
)

func main() {
	addr := flag.String("addr", ":8080", "listen address")
	path := flag.String("path", "/ws", "websocket path")
	history := flag.Int("history", 100, "chat history per room sent on join")
	password := flag.String("password", os.Getenv("CHATBRIDGE_PASSWORD"), "shared room password (empty = open)")
	tlsCert := flag.String("tls-cert", "", "TLS cert file (enables wss)")
	tlsKey := flag.String("tls-key", "", "TLS key file")
	flag.Parse()

	hub := relay.NewHub(*password, *history)
	srv := &http.Server{Addr: *addr, Handler: hub.Handler(*path)}

	log.Printf("chatbridge relay listening on %s%s (password %s)", *addr, *path, map[bool]string{true: "set", false: "unset"}[*password != ""])
	var err error
	if *tlsCert != "" && *tlsKey != "" {
		err = srv.ListenAndServeTLS(*tlsCert, *tlsKey)
	} else {
		err = srv.ListenAndServe()
	}
	log.Fatal(err)
}
