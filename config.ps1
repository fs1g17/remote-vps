# Settings for the Claude VM. Edit ProjectId before running anything.

$ProjectId   = "remote-coding-agent-518112"   # the Google Cloud project you created
$Region      = "europe-west1"      # Belgium. Others: europe-west2 London, europe-west4 Netherlands, europe-west3 Frankfurt
$Zone        = "europe-west1-b"    # must be inside $Region
$VmName      = "claude-vm"
$MachineType    = "e2-standard-8"  # default size: 8 vCPU / 32 GB. See "VM sizes" in README.md.
$BigMachineType = "n2d-standard-8" # used by connect-big.cmd (connect.cmd -Big): 8 vCPU / 32 GB, faster cores
$DiskSizeGb  = 50                  # can only grow; setup-cloud.ps1 resizes an existing disk

# Power the VM off after this many minutes with no SSH connection and no load. 0 = never.
$IdleShutdownMinutes = 60

# Name you type for plain SSH: ssh claude-vm
$SshHostAlias = "claude-vm"

# VM ports forwarded to this machine's localhost on every connect.
#   3000 front (open http://localhost:3000/app)   3210 raw-to-reel web   3211 Remotion Studio
$ForwardPorts = @(3000, 3210, 3211)

# Repos that `clone-repos` (run on the VM) clones into ~/code/<name>. HTTPS so gh/glab sign-in covers them.
$Repos = @(
    "https://github.com/fs1g17/remote-vps.git",
    "https://github.com/fs1g17/raw-to-reel.git",
    "https://ai-up.gitlab.yandexcloud.net/ai-up/front.git",
    "https://ai-up.gitlab.yandexcloud.net/ai-up/back.git"
)

# Git-ignored env files that sync-env.ps1 copies from this PC to ~/code/<repo>/ on the VM.
# Paths are relative to each repo; a folder copies everything in it.
$LocalReposDir = Join-Path $HOME "Documents\GitHub"
$EnvFiles = @{
    "front"       = @(".env")
    "back"        = @(".env/local", ".vscode/launch.json")   # local only: prod secrets stay off the VM
    "raw-to-reel" = @(".env", ".env.local")
}
# A .vscode/launch.json is trimmed on the way: only these debug configurations are copied
# (back's others point at the prod database), and these env vars are added where missing.
$LaunchJsonKeep        = @("API")
$LaunchJsonEnvDefaults = @{
    "TRUSTED_PROXIES"  = "127.0.0.1/32,::1/128"   # required by back's API; local proxy only
    "LEGACY_JWT_UNTIL" = "2099-01-01T00:00:00Z"   # required by back's API (RFC 3339); far future for local dev
    "OAUTH_STATE_SECRET" = "local-dev-only-oauth-state-secret-not-used-in-prod"   # required; signs OAuth state locally
}
