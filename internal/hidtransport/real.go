package hidtransport

import (
	"os"
	"runtime"

	"github.com/bearsh/hid"
)

// Real is the Backend implementation backed by github.com/bearsh/hid.
type Real struct{}

func (Real) Enumerate(vendorID, productID uint16) []Info {
	devices := hid.Enumerate(vendorID, productID)
	infos := make([]Info, len(devices))
	for i, d := range devices {
		infos[i] = Info{VendorID: d.VendorID, ProductID: d.ProductID, UsagePage: d.UsagePage, Usage: d.Usage, Path: d.Path}
	}
	return infos
}

func (Real) Open(info Info) (Handle, error) {
	if runtime.GOOS == "windows" {
		// bearsh/hid v1.6.0 prepends a zero report ID on Windows.
		// Write directly to the enumerated collection to preserve the
		// numbered report's existing ID and length.
		return os.OpenFile(info.Path, os.O_WRONLY, 0)
	}
	return hid.DeviceInfo{Path: info.Path, VendorID: info.VendorID, ProductID: info.ProductID}.Open()
}
