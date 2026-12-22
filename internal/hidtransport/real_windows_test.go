package hidtransport

import (
	"bytes"
	"os"
	"path/filepath"
	"testing"
)

func TestWindowsWritePreservesNumberedReport(t *testing.T) {
	// Use a file in place of the HID collection to inspect the actual write.
	path := filepath.Join(t.TempDir(), "output")
	if err := os.WriteFile(path, nil, 0600); err != nil {
		t.Fatal(err)
	}
	handle, err := Real{}.Open(Info{Path: path})
	if err != nil {
		t.Fatal(err)
	}
	report := [40]byte{0x0A, 0x00, 0x10, 39: 0xE2}
	n, err := handle.Write(report[:])
	closeErr := handle.Close()
	if err != nil || n != len(report) {
		t.Fatalf("Write returned %d, %v", n, err)
	}
	if closeErr != nil {
		t.Fatal(closeErr)
	}
	got, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(got, report[:]) {
		t.Fatalf("wrote %x, want %x", got, report)
	}
}
