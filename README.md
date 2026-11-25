# Plane Tasks

Your open [Plane](https://plane.so) work items in the Omarchy bar: see what is
in progress, open an item, or move it to In Progress or Done without opening
the board.

Plugin id: `techspawn.plane-tasks`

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
- The list is refreshed every few minutes, with the refresh button, or with
  `r`. It is cached on disk, so the panel opens at once.
- `Esc` closes the panel and `Tab` moves to the next bar panel. To bind a key:
  `omarchy-shell techspawn.plane-tasks toggle`

## Install

```bash
omarchy plugin add https://github.com/RajShimpi/omarchy-plane-tasks
omarchy bar put techspawn.plane-tasks
```

You can also use **Install plugin** in the Omarchy menu with the repository URL.

Then set it up.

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
mode to `0600`; it never creates it or changes its contents.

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

How often the list refreshes is a widget setting (default 5 minutes):

```bash
omarchy bar set techspawn.plane-tasks refreshMinutes 10 --json
```

## Remove

```bash
omarchy plugin remove techspawn.plane-tasks
```

To delete your settings (including the token) and the cache:

```bash
rm -f ~/.config/omarchy/plane-tasks.json ~/.cache/omarchy/plane-tasks.json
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
| `~/.cache/omarchy/plane-tasks.json` | Written (`0600`): your display name or email, the workspace slug and your work items. |
| `~/.cache/omarchy/plane-tasks.json.*.tmp` | Short-lived file used to replace the cache safely. |

Copies of either file with the same name plus a suffix (such as a `.bak`) are
also set to `0600`. This happens when the shell starts the widget and on every
helper run. The shared `omarchy` folders keep their own permissions. No other
files are read.

The plugin talks only to `apiUrl`, sending the token in the `X-API-Key`
header. It reads your user, the projects, their states and their work items
(items not assigned to you are discarded on your computer), and changes only an
item's state when you press a button. Redirects to another address are refused.

Opening an item passes its web address, which contains the workspace slug and
item key, to `xdg-open` and your browser. Moving an item passes the project,
item and state ids to the helper as arguments.

## Command line

The panel runs `scripts/plane-tasks`, which prints JSON:

```bash
scripts/plane-tasks list
scripts/plane-tasks set-state <project-id> <item-id> <state-id>
scripts/plane-tasks secure       # only tighten file permissions
```

## Limits

- Every refresh reads all work items of the selected projects (up to 3000 per
  project). On a large workspace, set `projects` and a longer refresh interval.
- A project the token cannot read is left out without an error.

## License

MIT. See [LICENSE](LICENSE).
