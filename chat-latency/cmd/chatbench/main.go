// Command chatbench measures chat latency against the three agents on the Nebius VM.
//
//	chatbench stream-setup -router http://localhost:8080 -agent agents/stream/agent
//	chatbench rtt    -host 1.2.3.4 -region us-west2 -out rtt.json
//	chatbench run    -host 1.2.3.4 -region us-west2 -out results.jsonl
//	chatbench direct -region nebius-vm -out direct.jsonl
//	chatbench report -dir reports/<date>
//	chatbench rescore reports/<date>/us-west2.jsonl reports/<date>/europe-west4.jsonl
//	chatbench env    > agents/langchain/.env
package main

import (
	"fmt"
	"os"
)

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "usage: chatbench stream-setup|run|direct|rtt|report|rescore|env [flags]")
		os.Exit(2)
	}
	var err error
	switch os.Args[1] {
	case "stream-setup":
		err = streamSetup(os.Args[2:])
	case "run":
		err = run(os.Args[2:])
	case "direct":
		err = direct(os.Args[2:])
	case "rtt":
		err = rtt(os.Args[2:])
	case "report":
		err = report(os.Args[2:])
	case "rescore":
		err = rescore(os.Args[2:])
	case "env":
		err = printEnv(os.Args[2:])
	default:
		err = fmt.Errorf("unknown command %q", os.Args[1])
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "chatbench:", err)
		os.Exit(1)
	}
}
