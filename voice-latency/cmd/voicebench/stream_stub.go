//go:build livekit

package main

import (
	"context"
	"errors"
)

const compiledFramework = "livekit"

var errStreamBuildRequired = errors.New("stream support requires building without -tags livekit")

func streamSetup([]string) error {
	return errStreamBuildRequired
}

func openStreamVoiceSession(context.Context, string, Config, int) (voicePeer, float64, float64, float64, error) {
	return nil, 0, 0, 0, errStreamBuildRequired
}

func openStreamRTCProbePair(context.Context, Config) (*rtcProbePair, error) {
	return nil, errStreamBuildRequired
}
