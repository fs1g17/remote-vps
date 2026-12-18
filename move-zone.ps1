# Move the VM (with its disk: tools, logins, repos) to another zone in the same region.
# Use when connect fails because the current zone has no capacity.
param([Parameter(Mandatory = $true)][string]$NewZone)

. (Join-Path $PSScriptRoot 'scripts\common.ps1')
Assert-Config

if (-not $NewZone.StartsWith("$Region-")) { throw "$NewZone is not in $Region (the subnet only exists there)." }
if ($NewZone -eq $Zone) { throw "The VM is already in $Zone." }

$status = Get-VmStatus
if (-not $status) { throw "VM $VmName not found in $Zone." }
if ($status -notin 'TERMINATED', 'STOPPED') {
    Write-Step "Stopping $VmName"
    Invoke-Gcloud compute instances stop $VmName "--zone=$Zone" "--project=$ProjectId"
}

$oldDisk = Get-GcloudValue compute instances describe $VmName "--zone=$Zone" "--project=$ProjectId" '--format=value(disks[0].source.basename())'
if (-not $oldDisk) { throw 'Could not find the boot disk.' }
$stamp = Get-Date -Format 'yyyyMMdd-HHmm'
$snapshot = "$VmName-move-$stamp"
$newDisk = "$VmName-boot-$stamp"

Write-Step "Snapshotting $oldDisk"
Invoke-Gcloud compute disks snapshot $oldDisk "--zone=$Zone" "--snapshot-names=$snapshot" "--project=$ProjectId"

Write-Step "Creating disk $newDisk in $NewZone"
Invoke-Gcloud compute disks create $newDisk "--zone=$NewZone" "--source-snapshot=$snapshot" --type=pd-balanced "--project=$ProjectId"

Write-Step "Replacing the VM (the old disk is kept until you delete it)"
Invoke-Gcloud compute instances delete $VmName "--zone=$Zone" "--project=$ProjectId" --keep-disks=all --quiet
New-ClaudeVm -InZone $NewZone -BootDisk $newDisk

$configPath = Join-Path $PSScriptRoot 'config.ps1'
$text = [IO.File]::ReadAllText($configPath)
$text = [regex]::Replace($text, '(?m)^(\$Zone\s*=\s*)"[^"]*"', "`${1}`"$NewZone`"")
[IO.File]::WriteAllText($configPath, $text, (New-Object Text.UTF8Encoding $false))
Write-Step "config.ps1 now says Zone = $NewZone"

Write-Host ''
Write-Host 'Done. Re-run .\setup-client.ps1 on each computer (the SSH config contains the zone).' -ForegroundColor Green
Write-Host 'Once the new VM works, delete the old disk and the snapshot to stop paying for them:'
Write-Host "  gcloud compute disks delete $oldDisk --zone=$Zone --project=$ProjectId"
Write-Host "  gcloud compute snapshots delete $snapshot --project=$ProjectId"
