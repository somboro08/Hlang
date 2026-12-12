package storage

import (
	"encoding/binary"
	"testing"
)

func wavHeader(durationMS int) []byte {
	dataSize := uint32(32000 * durationMS / 1000)
	header := make([]byte, 44)
	copy(header[0:4], "RIFF")
	binary.LittleEndian.PutUint32(header[4:8], dataSize+36)
	copy(header[8:12], "WAVE")
	copy(header[12:16], "fmt ")
	binary.LittleEndian.PutUint32(header[16:20], 16)
	binary.LittleEndian.PutUint16(header[20:22], 1)
	binary.LittleEndian.PutUint16(header[22:24], 1)
	binary.LittleEndian.PutUint32(header[24:28], 16000)
	binary.LittleEndian.PutUint32(header[28:32], 32000)
	binary.LittleEndian.PutUint16(header[32:34], 2)
	binary.LittleEndian.PutUint16(header[34:36], 16)
	copy(header[36:40], "data")
	binary.LittleEndian.PutUint32(header[40:44], dataSize)
	return header
}

func TestValidWAVHeader(t *testing.T) {
	header := wavHeader(500)
	if !validWAVHeader(header, 16044) {
		t.Fatal("canonical 16 kHz mono PCM WAV should be accepted")
	}
	if validWAVHeader(header, 16045) {
		t.Fatal("mismatched file size should be rejected")
	}
	badChannels := append([]byte(nil), header...)
	binary.LittleEndian.PutUint16(badChannels[22:24], 2)
	if validWAVHeader(badChannels, 16044) {
		t.Fatal("stereo audio should be rejected")
	}
	if validWAVHeader(wavHeader(400), 12844) {
		t.Fatal("audio shorter than 500 ms should be rejected")
	}
	if validWAVHeader(wavHeader(120001), int64(32000*120001/1000)+44) {
		t.Fatal("audio longer than 120 seconds should be rejected")
	}
}
