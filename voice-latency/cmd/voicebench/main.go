package main

import (
	"fmt"
	"os"
)

func main() {
	if len(os.Args) < 2 {
		usage()
		os.Exit(2)
	}
	var err error
	switch os.Args[1] {
	case "prep-audio":
		err = prepAudio(os.Args[2:])
	case "stream-setup":
		err = streamSetup(os.Args[2:])
	case "voice":
		err = runVoice(os.Args[2:])
	case "rtc":
		err = runRTC(os.Args[2:])
	case "report":
		err = report(os.Args[2:])
	case "rescore":
		err = rescore(os.Args[2:])
	default:
		usage()
		os.Exit(2)
	}
	if err != nil {
		fmt.Fprintf(os.Stderr, "error: %v\n", err)
		os.Exit(1)
	}
}

func usage() {
	fmt.Fprintln(os.Stderr, `usage: voicebench <command> [flags]
  prep-audio    synthesize and trim 48 kHz WAV caller clips for questions
  stream-setup  sync the Stream voice agent directory to the router
  voice         run interleaved Stream vs LiveKit voice TTFA benchmark
  rtc           run Stream vs LiveKit audio & video RTC latency probes
  report        render markdown tables from a report directory
  rescore       re-run the answer check on saved voice JSONL files`)
}
