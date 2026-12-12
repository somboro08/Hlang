package httpapi

import (
	"bytes"
	"encoding/binary"
	"errors"
	"fmt"
	"hash"
	"crypto/sha256"
	"io"
	"mime/multipart"
	"net/http"
	"regexp"
	"strconv"
	"strings"

	"hlang/backend/api/internal/contribution"
)

const maxAudioUploadBytes = 12 * 1024 * 1024

var checksumPattern = regexp.MustCompile(`^[a-f0-9]{64}$`)

func inspectUploadedWAV(file multipart.File, size int64) (contribution.AudioMetadata, []byte, error) {
	if size < 44 || size > maxAudioUploadBytes { return contribution.AudioMetadata{}, nil, errors.New("invalid_audio_file_size") }
	content, err := io.ReadAll(io.LimitReader(file, maxAudioUploadBytes+1))
	if err != nil { return contribution.AudioMetadata{}, nil, err }
	if int64(len(content)) != size || len(content) > maxAudioUploadBytes { return contribution.AudioMetadata{}, nil, errors.New("invalid_audio_file_size") }
	if string(content[0:4]) != "RIFF" || string(content[8:12]) != "WAVE" || string(content[12:16]) != "fmt " || string(content[36:40]) != "data" {
		return contribution.AudioMetadata{}, nil, errors.New("invalid_wav_header")
	}
	riffSize := binary.LittleEndian.Uint32(content[4:8])
	fmtSize := binary.LittleEndian.Uint32(content[16:20])
	format := binary.LittleEndian.Uint16(content[20:22])
	channels := binary.LittleEndian.Uint16(content[22:24])
	sampleRate := binary.LittleEndian.Uint32(content[24:28])
	byteRate := binary.LittleEndian.Uint32(content[28:32])
	blockAlign := binary.LittleEndian.Uint16(content[32:34])
	bits := binary.LittleEndian.Uint16(content[34:36])
	dataSize := binary.LittleEndian.Uint32(content[40:44])
	if uint64(riffSize) != uint64(len(content)-8) || fmtSize != 16 || uint64(dataSize) != uint64(len(content)-44) || dataSize == 0 {
		return contribution.AudioMetadata{}, nil, errors.New("invalid_wav_header")
	}
	if format != 1 || channels != 1 || sampleRate != 16000 || bits != 16 || blockAlign != 2 || byteRate != 32000 || dataSize%2 != 0 {
		return contribution.AudioMetadata{}, nil, errors.New("unsupported_audio_format")
	}
	duration := int64(dataSize) * 1000 / int64(byteRate)
	if duration < 500 || duration > 120000 { return contribution.AudioMetadata{}, nil, errors.New("audio_duration_out_of_range") }
	sum := sha256.Sum256(content)
	return contribution.AudioMetadata{SizeBytes:int64(len(content)), DurationMS:int32(duration), SampleRateHz:16000, Channels:1, ChecksumSHA256:fmt.Sprintf("%x", sum)}, content, nil
}

func parseMultipartFile(r *http.Request, w http.ResponseWriter) (multipart.File, *multipart.FileHeader, error) {
	r.Body = http.MaxBytesReader(w, r.Body, maxAudioUploadBytes+64*1024)
	if err := r.ParseMultipartForm(1 * 1024 * 1024); err != nil { return nil, nil, err }
	file, header, err := r.FormFile("file")
	if err != nil { return nil, nil, err }
	if header.Size > maxAudioUploadBytes { file.Close(); return nil, nil, errors.New("invalid_audio_file_size") }
	return file, header, nil
}

func validAudioRequestFields(r *http.Request) (string, string, error) {
	itemID := strings.TrimSpace(r.FormValue("item_id"))
	translationID := strings.TrimSpace(r.FormValue("translation_id"))
	if err := contribution.ValidateAudioTarget(itemID, translationID); err != nil { return "", "", err }
	if itemID != "" && !validUUID(itemID) || translationID != "" && !validUUID(translationID) {
		return "", "", contribution.ErrInvalidAudioTarget
	}
	return itemID, translationID, nil
}

func unusedAudioHelpers(_ hash.Hash, _ *bytes.Buffer, _ *regexp.Regexp, _ = strconv.IntSize) {}
