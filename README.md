# remote-vps: a Claude Code VM you can reach from anywhere

A Google Cloud VM for coding with Claude from any machine, including a weak netbook.
You start it, SSH in, and Claude runs inside tmux. Dev servers run on the VM, and you
view them in your local browser through forwarded ports. Stop it when you are done.

- **Nothing is lost when it stops.** The 50 GB disk keeps tools, logins (Claude, GitHub, GitLab, Google) and repos.
- **No port open to the internet.** SSH and the forwarded ports go through Google's IAP tunnel, which only your Google account can use.
- **Dropped Wi-Fi doesn't kill Claude.** Reconnect and you are back in the same tmux session.
- **Forgot to stop it?** It powers itself off after 60 minutes with no SSH connection and no load.

**Installed:**
- Claude Code, git, gh, glab, tmux
- Go, Node 24, Python 3.12 with uv
- Docker with Compose (and a `docker-compose` alias), go-task, psql
- ffmpeg 8.1 (static, with zscale), the libraries headless Chrome needs, and 4 GB swap

## Cost (europe-west1, roughly)

| | |
|---|---|
| Running, e2-standard-2 | about $0.075/hour |
| Running, e2-standard-4 | about $0.15/hour |
| Stopped | disk only: about $5.50/month for 50 GB |
| Network | small; outbound data is billed per GB |

## One-time setup

1. **Install the Google Cloud CLI** on each Windows machine you connect from:
   <https://cloud.google.com/sdk/docs/install>. Then sign in and, optionally, speed up the tunnel:
   ```powershell
   gcloud auth login
   ```
   ```powershell
   & "$(gcloud info --format='value(basic.python_location)')" -m pip install numpy
   ```
2. **Create the project** in the Google Cloud console and **link a billing account** to it.
3. **Edit `config.ps1`**: set `$ProjectId`. Optionally change the region, the forwarded ports and the repo list.
4. **Create the cloud side** (once, from any machine):
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\setup-cloud.ps1
   ```
5. **Set up each client** (netbook, desktop):
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\setup-client.ps1
   ```
6. **Recommended: set a budget alert.** Console > Billing > Budgets & alerts, for example $20/month.

## First connection: sign in and clone

Inside the VM (`connect.cmd`; you land in tmux):

```bash
claude                      # prints a URL: open it on any device, paste the code back
gh auth login               # GitHub.com > HTTPS > yes to "authenticate Git" > login with browser
glab auth login --hostname ai-up.gitlab.yandexcloud.net   # token; yes to using it for Git over HTTPS
gcloud auth login --no-launch-browser
git config --global user.name  "Your Name"
git config --global user.email "you@example.com"
clone-repos                 # clones $Repos from config.ps1 into ~/code
```

Then, back on the PC that has the repos and their `.env` files, copy the git-ignored env files across:

```powershell
.\sync-env.cmd
```

Everything is stored on the VM's disk and survives stops.

## Daily use

- **Connect:** double-click `connect.cmd`. It starts the VM if it's stopped, waits for SSH, forwards the
  ports in `$ForwardPorts` and attaches to tmux.
- **Detach and keep Claude running:** `Ctrl-b` then `d`. You'll be asked whether to stop the VM.
- **Stop:** `stop.cmd`.
- **Plain SSH:** `ssh claude-vm` also works, including VS Code Remote-SSH for breakpoint debugging. It only works while the VM is running.
- **From your phone:** the Google Cloud app can start and stop the VM.

## Viewing dev servers

Whatever runs on the VM on a forwarded port shows up on your machine at the same port:

| Project | Run on the VM | Open locally |
|---|---|---|
| front (+ back) | back: `task up` (Postgres + migrations), then the API; front: `npm run dev` | <http://localhost:3000/app> |
| raw-to-reel | `npm run dev` | <http://localhost:3210> (web), <http://localhost:3211> (Remotion Studio) |

- The front's Next.js server calls the backend inside the VM (`BACKEND_BASE_URL=http://127.0.0.1:8080/api`).
  Only port 3000 needs forwarding. To use the deployed backend instead, set `BACKEND_BASE_URL=https://ai-up.ru/api`
  and restart `npm run dev`.
- Remotion Studio's preview plays in your local browser, so heavy compositions depend on your laptop's CPU.
  Final renders run on the VM. For raw-to-reel rendering, a bigger machine helps (see below).
- To forward an extra port once: `ssh -N -L 8080:localhost:8080 claude-vm` in a second terminal.
- If a local port is already taken, ssh prints a warning and the rest still works.

## Changing things

- **Toolchain** (`vm/provision.sh`): it runs on every boot. To reinstall tools after editing it,
  bump `PROVISION_VERSION`, run `setup-cloud.ps1` again, then stop and connect.
- **Idle timeout, repo list:** edit `config.ps1` and re-run `setup-cloud.ps1`. Takes effect without a reboot.
  An idle timeout of `0` turns idle shutdown off.
- **Forwarded ports:** edit `$ForwardPorts` in `config.ps1`; used on the next connect.
- **Disk size:** raise `$DiskSizeGb` and re-run `setup-cloud.ps1` (it grows on the next boot). Disks can't shrink.
- **Bigger machine** (e.g. for raw-to-reel renders): stop the VM, then run:
  ```powershell
  gcloud compute instances set-machine-type claude-vm --machine-type=e2-standard-4 --zone=<zone> --project=<project>
  ```
  Also update `config.ps1`.
- **Zone out of capacity** (start fails with a resources error): wait a few minutes, or move the VM with
  `.\move-zone.ps1 -NewZone europe-west1-c`. The disk is copied across via a snapshot.

## What counts as "idle"

The VM is idle when it has no SSH connection and its 5-minute load average is at most 0.5. A connected
terminal keeps it alive. A detached tmux session with Claude just waiting does not, so it stops after the timeout.
If a connection dies without closing cleanly (lid shut, Wi-Fi gone), the VM drops it after about 3 minutes.

## Security notes

- The VM has no Google service account, so it has no cloud permissions of its own.
  `gcloud` inside it uses only what you sign in with.
- Your logins and the copied `.env` files sit on the VM's disk. Anyone who can SSH in (only
  your Google account) can read them. `sync-env` copies back's local env files only; prod env files stay off the VM.
- Docker publishes ports like Postgres's 5432 on all interfaces. That's fine here: the firewall only admits SSH from IAP.
- The boot disk is set not to auto-delete, so deleting the VM by accident keeps your data.

## Tear down

```powershell
gcloud projects delete <project>
```

Or delete the VM and then its disk (`claude-vm`) in the console.
