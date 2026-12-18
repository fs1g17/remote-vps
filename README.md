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

## Cost (europe-west1)

| | |
|---|---|
| Running, default (e2-standard-8) | $0.295/hour |
| Running, big (n2d-standard-8) | $0.372/hour |
| Stopped | disk only: $5/month for 50 GB |
| Network | small; outbound data is billed per GB |

Other sizes are listed under [VM sizes](#vm-sizes).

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
- **Connect big** (renders, heavy builds): `connect-big.cmd`. See [VM sizes](#vm-sizes).
- **Detach and keep Claude running:** `Ctrl-b` then `d`. You'll be asked whether to stop the VM.
- **Stop:** see [Stopping](#stopping).
- **Plain SSH:** `ssh claude-vm` also works, including VS Code Remote-SSH for breakpoint debugging. It only works while the VM is running.
- **From your phone:** the Google Cloud app can start and stop the VM.

## Viewing dev servers

Whatever runs on the VM on a forwarded port shows up on your machine at the same port:

| Project | Run on the VM | Open locally |
|---|---|---|
| front + back | once: `go install github.com/pressly/goose/v3/cmd/goose@latest` and `npm ci` in `~/code/front`; then in `~/code/front`: `BACK_REPO=~/code/back npm run start:dev` (Postgres, migrations, API, front) | <http://localhost:3000/app> |
| raw-to-reel | `npm run dev` | <http://localhost:3210> (web), <http://localhost:3211> (Remotion Studio) |

- The front's Next.js server calls the backend inside the VM (`BACKEND_BASE_URL=http://127.0.0.1:8080/api`).
  Only port 3000 needs forwarding. To use the deployed backend instead, set `BACKEND_BASE_URL=https://ai-up.ru/api`
  and restart `npm run dev`.
- Remotion Studio's preview plays in your local browser, so heavy compositions depend on your laptop's CPU.
  Final renders run on the VM. For raw-to-reel rendering, use `connect-big.cmd`.
- To forward an extra port once: `ssh -N -L 8080:localhost:8080 claude-vm` in a second terminal.
- If a local port is already taken, ssh prints a warning and the rest still works.

## Stopping

| How | When it stops |
|---|---|
| Type `vm-stop` inside the VM | immediately |
| Detach (`Ctrl-b` `d`) and answer `y` | immediately |
| `stop.cmd` on your PC | immediately (also puts a big VM back to the default size) |
| Just close the terminal or lose Wi-Fi | after the idle timeout: about 60-70 minutes |

Closing the terminal does **not** stop the VM within 3 minutes. The 3 minutes is how long the VM takes to
notice a dead connection. After that, the idle clock starts, and the VM powers off once it has had no
connection and no load for `$IdleShutdownMinutes` (default 60). It checks every 5 minutes. Lower
`$IdleShutdownMinutes` (for example to 20) if you often walk away without stopping it.

## VM sizes

Prices are on-demand for europe-west1, from Google's billing catalog (December 2026). The disk adds about $0.007/hour.

| Machine | vCPU / RAM | $/hour | 60 h/month | Good for |
|---|---|---|---|---|
| e2-standard-2 | 2 / 8 GB | $0.074 | $4.40 | one project, light work |
| e2-standard-4 | 4 / 16 GB | $0.147 | $8.80 | Claude + subagents, front + back + Postgres, tests in parallel |
| e2-highmem-4 | 4 / 32 GB | $0.199 | $11.90 | when RAM is the limit |
| n2d-standard-4 | 4 / 16 GB | $0.186 | $11.20 | faster cores than E2 |
| **e2-standard-8** *(default)* | 8 / 32 GB | $0.295 | $17.70 | everything above with room to spare, including renders; cheap 8 cores, slower ones |
| n2d-custom-8-16384 | 8 / 16 GB | $0.322 | $19.30 | custom size: faster cores, less RAM |
| **n2d-standard-8** *(big)* | 8 / 32 GB | $0.372 | $22.30 | raw-to-reel renders, heavy builds |

- Claude and its subagents are light: one `claude` process, mostly waiting on the API. What uses CPU and
  RAM is what Claude runs: dev servers, builds, tests, Docker, headless Chrome.
- E2 cores are the slowest per core. N2D (AMD) cores are faster, so builds and renders finish sooner.
- Any CPU/RAM mix works as a custom size: `<family>-custom-<vCPUs>-<RAM in MB>`, for example
  `e2-custom-8-16384`. Custom sizes cost about 5% more per core and per GB.
- **Not C3D, C4 or C4D** without extra work. They're fast and similar in price, but C3D needs a gVNIC network
  card and C4/C4D need Hyperdisk storage, which this VM wasn't created with. Switching would mean
  recreating the VM around its disk.

**How to change the size**

| What | How |
|---|---|
| Big for one session | `connect-big.cmd` (or `connect.cmd -Big`). `stop.cmd` or the next plain `connect.cmd` puts it back. |
| Any size for one session | `connect.cmd -Size e2-highmem-4` |
| Change the default | set `$MachineType` in `config.ps1`; the next connect applies it |
| Change what "big" means | set `$BigMachineType` in `config.ps1` |

The size can only change while the VM is stopped. If it's running, connect tells you to stop it first.
Your disk, logins and repos are the same at every size.

## Changing things

- **Toolchain** (`vm/provision.sh`): it runs on every boot. To reinstall tools after editing it,
  bump `PROVISION_VERSION`, run `setup-cloud.ps1` again, then stop and connect.
- **Idle timeout, repo list:** edit `config.ps1` and re-run `setup-cloud.ps1`. Takes effect without a reboot.
  An idle timeout of `0` turns idle shutdown off.
- **Forwarded ports:** edit `$ForwardPorts` in `config.ps1`; used on the next connect.
- **Disk size:** raise `$DiskSizeGb` and re-run `setup-cloud.ps1` (it grows on the next boot). Disks can't shrink.
- **Machine size:** see [VM sizes](#vm-sizes).
- **Zone out of capacity** (start fails with a resources error): wait a few minutes, or move the VM with
  `.\move-zone.ps1 -NewZone europe-west1-c`. The disk is copied across via a snapshot.

## What counts as "idle"

The VM is idle when it has no SSH connection and its 5-minute load average is at most 0.5. A connected
terminal keeps it alive. A detached tmux session with Claude just waiting does not, so it stops after the timeout.
If a connection dies without closing cleanly (lid shut, Wi-Fi gone), the VM drops it after about 3 minutes.
A long render with nobody connected keeps it alive through the load check.

## Security notes

- The VM has no Google service account, so it has no cloud permissions of its own.
  `gcloud` inside it uses only what you sign in with.
- Your logins and the copied `.env` files sit on the VM's disk. Anyone who can SSH in (only
  your Google account) can read them. `sync-env` copies back's local env files only; prod env files stay off the VM.
  back's `.vscode/launch.json` is copied with only its `API` configuration (the others point at the prod
  database), and `TRUSTED_PROXIES` is added to it, because front's `start:dev` reads the backend's env from there.
- Docker publishes ports like Postgres's 5432 on all interfaces. That's fine here: the firewall only admits SSH from IAP.
- The boot disk is set not to auto-delete, so deleting the VM by accident keeps your data.

## Tear down

```powershell
gcloud projects delete <project>
```

Or delete the VM and then its disk (`claude-vm`) in the console.
