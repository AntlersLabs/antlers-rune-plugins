# Antlers Labs Rune Plugins

A small suite of Luau plugins for [OpenCode (Rune)](https://opencode.ai):

| Plugin | Version | Contract | What it does |
|---|---|---|---|
| **Antlers Labs Git Cockpit** | 0.2.0 | 1.5 | Branch and change count in the titlebar, a side panel with staged/changed/untracked files, commit box, Stage all / Commit / Push / Pull, and recent commits |
| **Antlers Labs Secrets Guard** | 0.1.0 | 1.5 | Pre-commit scan of staged files for high-confidence credentials, grouped findings, and a click to the exact line. Values are never shown |
| **Antlers Labs Antler Duck** | 0.1.0 | 1.0 | Rubber-duck debugging: explain the bug to an antlered duck, answer its next question, keep notes per session, and count your quacks |

All three are local-first: Git Cockpit and Secrets Guard run `git` on the machine
with the session's folder; Antler Duck is pure UI and notes.

## Requirements

- OpenCode Rune 1.x. Git Cockpit and Secrets Guard use contract 1.5; Antler Duck
  uses contract 1.0. Any 1.x host runs Duck; a host older than 1.5 loads the other
  two with a warning and falls back on newer tokens.
- `git` on `PATH` for Git Cockpit and Secrets Guard.
- The plugins run **locally**; a session on an SSH/WSL server shows an explanation
  instead of running git against a folder that is not here.

## Install

### Linux / macOS

```sh
git clone https://github.com/AntlersLabs/antlers-rune-plugins.git
cd antlers-rune-plugins
./install.sh
```

If Rune has never run on the machine, start it once first so its profile folder
exists, or pass the channel explicitly:

```sh
./install.sh --channel dev      # the default dev build, rune-opencode
./install.sh --channel stable   # rune-opencode.stable
./install.sh --channel beta     # rune-opencode.beta
```

Preview without copying: `./install.sh --dry-run`. Install somewhere else:
`./install.sh --dest /path/to/rune-opencode`.

### Windows

```powershell
git clone https://github.com/AntlersLabs/antlers-rune-plugins.git
cd antlers-rune-plugins
pwsh ./install.ps1
```

`powershell -File ./install.ps1` works too. `-Channel stable` and `-Dest` work
the same way.

### From a zip

```sh
./package.sh                      # dist/antlers-rune-plugins-<version>.zip
```

Copy that zip to the other machine, unzip it, and run `./install.sh` (or
`pwsh ./install.ps1`). This needs no git and no network on the target.

### Manual install

Copy `plugins/git`, `plugins/secrets` and `plugins/duck` into Rune's user
plugins folder:

| OS | Folder (dev build) |
|---|---|
| Linux | `${XDG_DATA_HOME:-~/.local/share}/rune-opencode/plugins` |
| macOS | `~/Library/Application Support/rune-opencode/plugins` |
| Windows | `%APPDATA%\rune-opencode\plugins` |

Stable and beta builds use `rune-opencode.stable` and `rune-opencode.beta`.
The folder is `<profile>/plugins/<plugin-id>`, so the result looks like:

```
rune-opencode/plugins/git/plugin.toml
rune-opencode/plugins/secrets/plugin.toml
rune-opencode/plugins/duck/plugin.toml
```

## First launch and trust

Plugins in `<profile>/plugins` are outside the app, so Rune asks once:

> Enable plugin "Antlers Labs Git Cockpit"?

Click **Enable** for each. The approval is tied to the plugin files' SHA-256; an
update changes the hash, so Rune asks again after you install a new version.
That prompt is the security boundary: these plugins can read files and run
programs. Only install code you trust.

To skip the prompt entirely, launch Rune with the repository's plugin folder:

```sh
opencode-rune --plugin-dir "$PWD/plugins" --plugin-hot
```

`--plugin-dir` plugins run without asking, and `--plugin-hot` reloads edits live.
The catch is that every launch needs the flag, so the installer is better for
daily use.

## Update

```sh
cd antlers-rune-plugins
git pull
./install.sh
```

Restart Rune and approve the changed plugins again. The app keeps each plugin's
settings, notes and quack count in its database across updates.

## Uninstall

Remove the three folders from `<profile>/plugins` and restart Rune. The app may
keep a plugin's stored values; they are harmless and are reused if you install
it again.

## Usage

- **Git Cockpit** — the branch pill at the titlebar's end; click it to toggle the
  panel. Command palette: **Git Cockpit: Show changes**, **Git Cockpit: Refresh**.
- **Secrets Guard** — + menu → **Secrets Guard**, or **Secrets Guard: Scan staged
  files** from the palette. It scans the staged files in the session's folder.
- **Antler Duck** — + menu → **Antler Duck**, or **Antler Duck: Explain a bug**.
  Type the bug, press **Quack** for the next question, **Start over** to clear
  the session's note.

## Development

The canonical copies are in this repository's `plugins/`. For a live loop:

```sh
opencode-rune --plugin-dir "$PWD/plugins" --plugin-hot
```

or copy the folders into `<profile>/plugins` and edit them in place. The plugin
host reloads a saved file when `--plugin-hot` is on; without it, restart Rune.

## License

MIT © 2026 Antlers Labs. See [LICENSE](LICENSE).
