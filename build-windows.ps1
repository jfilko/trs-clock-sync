param([string]$Version = 'dev')

$ErrorActionPreference = 'Stop'
$flags = "-s -w -X main.version=$Version"
go build -trimpath -ldflags "$flags -H=windowsgui" -o dist/trs-clock-sync.exe ./cmd/trs-clock-sync
if ($LASTEXITCODE) { throw 'Windowless build failed.' }
go build -trimpath -ldflags $flags -o dist/trs-clock-sync-cli.exe ./cmd/trs-clock-sync
if ($LASTEXITCODE) { throw 'CLI build failed.' }
