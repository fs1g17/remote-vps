# One-time (and safe to re-run): network, firewall and VM in your Google Cloud project.
# Re-running updates the VM's startup script and idle setting from this repo.
. (Join-Path $PSScriptRoot 'scripts\common.ps1')
Assert-Config

Write-Step "Project $ProjectId, zone $Zone"

Write-Step 'Enabling Compute Engine, IAP and OS Login APIs (first time can take a minute)'
Invoke-Gcloud services enable compute.googleapis.com iap.googleapis.com oslogin.googleapis.com "--project=$ProjectId"

if (-not (Get-GcloudValue compute networks describe $NetworkName "--project=$ProjectId" '--format=value(name)')) {
    Write-Step "Creating network $NetworkName"
    Invoke-Gcloud compute networks create $NetworkName --subnet-mode=custom "--project=$ProjectId"
}

if (-not (Get-GcloudValue compute networks subnets describe $SubnetName "--region=$Region" "--project=$ProjectId" '--format=value(name)')) {
    Write-Step "Creating subnet $SubnetName in $Region"
    Invoke-Gcloud compute networks subnets create $SubnetName "--network=$NetworkName" "--region=$Region" "--range=$SubnetRange" "--project=$ProjectId"
}

if (-not (Get-GcloudValue compute firewall-rules describe $FirewallRule "--project=$ProjectId" '--format=value(name)')) {
    Write-Step 'Allowing SSH only from Google IAP (no SSH open to the internet)'
    Invoke-Gcloud compute firewall-rules create $FirewallRule "--network=$NetworkName" --direction=INGRESS --action=allow --rules=tcp:22 "--source-ranges=$IapSourceRange" "--target-tags=$NetworkTag" "--project=$ProjectId"
}

if (Get-VmStatus) {
    Write-Step "VM $VmName exists: updating its startup script, idle setting and repo list"
    Invoke-Gcloud compute instances add-metadata $VmName "--zone=$Zone" "--project=$ProjectId" `
        (Get-VmMetadataArg) "--metadata-from-file=startup-script=$ProvisionScript"
    Write-Host 'Startup script changes apply on the next boot (stop + connect).'

    $bootDisk = Get-GcloudValue compute instances describe $VmName "--zone=$Zone" "--project=$ProjectId" '--format=value(disks[0].source.basename())'
    $currentGb = [int](Get-GcloudValue compute disks describe $bootDisk "--zone=$Zone" "--project=$ProjectId" '--format=value(sizeGb)')
    if ($currentGb -lt $DiskSizeGb) {
        Write-Step "Growing disk $bootDisk from ${currentGb}GB to ${DiskSizeGb}GB (no data is touched)"
        Invoke-Gcloud compute disks resize $bootDisk "--size=${DiskSizeGb}GB" "--zone=$Zone" "--project=$ProjectId" --quiet
        Write-Host 'The filesystem grows to fill it on the next boot.'
    } elseif ($currentGb -gt $DiskSizeGb) {
        Write-Host "Disk is ${currentGb}GB, larger than DiskSizeGb=$DiskSizeGb. Disks cannot shrink; leaving it." -ForegroundColor Yellow
    }
} else {
    Write-Step "Creating VM $VmName ($MachineType, ${DiskSizeGb}GB disk)"
    New-ClaudeVm -InZone $Zone
    Write-Host 'The VM is installing its toolchain now (about 5 minutes on first boot).'
}

Write-Host ''
Write-Host 'Cloud side done. Next, on each computer you connect from: .\setup-client.ps1' -ForegroundColor Green
