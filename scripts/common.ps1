# Shared helpers, dot-sourced by the top-level scripts.
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot '..\config.ps1')

$NetworkName     = 'claude-net'
$SubnetName      = 'claude-subnet'
$SubnetRange     = '10.10.0.0/24'
$FirewallRule    = 'claude-allow-iap-ssh'
$IapSourceRange  = '35.235.240.0/20'   # Google's IAP TCP forwarding range
$NetworkTag      = 'claude-vm'
$ProvisionScript = (Resolve-Path (Join-Path $PSScriptRoot '..\vm\provision.sh')).Path

function Write-Step([string]$Message) { Write-Host "==> $Message" -ForegroundColor Cyan }

function Assert-Config {
    if (-not $ProjectId -or $ProjectId -eq 'your-project-id') {
        throw "Set `$ProjectId in config.ps1 first."
    }
    if (-not $Zone.StartsWith("$Region-")) {
        throw "Zone '$Zone' is not in region '$Region'. Fix config.ps1."
    }
    if (-not (Get-Command gcloud -ErrorAction SilentlyContinue)) {
        throw "gcloud not found. Install the Google Cloud CLI: https://cloud.google.com/sdk/docs/install"
    }
}

# Run gcloud and stop the script if it fails.
function Invoke-Gcloud {
    & gcloud @args
    if ($LASTEXITCODE -ne 0) { throw "gcloud $($args -join ' ') failed (exit $LASTEXITCODE)" }
}

# Run gcloud quietly; return its trimmed output, or $null if it failed.
function Get-GcloudValue {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & gcloud @args 2>$null
        if ($LASTEXITCODE -ne 0) { return $null }
        return ($out | Out-String).Trim()
    } finally { $ErrorActionPreference = $prev }
}

# Instance metadata the VM reads at runtime (idle timeout, repo list).
function Get-VmMetadataArg {
    $repoList = ($Repos -join ' ')
    "--metadata=enable-oslogin=TRUE,idle-shutdown-minutes=$IdleShutdownMinutes,repos=$repoList"
}

function Get-VmMachineType {
    Get-GcloudValue compute instances describe $VmName "--zone=$Zone" "--project=$ProjectId" '--format=value(machineType.basename())'
}

# Change the VM's size. Only works while it is stopped; does nothing if it already has that size.
function Set-VmMachineType([string]$Type) {
    $current = Get-VmMachineType
    if ($current -eq $Type) { return }
    Write-Step "Changing machine type $current -> $Type"
    Invoke-Gcloud compute instances set-machine-type $VmName "--machine-type=$Type" "--zone=$Zone" "--project=$ProjectId"
}

function Get-VmStatus([string]$InZone = $Zone) {
    Get-GcloudValue compute instances describe $VmName "--zone=$InZone" "--project=$ProjectId" '--format=value(status)'
}

# Create the VM. With -BootDisk, attach that existing disk instead of a fresh Ubuntu image.
function New-ClaudeVm([string]$InZone, [string]$BootDisk) {
    $create = @(
        'compute', 'instances', 'create', $VmName,
        "--project=$ProjectId", "--zone=$InZone",
        "--machine-type=$MachineType",
        "--network=$NetworkName", "--subnet=$SubnetName", "--tags=$NetworkTag",
        '--no-service-account', '--no-scopes',
        (Get-VmMetadataArg),
        "--metadata-from-file=startup-script=$ProvisionScript",
        '--shielded-secure-boot', '--shielded-vtpm', '--shielded-integrity-monitoring'
    )
    if ($BootDisk) {
        $create += "--disk=name=$BootDisk,boot=yes,auto-delete=no"
    } else {
        $create += @(
            '--image-family=ubuntu-2404-lts-amd64', '--image-project=ubuntu-os-cloud',
            "--boot-disk-size=${DiskSizeGb}GB", '--boot-disk-type=pd-balanced',
            '--no-boot-disk-auto-delete'
        )
    }
    Invoke-Gcloud @create
}
