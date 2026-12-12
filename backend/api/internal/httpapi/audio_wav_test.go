package httpapi

import (
	"bytes"
	"encoding/binary"
	"strings"
	"testing"
)

func validTestWAV(durationMS int) []byte {
	dataSize := uint32(32000 * durationMS / 1000)
	result := make([]byte, 44+dataSize)
	copy(result[0:4], "RIFF")
	binary.LittleEndian.PutUint32(result[4:8], uint32(len(result)-8))
	copy(result[8:12], "WAVE")
	copy(result[12:16], "fmt ")
	binary.LittleEndian.PutUint32(result[16:20], 16)
	binary.LittleEndian.PutUint16(result[20:22], 1)
	binary.LittleEndian.PutUint16(result[22:24], 1)
	binary.LittleEndian.PutUint32(result[24:28], 16000)
	binary.LittleEndian.PutUint32(result[28:32], 32000)
	binary.LittleEndian.PutUint16(result[32:34], 2)
	binary.LittleEndian.PutUint16(result[34:36], 16)
	copy(result[36:40], "data")
	binary.LittleEndian.PutUint32(result[40:44], dataSize)
	return result
}

func TestInspectUploadedWAVAcceptsCanonicalPCM(t *testing.T) {
	input := validTestWAV(1000)
	metadata, content, err := inspectUploadedWAV(bytes.NewReader(input), int64(len(input)))
	if err != nil { t.Fatal(err) }
	if metadata.DurationMS != 1000 || metadata.SampleRateHz != 16000 || metadata.Channels != 1 || metadata.SizeBytes != int64(len(input)) {
		t.Fatalf("unexpected metadata: %+v", metadata)
	}
	if len(metadata.ChecksumSHA256) != 64 || !bytes.Equal(content, input) { t.Fatal("checksum or content mismatch") }
}

func TestInspectUploadedWAVRejectsInvalidFiles(t *testing.T) {
	valid := validTestWAV(1000)
	tests := []struct{name string; content []byte; size int64}{
		{"too_short", []byte("RIFF"), 4},
		{"wrong_riff_length", append([]byte(nil), valid...), int64(len(valid))},
		{"unsupported_sample_rate", append([]byte(nil), valid...), int64(len(valid))},
		{"duration_too_short", validTestWAV(100), int64(len(validTestWAV(100)))},
		{"duration_too_long", validTestWAV(121000), int64(len(validTestWAV(121000)))},
	}
	badLength := append([]byte(nil), valid...)
	binary.LittleEndian.PutUint32(badLength[4:8], 1)
	tests[1].content = badLength
	badRate := append([]byte(nil), valid...)
	binary.LittleEndian.PutUint32(badRate[24:28], 8000)
	tests[2].content = badRate
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			if _, _, err := inspectUploadedWAV(bytes.NewReader(tc.content), tc.size); err == nil { t.Fatal("expected invalid WAV to be rejected") }
		})
	}
}

func TestInspectUploadedWAVRejectsOversizedAndTruncatedInput(t *testing.T) {
	if _, _, err := inspectUploadedWAV(bytes.NewReader(validTestWAV(1000)), maxAudioUploadBytes+1); err == nil { t.Fatal("oversized file accepted") }
	input := validTestWAV(1000)
	if _, _, err := inspectUploadedWAV(bytes.NewReader(input[:len(input)-2]), int64(len(input))); err == nil { t.Fatal("truncated file accepted") }
	if _, _, err := inspectUploadedWAV(strings.NewReader(strings.Repeat("x", 45)), 45); err == nil { t.Fatal("non-WAV accepted") }
}
