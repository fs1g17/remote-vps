# Run once on each Windows machine you connect from (netbook, desktop).
# Creates an SSH key, registers it with your Google account (OS Login),
# and adds a "claude-vm" entry to ~/.ssh/config that tunnels through IAP.
. (Join-Path $PSScriptRoot 'scripts\common.ps1')
Assert-Config

if (-not (Get-Command ssh -ErrorAction SilentlyContinue)) {
    throw 'OpenSSH client not found. Install it: Settings > System > Optional features > OpenSSH Client.'
}

$sshDir = Join-Path $HOME '.ssh'
$key = Join-Path $sshDir 'claude_vm'
New-Item -ItemType Directory -Force $sshDir | Out-Null

if (-not (Test-Path $key)) {
    Write-Step "Creating SSH key $key"
    # Start-Process keeps the empty passphrase ("") intact on PowerShell 5.1 and 7.
    $p = Start-Process ssh-keygen -ArgumentList "-t ed25519 -q -N `"`" -C claude-vm -f `"$key`"" -Wait -NoNewWindow -PassThru
    if ($p.ExitCode -ne 0) { throw 'ssh-keygen failed' }
}

Write-Step 'Registering the key with your Google account (OS Login)'
Invoke-Gcloud compute os-login ssh-keys add "--key-file=$key.pub" "--project=$ProjectId" | Out-Null

$user = Get-GcloudValue compute os-login describe-profile "--project=$ProjectId" '--format=value(posixAccounts[0].username)'
if (-not $user) { throw 'Could not read your OS Login username.' }
Write-Host "OS Login username: $user"

$gcloudCmd = (Get-Command gcloud.cmd).Source
$keyPath = $key -replace '\\', '/'
$begin = "# >>> $SshHostAlias (managed by remote-vps setup-client.ps1) >>>"
$end   = "# <<< $SshHostAlias <<<"
$block = @"
$begin
Host $SshHostAlias
  HostName $VmName
  User $user
  IdentityFile "$keyPath"
  IdentitiesOnly yes
  HostKeyAlias $SshHostAlias
  StrictHostKeyChecking accept-new
  ServerAliveInterval 30
  ServerAliveCountMax 4
  ProxyCommand "$gcloudCmd" compute start-iap-tunnel %h %p --listen-on-stdin --project=$ProjectId --zone=$Zone --verbosity=critical
$end
"@ -replace "`r`n", "`n"

$configPath = Join-Path $sshDir 'config'
$existing = if (Test-Path $configPath) { [IO.File]::ReadAllText($configPath) } else { '' }
$pattern = '(?s)' + [regex]::Escape($begin) + '.*?' + [regex]::Escape($end) + '\n?'
$existing = [regex]::Replace($existing, $pattern, '')
if ($existing -and -not $existing.EndsWith("`n")) { $existing += "`n" }
# UTF-8 without BOM: ssh does not like a BOM.
[IO.File]::WriteAllText($configPath, $existing + $block + "`n", (New-Object Text.UTF8Encoding $false))
Write-Step "Wrote '$SshHostAlias' to $configPath"

Write-Host ''
Write-Host 'Client ready. Connect with connect.cmd (or .\connect.ps1).' -ForegroundColor Green
