package main

import (
	"bufio"
	"context"
	"net/http"
	"strings"
	"time"
)

// Target is one framework's agent. Ask opens a new conversation (not timed in TTFT), sends
// the question as its first message and reads the streamed answer to the end.
type Target interface {
	Name() string
	Ask(ctx context.Context, question string) Answer
}

// Answer is one timed request. TTFT and Total count from the moment the message is sent;
// Setup is the conversation's creation before it.
type Answer struct {
	Setup time.Duration
	TTFT  time.Duration
	Total time.Duration
	Reply string
	Err   error
}

// clock times one answer from the moment the message is sent.
type clock struct {
	sent  time.Time
	first time.Duration
	reply strings.Builder
}

func (c *clock) start() { c.sent = time.Now() }

// text records a piece of streamed answer; the first non-empty one is the first token.
func (c *clock) text(delta string) {
	if delta == "" {
		return
	}
	if c.first == 0 {
		c.first = time.Since(c.sent)
	}
	c.reply.WriteString(delta)
}

func (c *clock) answer(setup time.Duration, err error) Answer {
	return Answer{Setup: setup, TTFT: c.first, Total: time.Since(c.sent), Reply: c.reply.String(), Err: err}
}

// lines reads a streamed body line by line, for SSE and NDJSON alike.
func lines(response *http.Response, each func(line string) (done bool, err error)) error {
	scanner := bufio.NewScanner(response.Body)
	scanner.Buffer(make([]byte, 0, 64*1024), 8*1024*1024)
	for scanner.Scan() {
		done, err := each(scanner.Text())
		if err != nil || done {
			return err
		}
	}
	return scanner.Err()
}

// httpClient drops an idle connection after 4 s, before uvicorn's 5 s keep-alive closes it on
// the LangGraph side: a request written into a connection the server is closing fails with EOF.
var httpClient = &http.Client{Transport: &http.Transport{MaxIdleConnsPerHost: 16, IdleConnTimeout: 4 * time.Second}}
