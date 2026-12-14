# Plane Tasks

Your open [Plane](https://plane.so) work items in the Omarchy bar: see what is
in progress, open an item, or move it to In Progress or Done without opening
the board.

Plugin id: `rajshimpi.plane-tasks`

This is a community plugin. It is not made or endorsed by Plane.

## What it does

- **Bar:** an icon with a badge counting the items assigned to you that are in
  the *started* or *unstarted* state groups.
- **Panel:** tabs for In Progress, Todo, Backlog, Done, Cancelled and All.
  Each item shows its title, key, state, priority and due date. Open work is
  ordered by priority and due date, finished work newest first, 50 at a time.
- Click an item to open it in your browser.
- Buttons move an item to In Progress or Done, or reopen a finished one (to
  Todo). The first state of that group in the project is used.
- Once it is set up, the list is refreshed in the background every 5 minutes,
  whether the panel is open or closed, so the badge stays current. You can
  change the interval or turn the background refresh off (see
  [Settings](#settings)). The refresh button and `r` refresh at any time.
- The list is cached on disk, so the panel opens at once. Its age is shown in
  the panel header. If a refresh fails, the error is shown and the last list
  that worked stays, as long as the settings are the ones it was fetched with.
  After a change of token, account, API address or workspace nothing of the
  old list is shown, also when Plane cannot be reached.
- `Esc` closes the panel and `Tab` moves to the next bar panel. To bind a key:
  `omarchy-shell rajshimpi.plane-tasks toggle`

## Install

```bash
omarchy plugin add https://github.com/RajShimpi/omarchy-plane-tasks --enable
```

This puts the widget in the right section of the bar. Moving it is optional,
for example `omarchy bar move rajshimpi.plane-tasks --section left`.

The plugin then needs to be set up by hand: it shows nothing, and contacts
nothing, until the settings file below holds your workspace and API token.

## Setup

Create a personal access token in Plane, and find your workspace slug (the
first part of the path in your Plane address, as in
`https://app.plane.so/<slug>/`). Create the settings file so that only you can
read it, then edit it:

```bash
mkdir -p ~/.config/omarchy
(umask 077; touch ~/.config/omarchy/plane-tasks.json)
$EDITOR ~/.config/omarchy/plane-tasks.json
```

```json
{
  "workspace": "your-workspace-slug",
  "apiKey": "your-plane-api-token"
}
```

Press `r` in the panel.

## Settings

`~/.config/omarchy/plane-tasks.json`. The plugin reads this file and sets its
mode to `0600`; it never creates it or changes its contents. A settings file
that other users can read is not used: this happens when it is a link to such
a file (a link's target is never changed), and the error tells you to run
`chmod 600` on it. A settings file larger than 64 KiB is not read.

| Key | Default | Meaning |
| --- | --- | --- |
| `workspace` | none | Workspace slug. Required. |
| `apiKey` | none | Plane API token. Required. |
| `apiUrl` | `https://api.plane.so/api/v1` | API address. Change it for a self-hosted Plane. |
| `webUrl` | `https://app.plane.so` | Address used to open items. Change it with `apiUrl`. |
| `projects` | `[]` | Only these projects, by identifier (such as `WEB`) or id. Empty means all. |

If `apiKey` or `workspace` is empty or missing, the environment variables
`PLANE_TASKS_API_KEY` and `PLANE_TASKS_WORKSPACE` are used. The panel only
sees variables that are part of the desktop session's environment; an `export`
in a terminal affects command-line use only.

Both addresses must use `https://`. Plain `http://` is accepted only for
`localhost`, `127.0.0.1` and `::1`.

How often the list refreshes in the background is a widget setting, in
minutes (default 5). `0` turns the background refresh off: Plane is then only
asked when you open the panel (if the list is older than a minute) or press
the refresh button or `r`.

```bash
omarchy bar set rajshimpi.plane-tasks refreshMinutes 10 --json
omarchy bar set rajshimpi.plane-tasks refreshMinutes 0 --json    # no background refresh
```

A refresh that fails is not tried again before the next one is due.

## Remove

```bash
omarchy plugin remove rajshimpi.plane-tasks
```

To delete your settings (including the token), the cache and its lock file:

```bash
rm -f ~/.config/omarchy/plane-tasks.json ~/.cache/omarchy/plane-tasks.json ~/.cache/omarchy/plane-tasks.json.*
```

Revoke the token in Plane if you no longer need it.

## Dependencies

- A Plane account and API token (Plane Cloud, or a self-hosted instance that
  offers the same API)
- `python` (standard library only) for `scripts/plane-tasks`
- `xdg-utils` to open items in the browser

## Files and network

| Path | Use |
| --- | --- |
| `~/.config/omarchy/plane-tasks.json` | Read: your settings and token. Mode set to `0600`. |
| `~/.cache/omarchy/plane-tasks.json` | Written (`0600`, at most 2 MiB): your display name or email, the workspace slug and your work items. |
| `~/.cache/omarchy/plane-tasks.json.*.tmp` | Short-lived file (`0600`) used to replace the cache in one step. |
| `~/.cache/omarchy/plane-tasks.json.lock` | Empty file (`0600`) that lets only one refresh run at a time. |

Copies of the settings or the cache with the same name plus a suffix (such as
a `.bak`) are also set to `0600`. This happens when the shell starts the widget
and on every helper run. Links are not followed. The shared `omarchy` folders
keep their own permissions. No other files are read.

The cached list belongs to the settings it was fetched with: the API address
(scheme, host, port and path), the workspace, the web address, the project filter
and the token, and to the account the token belongs to. The token itself is
never written to the cache: it holds one digest of those settings, in which
the token only enters as the secret of a slow keyed hash (PBKDF2-HMAC-SHA256,
100000 rounds), and the id of the account. With other settings the helper gives no
cached list, the panel clears its items, counts and badge, and the next
refresh removes the old cache before it asks Plane, whether or not it then
succeeds. A cache written by version 1.1.1 or older is fetched again once.

The cache is replaced by writing a new file beside it and renaming that over
the old one; an existing file is never opened for writing. Nothing is written
when `~/.cache/omarchy` is a link or belongs to another user, and a cache or
lock file that is a link is not used. The panel does not read the cache file
itself: it asks the helper, which hands over a checked list of at most 2 MiB
and 2000 items.

The plugin talks only to `apiUrl`, sending the token in the `X-API-Key`
header, with certificate checking on. It reads your user, the projects, their
states and their work items (items not assigned to you are discarded on your
computer), and changes only an item's state when you press a button. Redirects
to another address are refused. The token is never put in a command line, the
cache, the log or an error message, and the text of Plane's error replies is
not shown: an error names the HTTP status and the request path only.

What Plane sends is checked before it is shown or stored: ids must be UUIDs,
titles and names are cut to a fixed length and stripped of control characters,
dates must be dates, and all text is shown as plain text.

Opening an item passes its web address to `xdg-open` and your browser. The
address is built from `webUrl`, the workspace slug and the item key, and is
only opened when it starts with `webUrl`. Moving an item passes the project,
item and state ids to the helper as arguments.

## Command line

The panel runs `scripts/plane-tasks`, which prints JSON:

```bash
scripts/plane-tasks list                 # ask Plane, write the cache, print the list
scripts/plane-tasks list --max-age 300   # reuse a list cached less than 300 s ago
scripts/plane-tasks list --quiet         # print {"ok": true} instead of the list
scripts/plane-tasks cached               # print the cached list without asking Plane
scripts/plane-tasks set-state <project-id> <item-id> <state-id>
scripts/plane-tasks secure               # only tighten file permissions
```

A failure prints `{"error": "..."}` and exits with status 1.

## Limits

- Every refresh reads all work items of the selected projects. On a large
  workspace, set `projects` and a longer refresh interval.
- A refresh reads at most 100 projects (more is an error asking you to set
  `projects`), 3000 work items per project, 20000 items of yours in all and
  16 MiB per reply, and keeps at most 2000 of your items in a list of at most
  2 MiB. When a limit cuts the list short, the panel says so.
- The helper limits its own running time, however it is started (the panel,
  a key or a script). Before doing anything else it sets an alarm, and when
  that goes off the kernel ends the run whatever it is doing: 100 seconds into
  a refresh, 40 into a move and 20 into any other command. Ten seconds earlier
  the helper stops by itself and prints an error. One step of a request
  (connecting, or waiting for the next bytes) may take 20 seconds.
- One refresh runs at a time, under a lock on `plane-tasks.json.lock`. The
  settings and the cache are read before the lock is taken; under it Plane is
  asked and the cache is replaced. Another refresh waits for the lock within
  its own time limit, and fails with an error if it cannot get it. The helper
  starts no other program, and the lock ends with the run that took it.
- A project the token cannot read (Plane answers 403 or 404 for it) is left
  out without an error. Any other failure, such as a rate limit, a server
  error or no network, fails the whole refresh instead of showing part of the
  list.

## License

MIT. See [LICENSE](LICENSE).
