# Start the VM if needed, wait for SSH, and attach to the persistent tmux session "main".
#   connect.cmd                         default size ($MachineType)
#   connect.cmd -Big                    $BigMachineType, for heavy work such as renders
#   connect.cmd -Size c3d-standard-8    any machine type
param([switch]$Big, [string]$Size)

. (Join-Path $PSScriptRoot 'scripts\common.ps1')
Assert-Config

$wantType = if ($Size) { $Size } elseif ($Big) { $BigMachineType } else { $MachineType }

function Start-ClaudeVm {
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        Write-Step "Starting $VmName (attempt $attempt of 3)"
        & gcloud compute instances start $VmName "--zone=$Zone" "--project=$ProjectId"
        if ($LASTEXITCODE -eq 0) { return }
        if ($attempt -lt 3) { Start-Sleep -Seconds 20 }
    }
    Write-Host ''
    Write-Host "Could not start the VM. If the error mentions resources/capacity, zone $Zone is full right now." -ForegroundColor Yellow
    Write-Host "Try again in a few minutes, or move the VM to another zone in ${Region}:" -ForegroundColor Yellow
    Write-Host "  .\move-zone.ps1 -NewZone $Region-c" -ForegroundColor Yellow
    exit 1
}

# 1. Get the VM running.
$deadline = (Get-Date).AddMinutes(5)
while ($true) {
    $status = Get-VmStatus
    if (-not $status) { throw "VM $VmName not found in $Zone. Run .\setup-cloud.ps1 (or check config.ps1)." }
    if ($status -eq 'RUNNING') {
        $runningType = Get-VmMachineType
        if ($runningType -ne $wantType) {
            Write-Host "The VM is already running as $runningType. To switch to $wantType, run stop.cmd, then connect again." -ForegroundColor Yellow
        }
        break
    }
    if ($status -in 'TERMINATED', 'STOPPED') {
        Set-VmMachineType $wantType
        Start-ClaudeVm
    } elseif ($status -eq 'SUSPENDED') {
        Invoke-Gcloud compute instances resume $VmName "--zone=$Zone" "--project=$ProjectId"
    } else {
        # STOPPING, PROVISIONING, STAGING, ...
        if ((Get-Date) -gt $deadline) { throw "VM stuck in state $status." }
        Write-Host "VM is $status, waiting..."
        Start-Sleep -Seconds 5
    }
}

# 2. Wait until SSH answers through the IAP tunnel.
Write-Step 'Waiting for SSH'
$ready = $false
for ($i = 0; $i -lt 30; $i++) {
    $prev = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    & ssh -o BatchMode=yes -o ConnectTimeout=15 $SshHostAlias true 2>$null
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($code -eq 0) { $ready = $true; break }
    Start-Sleep -Seconds 5
}
if (-not $ready) {
    throw ("SSH did not come up. Check you ran .\setup-client.ps1 on this machine. To see the tunnel's own error:`n" +
        "  gcloud compute start-iap-tunnel $VmName 22 --listen-on-stdin --zone=$Zone --project=$ProjectId")
}

# 3. Attach to tmux. Claude keeps running in tmux if the connection drops.
# No double quotes in here: PowerShell 5.1 mangles them when calling ssh.exe.
$remote = 'until command -v claude-vm-user-setup >/dev/null; do echo Waiting for VM setup to start...; sleep 5; done; claude-vm-user-setup && exec tmux new-session -A -s main'
$forwards = @()
foreach ($port in $ForwardPorts) { $forwards += @('-L', "${port}:localhost:$port") }
if ($ForwardPorts) {
    Write-Host ('Forwarding to this machine: ' + (($ForwardPorts | ForEach-Object { "http://localhost:$_" }) -join '  ')) -ForegroundColor Green
}
while ($true) {
    & ssh -t @forwards $SshHostAlias $remote
    if ($LASTEXITCODE -eq 255) {
        $answer = Read-Host 'Connection lost. Reconnect? [Y/n]'
        if ($answer -notmatch '^[nN]') { continue }
    }
    break
}

# 4. Offer to stop. tmux detach (Ctrl-b d) brings you here.
Write-Host ''
$answer = Read-Host "Stop the VM now to save money? (It also stops itself after $IdleShutdownMinutes idle minutes.) [y/N]"
if ($answer -match '^[yY]') {
    & (Join-Path $PSScriptRoot 'stop.ps1')
} else {
    Write-Host 'VM left running. Run stop.cmd when you are done.'
}
