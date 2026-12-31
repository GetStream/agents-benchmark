//go:build !livekit

package main

import (
	"context"
	"errors"
)

const compiledFramework = "stream"

var errLiveKitBuildRequired = errors.New("livekit support requires building with -modfile=go.livekit.mod -tags livekit")

func openLiveKitVoiceSession(context.Context, int) (voicePeer, float64, float64, float64, error) {
	return nil, 0, 0, 0, errLiveKitBuildRequired
}

func openLiveKitRTCProbePair(context.Context, Config) (*rtcProbePair, error) {
	return nil, errLiveKitBuildRequired
}
