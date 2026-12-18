# Stop the VM. While stopped you pay only for the disk; everything on it is kept.
. (Join-Path $PSScriptRoot 'scripts\common.ps1')
Assert-Config

$status = Get-VmStatus
if (-not $status) { throw "VM $VmName not found in $Zone." }
if ($status -in 'TERMINATED', 'STOPPED') {
    Write-Host "$VmName is already stopped."
} else {
    Write-Step "Stopping $VmName"
    Invoke-Gcloud compute instances stop $VmName "--zone=$Zone" "--project=$ProjectId"
    Write-Host 'Stopped. Only the disk is billed now.' -ForegroundColor Green
}

# Put a big VM back to the default size, so a start from the phone app isn't the expensive one.
try { Set-VmMachineType $MachineType } catch { Write-Host "Could not reset the machine type: $_" -ForegroundColor Yellow }
