package main

import (
	"bytes"
	_ "embed"
	"fmt"
	"sync"
	"time"

	"github.com/pion/rtp"
	"github.com/pion/rtp/codecs"
	"golang.org/x/image/vp8"
)

// Pre-encoded 1280x720 VP8 frames: dark (avg Y=20) and bright (avg Y=235), generated
// with ffmpeg libvpx at 30 fps. Each color has a multi-packet keyframe (~20 KB) and a
// matching interframe P-frame (~3.7 KB) so the sender publishes a realistic 720p30 GOP
// (~1.0-1.15 Mbps) instead of all-keyframes, while still flipping immediately with a
// keyframe on each probe and on PLI/FIR requests.
//
//go:embed frames/dark.vp8
var vp8DarkFrame []byte

//go:embed frames/bright.vp8
var vp8BrightFrame []byte

//go:embed frames/dark_delta.vp8
var vp8DarkDelta []byte

//go:embed frames/bright_delta.vp8
var vp8BrightDelta []byte

// videoFrame is a decoded video frame's luma and wall-clock arrival time.
type videoFrame struct {
	ReceivedAt time.Time
	Luma       uint8
}

// vp8Reassembler reassembles VP8 frames from RTP packets with wrap-aware sequence
// continuity checks and decodes each keyframe's luma.
type vp8Reassembler struct {
	mu         sync.Mutex
	curTS      uint32
	lastSeq    uint16
	hasCur     bool
	lastDoneTS uint32
	hasDoneTS  bool
	buf        []byte
	dec        *vp8.Decoder
}

func newVP8Reassembler() *vp8Reassembler {
	return &vp8Reassembler{dec: vp8.NewDecoder()}
}

// push feeds one RTP packet and returns a decoded videoFrame when a complete frame finishes.
// Frames with missing, reordered, or duplicate packets, or replayed timestamps, are dropped.
func (r *vp8Reassembler) push(pkt *rtp.Packet) (videoFrame, bool) {
	if len(pkt.Payload) == 0 {
		return videoFrame{}, false
	}
	var vp8pkt codecs.VP8Packet
	payload, err := vp8pkt.Unmarshal(pkt.Payload)
	if err != nil || len(payload) == 0 {
		return videoFrame{}, false
	}
	r.mu.Lock()
	defer r.mu.Unlock()

	if vp8pkt.S == 1 && vp8pkt.PID == 0 {
		if r.hasDoneTS && pkt.Timestamp == r.lastDoneTS {
			return videoFrame{}, false
		}
		if r.hasCur && pkt.Timestamp == r.curTS {
			r.hasCur = false
			r.buf = r.buf[:0]
			return videoFrame{}, false
		}
		r.buf = append(r.buf[:0], payload...)
		r.curTS = pkt.Timestamp
		r.lastSeq = pkt.SequenceNumber
		r.hasCur = true
	} else if r.hasCur && pkt.Timestamp == r.curTS {
		if pkt.SequenceNumber != r.lastSeq+1 {
			r.hasCur = false
			r.buf = r.buf[:0]
			return videoFrame{}, false
		}
		r.lastSeq = pkt.SequenceNumber
		r.buf = append(r.buf, payload...)
	} else {
		return videoFrame{}, false
	}

	if !pkt.Marker {
		return videoFrame{}, false
	}
	frameBytes := r.buf
	r.lastDoneTS = r.curTS
	r.hasDoneTS = true
	r.hasCur = false
	r.buf = r.buf[:0]

	// RFC 6386 bit 0 == 0 indicates a keyframe; P-frames are sequence-checked above
	// and skipped for pixel luma decoding (probe flips always emit keyframes).
	if len(frameBytes) == 0 || frameBytes[0]&1 != 0 {
		return videoFrame{}, false
	}
	luma, err := r.decodeLuma(frameBytes)
	if err != nil {
		return videoFrame{}, false
	}
	return videoFrame{ReceivedAt: time.Now(), Luma: luma}, true
}

func (r *vp8Reassembler) decodeLuma(frame []byte) (uint8, error) {
	r.dec.Init(bytes.NewReader(frame), len(frame))
	if _, err := r.dec.DecodeFrameHeader(); err != nil {
		return 0, err
	}
	img, err := r.dec.DecodeFrame()
	if err != nil {
		return 0, err
	}
	if len(img.Y) == 0 {
		return 0, fmt.Errorf("empty Y plane")
	}
	w, h := img.Rect.Dx(), img.Rect.Dy()
	var sum uint64
	var count uint64
	for y := 0; y < h; y += 16 {
		row := y * img.YStride
		for x := 0; x < w; x += 16 {
			idx := row + x
			if idx < len(img.Y) {
				sum += uint64(img.Y[idx])
				count++
			}
		}
	}
	if count == 0 {
		return 0, fmt.Errorf("empty Y sample grid")
	}
	return uint8(sum / count), nil
}
