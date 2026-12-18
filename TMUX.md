# tmux cheat sheet

`connect.cmd` drops you into a tmux **session** called `main`. A session holds **windows**, which are like
tabs, and a window can be split into **panes**. Everything keeps running when you disconnect, and
`connect.cmd` reattaches you.

Every shortcut starts with the **prefix** `Ctrl-b`: press `Ctrl` and `b` together, let go, then press the key.

## Your setup: two windows

One window for Claude and one for the servers is a good setup. Name them so the status bar shows
`0:claude 1:servers` instead of `0:bash 1:bash`.

| Keys | What it does |
|---|---|
| `Ctrl-b` `c` | new window |
| `Ctrl-b` `,` | rename the current window (type a name, Enter) |
| `Ctrl-b` `0` / `1` / `2` | jump to window 0, 1, 2 |
| `Ctrl-b` `n` / `p` | next / previous window |
| `Ctrl-b` `l` | last window you were in: quick toggle between Claude and the servers |
| `Ctrl-b` `w` | list all windows and pick one with the arrows |
| `Ctrl-b` `&` | close the current window (asks first) |

The mouse works too: click a window name in the bottom bar to switch to it.

## Alternative: side by side in one window (panes)

Useful on a wide screen: Claude on the left, server logs on the right.

| Keys | What it does |
|---|---|
| `Ctrl-b` `%` | split left / right |
| `Ctrl-b` `"` | split top / bottom |
| `Ctrl-b` arrow keys | move between panes (or click a pane) |
| `Ctrl-b` `z` | zoom the current pane to full screen and back. Handy on a small netbook screen. |
| `Ctrl-b` `x` | close the current pane (asks first) |
| `Ctrl-b` `Space` | cycle through pane layouts |

You can also drag the border between panes with the mouse to resize them.

## Scrolling and copying

- **Scroll:** the mouse wheel scrolls back through the output. Press `q` to return to the live view.
- **Keyboard scroll:** `Ctrl-b` `[`, then the arrow keys or PgUp/PgDn. Press `q` to finish.
- **Copy text to your PC:** hold `Shift` while you drag to select. Windows Terminal then copies it normally.
  Without `Shift`, the mouse selection goes to tmux, not your PC's clipboard.

## Sessions: leaving and coming back

| Keys / command | What it does |
|---|---|
| `Ctrl-b` `d` | detach: leave everything running and drop back to your PC |
| `connect.cmd` | reattach to `main` exactly where you left it |
| `tmux ls` | list sessions |

Detaching doesn't stop anything. The VM still stops itself after the idle timeout once you're
disconnected and nothing is busy. To stop it now, type `vm-stop`.

## One-command layout (optional)

Add this to `~/.bashrc` on the VM once:

```bash
cat >> ~/.bashrc <<'EOF'
# devlayout: window "claude" + window "servers" running front + back
devlayout() {
  tmux rename-window -t main:0 claude 2>/dev/null
  if ! tmux list-windows -t main -F '#W' | grep -qx servers; then
    tmux new-window -d -t main -n servers
    tmux send-keys -t main:servers 'cd ~/code/front && BACK_REPO=~/code/back npm run start:dev' Enter
  fi
  echo "servers starting in window 'servers' (Ctrl-b 1). Open http://localhost:3000/app"
}
EOF
source ~/.bashrc
```

After that, typing `devlayout` in the first window names it `claude`, opens a `servers` window, and starts
front + back in it. You stay in the Claude window. Run it again and it won't open a second servers window.

## If you get stuck

- **Keys don't seem to work:** you may be in scroll mode, so press `q`. Or you pressed the keys together
  instead of one after the other: `Ctrl-b`, release, then the key.
- **Everything looks squashed or odd after resizing the terminal:** press `Ctrl-b` `d`, then `connect.cmd` again.
- **Full list of shortcuts:** `Ctrl-b` `?` (press `q` to close).
