# Copy git-ignored env files ($EnvFiles in config.ps1) from this PC's repos to ~/code/<repo> on the VM.
# Goes through the same IAP tunnel as SSH; secrets never touch git. Run it after clone-repos on the VM.
#   .\sync-env.ps1                # all repos in $EnvFiles
#   .\sync-env.ps1 -Repo front    # just one
param([string[]]$Repo)

. (Join-Path $PSScriptRoot 'scripts\common.ps1')
Assert-Config

if ((Get-VmStatus) -ne 'RUNNING') { throw "$VmName is not running. Start it with connect.cmd first." }

$tar = Join-Path $env:SystemRoot 'System32\tar.exe'

# Keep only the $LaunchJsonKeep configurations of a VS Code launch.json and add $LaunchJsonEnvDefaults.
function Convert-LaunchJson([string]$Path) {
    $raw = [IO.File]::ReadAllText($Path)
    $raw = [regex]::Replace($raw, '(?m)^\s*//.*$', '')        # JSONC line comments
    $raw = [regex]::Replace($raw, ',(\s*[}\]])', '$1')        # trailing commas
    $json = $raw | ConvertFrom-Json
    $all = @($json.configurations)
    $keep = @($all | Where-Object { $LaunchJsonKeep -contains $_.name })
    foreach ($c in $keep) {
        if (-not $c.env) { $c | Add-Member -NotePropertyName env -NotePropertyValue ([pscustomobject]@{}) }
        foreach ($k in $LaunchJsonEnvDefaults.Keys) {
            if ($c.env.PSObject.Properties.Name -notcontains $k) {
                $c.env | Add-Member -NotePropertyName $k -NotePropertyValue $LaunchJsonEnvDefaults[$k]
            }
        }
    }
    $json.configurations = $keep
    [IO.File]::WriteAllText($Path, ($json | ConvertTo-Json -Depth 20), (New-Object Text.UTF8Encoding $false))
    $dropped = @($all | Where-Object { $LaunchJsonKeep -notcontains $_.name } | ForEach-Object { $_.name })
    Write-Host "  launch.json: kept $(($keep | ForEach-Object { $_.name }) -join ', ')$(if ($dropped) { "; left out $($dropped -join ', ')" })"
}
$names = if ($Repo) { $Repo } else { $EnvFiles.Keys }
$problems = 0

foreach ($name in $names) {
    if (-not $EnvFiles.ContainsKey($name)) { Write-Host "No env files configured for '$name'." -ForegroundColor Yellow; $problems++; continue }
    $src = Join-Path $LocalReposDir $name
    $paths = @($EnvFiles[$name] | Where-Object { Test-Path (Join-Path $src $_) })
    $missing = @($EnvFiles[$name] | Where-Object { $paths -notcontains $_ })
    foreach ($m in $missing) { Write-Host "  skip $name/$m (not found on this PC)" -ForegroundColor Yellow }
    if (-not $paths) { $problems++; continue }

    Write-Step "$name : $($paths -join ', ')"
    $tmp = Join-Path $env:TEMP "claude-vm-env-$name.tar"
    $stage = Join-Path $env:TEMP "claude-vm-env-$name"
    try {
        # Stage a copy so files can be trimmed without touching the originals.
        Remove-Item -Recurse -Force $stage -ErrorAction SilentlyContinue
        foreach ($p in $paths) {
            $to = Join-Path $stage $p
            New-Item -ItemType Directory -Force (Split-Path $to -Parent) | Out-Null
            Copy-Item -Recurse -Force (Join-Path $src $p) $to
        }
        $launch = Join-Path $stage '.vscode\launch.json'
        if (Test-Path $launch) { Convert-LaunchJson $launch }
        & $tar -cf $tmp -C $stage @paths
        if ($LASTEXITCODE -ne 0) { throw "tar failed for $name" }
        & scp -q $tmp "${SshHostAlias}:/tmp/env-$name.tar"
        if ($LASTEXITCODE -ne 0) { throw "scp failed for $name" }
        $list = $paths -join ' '
        # No double quotes in the remote command: PowerShell 5.1 mangles them for ssh.exe.
        $remote ="f=/tmp/env-$name.tar; d=~/code/$name; if [ -d `$d/.git ]; then tar -xf `$f -C `$d; (cd `$d && chmod -R go-rwx $list); rm -f `$f; echo copied; else rm -f `$f; echo not-cloned; fi"
        $result = & ssh $SshHostAlias $remote
        if ($result -match 'not-cloned') {
            Write-Host "  ~/code/$name is not cloned on the VM yet. Run clone-repos there, then sync-env again." -ForegroundColor Yellow
            $problems++
        } else {
            Write-Host "  copied to ~/code/$name (readable only by you)"
        }
    } finally {
        Remove-Item $tmp -ErrorAction SilentlyContinue
        Remove-Item -Recurse -Force $stage -ErrorAction SilentlyContinue
    }
}

if ($problems) { exit 1 }
Write-Host 'Env files are on the VM.' -ForegroundColor Green
