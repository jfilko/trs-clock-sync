param(
    [switch]$Uninstall,
    [string]$BinaryDirectory
)

$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT' -or $env:PROCESSOR_ARCHITECTURE -ne 'AMD64') {
    throw 'Run this installer in 64-bit PowerShell on Windows x64.'
}

$name = 'trs-clock-sync'
$installDir = Join-Path $env:LOCALAPPDATA $name
$exe = Join-Path $installDir "$name.exe"
$cli = Join-Path $installDir "$name-cli.exe"
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$taskName = "$name-$($identity.User.Value)"
$task = Get-ScheduledTask -TaskPath '\' -TaskName $taskName -ErrorAction SilentlyContinue

function Stop-ClockSync {
    # Keep process handles so updates wait for Windows to release the binary.
    $running = Get-Process -Name $name -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -eq $exe }
    if ($task) { Stop-ScheduledTask -InputObject $task }
    # Also handle copies started by the previous per-user Run entry.
    foreach ($process in $running) {
        if (!$process.HasExited) { Stop-Process -InputObject $process -Force }
        if (!$process.WaitForExit(10000)) { throw "Timed out waiting for $name to exit." }
    }
}

function Remove-OldStartup {
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    $command = Get-ItemPropertyValue -Path $key -Name $name -ErrorAction SilentlyContinue
    if ($command -like '*trs-clock-sync\trs-clock-sync.exe*') {
        Remove-ItemProperty -Path $key -Name $name
    }
}

if ($Uninstall) {
    Stop-ClockSync
    if ($task) { Unregister-ScheduledTask -InputObject $task -Confirm:$false }
    Remove-OldStartup
    foreach ($file in $exe, $cli) {
        if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
    }
    if ((Test-Path -LiteralPath $installDir) -and !(Get-ChildItem -LiteralPath $installDir -Force)) {
        Remove-Item -LiteralPath $installDir
    }
    Write-Host "Removed $name for $($identity.Name)."
    return
}

function Get-ReleaseFiles($temp) {
    $ProgressPreference = 'SilentlyContinue'
    $repo = 'jfilko/trs-clock-sync'
    Write-Host 'Fetching the latest release from GitHub...'
    $tag = (Invoke-RestMethod "https://api.github.com/repos/$repo/releases/latest" -UseBasicParsing).tag_name
    if ($tag -notmatch '^v?\d+\.\d+\.\d+$') { throw "Unexpected release tag: $tag" }
    $archive = "${name}_$($tag.TrimStart('v'))_windows_amd64.zip"
    $url = "https://github.com/$repo/releases/download/$tag"
    $zip = Join-Path $temp $archive
    $checksums = Join-Path $temp 'checksums.txt'
    Write-Host "Downloading and verifying $archive..."
    Invoke-WebRequest "$url/$archive" -UseBasicParsing -OutFile $zip
    Invoke-WebRequest "$url/checksums.txt" -UseBasicParsing -OutFile $checksums
    $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
    if ((Get-Content -LiteralPath $checksums) -notcontains "$hash  $archive") {
        throw "SHA-256 verification failed for $archive."
    }
    Expand-Archive -LiteralPath $zip -DestinationPath $temp
}

$temp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$null = New-Item -ItemType Directory -Path $temp
$oldProtocol = [Net.ServicePointManager]::SecurityProtocol
try {
    if (!$BinaryDirectory) {
        [Net.ServicePointManager]::SecurityProtocol = $oldProtocol -bor [Net.SecurityProtocolType]::Tls12
        Get-ReleaseFiles $temp
        $BinaryDirectory = $temp
    }
    $background = Join-Path $BinaryDirectory "$name.exe"
    $console = Join-Path $BinaryDirectory "$name-cli.exe"
    if (!(Test-Path -LiteralPath $background -PathType Leaf) -or !(Test-Path -LiteralPath $console -PathType Leaf)) {
        throw "Both $name.exe and $name-cli.exe are required. For older releases, build from source and use -BinaryDirectory .\dist."
    }

    $action = New-ScheduledTaskAction -Execute $exe
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $identity.Name
    $principal = New-ScheduledTaskPrincipal -UserId $identity.Name -LogonType Interactive -RunLevel Limited
    $options = @{
        AllowStartIfOnBatteries = $true
        DontStopIfGoingOnBatteries = $true
        ExecutionTimeLimit = [TimeSpan]::Zero
        MultipleInstances = 'IgnoreNew'
        RestartCount = 3
        RestartInterval = [TimeSpan]::FromMinutes(1)
    }
    $settings = New-ScheduledTaskSettingsSet @options
    $definition = New-ScheduledTask -Action $action -Trigger $trigger -Principal $principal -Settings $settings

    $null = New-Item -ItemType Directory -Path $installDir -Force
    Copy-Item -LiteralPath $console -Destination $cli -Force
    Stop-ClockSync
    Copy-Item -LiteralPath $background -Destination $exe -Force
    $null = Register-ScheduledTask -TaskPath '\' -TaskName $taskName -InputObject $definition -Force
    Start-ScheduledTask -TaskPath '\' -TaskName $taskName
    Remove-OldStartup
    Write-Host "Installed $name. Task $taskName starts now and at sign-in."
} finally {
    [Net.ServicePointManager]::SecurityProtocol = $oldProtocol
    Remove-Item -LiteralPath $temp -Recurse -Force
}
