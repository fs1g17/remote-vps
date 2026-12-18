# Running front + back on the VM

## 1. Connect (on your PC)

Double-click `connect.cmd`, or:

```powershell
.\connect.cmd
```

## 2. Start the servers (on the VM, in tmux)

Open a new tmux window with `Ctrl-b` then `c`, then run:

```bash
cd ~/code/front && BACK_REPO=~/code/back npm run start:dev
```

This starts Postgres, runs the migrations, and starts the API and the front.

## 3. Open it (on your PC)

<http://localhost:3000/app>

## Moving around tmux

| Keys | What it does |
|---|---|
| `Ctrl-b` `c` | new window |
| `Ctrl-b` `n` | next window |
| `Ctrl-b` `0` | first window (Claude) |
| `Ctrl-b` `d` | detach: everything keeps running; `connect.cmd` brings you back |

## Stopping

1. **Servers:** `Ctrl+C` in the servers window, then:
   ```bash
   npm run stop:dev
   ```
2. **VM:** type `vm-stop` on the VM, or run `stop.cmd` on your PC.

## Optional shortcut

Run this once on the VM:

```bash
echo "alias devup='cd ~/code/front && BACK_REPO=~/code/back npm run start:dev'" >> ~/.bashrc
```

Then typing `devup` in a new tmux window starts both servers.

## If the start script quits silently

The VM's copy of `front/scripts/start-dev.sh` has a two-line Linux fix that isn't committed to the front repo.
If the change is lost (a reset, a pull or a branch switch), the script stops right after "Starting PostgreSQL".
Check with:

```bash
cd ~/code/front && git diff scripts/start-dev.sh
```

The fix: in `spin_start`, `((i++))` becomes `i=$((i + 1))`, and in `spin_stop`,
`kill "$SPIN_PID" 2>/dev/null` becomes `kill "$SPIN_PID" 2>/dev/null || true`.
Committing it to front makes it permanent.
