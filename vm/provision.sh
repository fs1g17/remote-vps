#!/usr/bin/env bash
# Startup script for the Claude VM. Google runs it as root on EVERY boot.
#  - Helpers (user setup, idle shutdown, PATH) are rewritten each boot: cheap.
#  - The heavy toolchain install runs once per PROVISION_VERSION.
#    Bump PROVISION_VERSION to force a reinstall on the next boot.
set -euo pipefail

PROVISION_VERSION=2
STATE_DIR=/var/lib/claude-vm
READY="$STATE_DIR/ready"
MARKER="$STATE_DIR/provisioned-v$PROVISION_VERSION"
NODE_MAJOR=24
# Static ffmpeg build (BtbN). Ubuntu's own ffmpeg is 6.x; raw-to-reel needs 7+ with zscale.
# BtbN only publishes recent release branches; if this one is gone the newest release build is used.
FFMPEG_BRANCH=8.1
SWAP_GB=4

log() { echo "[claude-vm] $*"; }
mkdir -p "$STATE_DIR"

install_helpers() {
  # --- Per-user setup, run by connect.ps1 on every connect (idempotent) ---
  cat > /usr/local/bin/claude-vm-user-setup <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [ ! -f /var/lib/claude-vm/ready ]; then
  echo "Waiting for the VM's first-boot setup to finish (a few minutes on a new VM)..."
  for _ in $(seq 1 180); do [ -f /var/lib/claude-vm/ready ] && break; sleep 5; done
  if [ ! -f /var/lib/claude-vm/ready ]; then
    echo "Setup still not finished. Check: sudo journalctl -u google-startup-scripts -e"
    exit 1
  fi
fi
export PATH="$HOME/.local/bin:$PATH"
if ! command -v claude >/dev/null 2>&1; then
  echo "Installing Claude Code for $USER..."
  curl -fsSL https://claude.ai/install.sh | bash
fi
if getent group docker >/dev/null && ! id -nG "$USER" | grep -qw docker; then
  sudo gpasswd -a "$USER" docker >/dev/null && echo "Added you to the docker group (takes effect next login)." || true
fi
if [ ! -f "$HOME/.tmux.conf" ]; then
  cat > "$HOME/.tmux.conf" <<'TMUX'
set -g mouse on
set -g history-limit 50000
set -g default-terminal "tmux-256color"
set -sg escape-time 10
TMUX
fi
missing=0
for url in $(curl -fs -H 'Metadata-Flavor: Google' \
    http://metadata.google.internal/computeMetadata/v1/instance/attributes/repos || true); do
  name=$(basename "$url" .git)
  [ -d "$HOME/code/$name/.git" ] || missing=$((missing + 1))
done
if [ "$missing" -gt 0 ]; then
  echo "$missing repo(s) not cloned yet. After signing in (gh auth login / glab auth login), run: clone-repos"
fi
EOF
  chmod 755 /usr/local/bin/claude-vm-user-setup

  # --- Clone the repos listed in config.ps1 ($Repos) into ~/code ---
  cat > /usr/local/bin/clone-repos <<'EOF'
#!/usr/bin/env bash
# Clones every repo in the VM's "repos" metadata (from config.ps1) into ~/code/<name>.
# Already-cloned repos are left alone. Never prompts: sign in with gh / glab first.
set -u
export GIT_TERMINAL_PROMPT=0
repos=$(curl -fs -H 'Metadata-Flavor: Google' \
  http://metadata.google.internal/computeMetadata/v1/instance/attributes/repos || true)
[ -n "$repos" ] || { echo "No repos configured (\$Repos in config.ps1, then run setup-cloud.ps1)."; exit 0; }
mkdir -p "$HOME/code"
failed=0
for url in $repos; do
  name=$(basename "$url" .git)
  dest="$HOME/code/$name"
  if [ -d "$dest/.git" ]; then echo "ok      $name (already cloned)"; continue; fi
  if git clone --quiet "$url" "$dest"; then
    echo "cloned  $name"
  else
    failed=1
    host=$(echo "$url" | sed -E 's#https?://([^/]+)/.*#\1#')
    case "$host" in
      github.com) hint="gh auth login" ;;
      *) hint="glab auth login --hostname $host" ;;
    esac
    echo "FAILED  $name  -> sign in with: $hint   (then run clone-repos again)"
  fi
done
exit $failed
EOF
  chmod 755 /usr/local/bin/clone-repos

  # --- vm-stop: power off right now, from inside the VM ---
  cat > /usr/local/bin/vm-stop <<'EOF'
#!/bin/sh
echo "Stopping the VM. Files, logins and repos are kept; only the disk is billed while it's stopped."
echo "(If it was started big, the next connect.cmd puts it back to the default size.)"
sleep 2
sudo systemctl poweroff
EOF
  chmod 755 /usr/local/bin/vm-stop

  # --- Idle shutdown: power off after N minutes with no SSH and low load ---
  cat > /usr/local/bin/claude-vm-idle-check <<'EOF'
#!/usr/bin/env bash
set -u
STATE=/run/claude-vm/last-active
mkdir -p /run/claude-vm
now=$(date +%s)
[ -f "$STATE" ] || echo "$now" > "$STATE"

idle_min=$(curl -fs -H 'Metadata-Flavor: Google' \
  http://metadata.google.internal/computeMetadata/v1/instance/attributes/idle-shutdown-minutes || echo 60)
case "$idle_min" in ''|*[!0-9]*) idle_min=60 ;; esac
[ "$idle_min" -eq 0 ] && exit 0   # 0 disables idle shutdown

active=0
# Any SSH connection (IAP tunnels end up on port 22) counts as activity.
if ss -Htn state established '( sport = :22 )' | grep -q .; then active=1; fi
# So does real work (builds, tests) running with nobody connected.
load5=$(awk '{print $2}' /proc/loadavg)
if awk -v l="$load5" 'BEGIN { exit !(l > 0.5) }'; then active=1; fi

if [ "$active" -eq 1 ]; then echo "$now" > "$STATE"; exit 0; fi
last=$(cat "$STATE")
if (( now - last >= idle_min * 60 )); then
  logger -t claude-vm "Idle for ${idle_min} minutes, shutting down"
  /sbin/shutdown -h now
fi
EOF
  chmod 755 /usr/local/bin/claude-vm-idle-check

  cat > /etc/systemd/system/claude-vm-idle.service <<'EOF'
[Unit]
Description=Stop the Claude VM when idle

[Service]
Type=oneshot
ExecStart=/usr/local/bin/claude-vm-idle-check
EOF
  cat > /etc/systemd/system/claude-vm-idle.timer <<'EOF'
[Unit]
Description=Check every 5 minutes whether the Claude VM is idle

[Timer]
OnBootSec=15min
OnUnitActiveSec=5min

[Install]
WantedBy=timers.target
EOF
  # Drop SSH sessions whose client has gone (laptop closed, Wi-Fi died). Through the IAP
  # tunnel the server is often not told, and the dead session would block idle shutdown
  # for about 2 hours (TCP keepalive). With this it is dropped after ~3 minutes.
  cat > /etc/ssh/sshd_config.d/10-claude-vm.conf <<'EOF'
ClientAliveInterval 60
ClientAliveCountMax 3
EOF
  systemctl reload ssh 2>/dev/null || true

  # Fresh idle clock every boot (/run is wiped on reboot anyway).
  mkdir -p /run/claude-vm && date +%s > /run/claude-vm/last-active
  systemctl daemon-reload
  systemctl enable --now claude-vm-idle.timer

  # --- PATH for login shells (tmux panes are login shells) ---
  cat > /etc/profile.d/claude-vm.sh <<'EOF'
export PATH="$HOME/.local/bin:/usr/local/go/bin:$HOME/go/bin:$PATH"
EOF
}

install_toolchain() {
  export DEBIAN_FRONTEND=noninteractive
  # First boot races unattended-upgrades for the apt lock; wait for it instead of failing.
  local apt="apt-get -o DPkg::Lock::Timeout=900 -y"

  log "Installing base packages"
  $apt update
  $apt install ca-certificates curl gnupg git tmux jq ripgrep unzip zip htop xz-utils \
    build-essential pkg-config python3 python3-venv python3-pip python3-dev \
    docker.io docker-compose-v2 docker-buildx postgresql-client

  log "Installing headless Chrome libraries (Remotion / HyperFrames rendering)"
  $apt install libnss3 libdbus-1-3 libatk1.0-0t64 libatk-bridge2.0-0t64 libcups2t64 \
    libgbm1 libasound2t64 libxrandr2 libxkbcommon0 libxfixes3 libxcomposite1 \
    libxdamage1 libpango-1.0-0 libcairo2 fonts-noto-color-emoji

  if [ ! -f /swapfile ]; then
    log "Adding ${SWAP_GB} GB swap"
    fallocate -l "${SWAP_GB}G" /swapfile
    chmod 600 /swapfile
    mkswap /swapfile
    echo '/swapfile none swap sw 0 0' >> /etc/fstab
  fi
  swapon /swapfile 2>/dev/null || true

  # Old "docker-compose" command name (back's Taskfile uses it) -> Compose v2.
  printf '#!/bin/sh\nexec docker compose "$@"\n' > /usr/local/bin/docker-compose
  chmod 755 /usr/local/bin/docker-compose

  install -d -m 0755 /etc/apt/keyrings

  log "Adding GitHub CLI and NodeSource repositories"
  curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
    -o /etc/apt/keyrings/githubcli-archive-keyring.gpg
  chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
    > /etc/apt/sources.list.d/github-cli.list

  curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key \
    | gpg --dearmor --yes -o /etc/apt/keyrings/nodesource.gpg
  echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_${NODE_MAJOR}.x nodistro main" \
    > /etc/apt/sources.list.d/nodesource.list

  $apt update
  $apt install gh nodejs

  log "Installing Go (latest stable)"
  local go_version
  go_version=$(curl -fsSL 'https://go.dev/dl/?mode=json' | jq -r '.[0].version')
  curl -fsSL "https://go.dev/dl/${go_version}.linux-amd64.tar.gz" -o /tmp/go.tgz
  rm -rf /usr/local/go
  tar -C /usr/local -xzf /tmp/go.tgz
  rm -f /tmp/go.tgz

  log "Installing uv (Python package/project manager)"
  curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR=/usr/local/bin UV_NO_MODIFY_PATH=1 sh

  log "Installing go-task (Taskfile runner)"
  sh -c "$(curl -fsSL https://taskfile.dev/install.sh)" -- -d -b /usr/local/bin

  log "Installing glab (GitLab CLI)"
  local glab_url
  glab_url=$(curl -fsSL 'https://gitlab.com/api/v4/projects/gitlab-org%2Fcli/releases?per_page=1' \
    | jq -r '.[0].assets.links[] | select(.name | test("linux_amd64\\.deb$")) | .direct_asset_url')
  curl -fsSL "$glab_url" -o /tmp/glab.deb
  $apt install /tmp/glab.deb
  rm -f /tmp/glab.deb

  log "Installing static ffmpeg"
  local assets ff_url
  assets=$(curl -fsSL https://api.github.com/repos/BtbN/FFmpeg-Builds/releases/latest \
    | jq -r '.assets[].browser_download_url')
  ff_url=$(echo "$assets" | grep -E "/ffmpeg-n[0-9.]+-.*-linux64-gpl-${FFMPEG_BRANCH}\.tar\.xz$" | head -1 || true)
  if [ -z "$ff_url" ]; then
    ff_url=$(echo "$assets" | grep -E '/ffmpeg-n[0-9.]+-.*-linux64-gpl-[0-9.]+\.tar\.xz$' | sort -V | tail -1)
    log "ffmpeg $FFMPEG_BRANCH not published any more, using $(basename "$ff_url")"
  fi
  curl -fsSL "$ff_url" -o /tmp/ffmpeg.tar.xz
  rm -rf /opt/ffmpeg && mkdir -p /opt/ffmpeg
  tar -C /opt/ffmpeg --strip-components=1 -xJf /tmp/ffmpeg.tar.xz
  rm -f /tmp/ffmpeg.tar.xz
  ln -sf /opt/ffmpeg/bin/ffmpeg /usr/local/bin/ffmpeg
  ln -sf /opt/ffmpeg/bin/ffprobe /usr/local/bin/ffprobe

  if ! command -v gcloud >/dev/null 2>&1; then
    log "Installing Google Cloud CLI"
    snap install google-cloud-cli --classic
  fi

  systemctl enable --now docker
}

install_helpers

if [ -f "$MARKER" ]; then
  log "Toolchain v$PROVISION_VERSION already installed"
else
  rm -f "$READY"
  install_toolchain
  touch "$MARKER"
  log "Toolchain v$PROVISION_VERSION installed"
fi
touch "$READY"
