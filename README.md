# Tidy My Downloads — macOS

Sorts a cluttered Downloads folder into `Category/yyyy-MM/` folders, and lists
old clutter without touching it. Written in zsh, no dependencies, nothing to
install. A macOS port of a Windows PowerShell tool of the same name.

It is built for someone non-technical who was handed a zip file. Every
destructive-sounding thing it could do, it doesn't.

```
Downloads/
├── Photos/
│   ├── 2026-03/
│   ├── 2026-04/
│   └── _All Photos.savedSearch      ← every month at once, always current
├── Documents/
│   └── 2026-01/
├── Apps & Installers/
├── Where are my files.html          ← searchable report of what moved where
└── (anything newer than your chosen age, still sitting right where it was)
```

## Quick start

Double-click **Tidy My Downloads**. It previews, then asks. Say no and nothing
happens. `READ ME FIRST.txt` is the copy written for the end user — that is the
one to ship, not this file.

Changed your mind after the fact? **Put Everything Back**. It works after a
reboot, and after the weekly run.

## What it will never do

- **Delete anything.** There is no purge switch and there never will be. The
  old-clutter list is a list; acting on it is the user's job.
- **Touch anything newer than the chosen age.** The wizard asks, and suggests
  30 days.
- **Move a real folder.** Packages like `.app` and `.rtfd` are folders
  underneath but one item to the person looking at them, so those move.
  Ordinary folders, and whole photo/music/video libraries, never do.
- **Move anything out of Downloads.** Everything stays inside it.
- **Read the inside of a file.** No hashing, no content sniffing — which is
  exactly what stops iCloud pulling down gigabytes of "optimised" files.

## The wizard

| Step | Asks |
|------|------|
| 1 | How many days old before something moves. Plain number, default 30 |
| 2 | Preview for that answer. Nothing has moved yet |
| 3 | Tidy now? Saying no offers another go at step 1 with a different number |
| 4 | Repeat weekly? Uses the same number of days |
| 5 | Add a Finder right-click Quick Action? |

Steps 1–3 are a loop, so you can try 90, look, try 30, look, and only then
commit. Every step defaults to no.

## Layout

| File | Role |
|------|------|
| `Tidy My Downloads.command` | Double-click launcher → setup |
| `Put Everything Back.command` | Double-click launcher → undo |
| `Remove Downloads Janitor.command` | Double-click launcher → uninstall |
| `tool/janitor-categories.zsh` | **Pure data. The only file to edit to change sorting** |
| `tool/janitor-lib.zsh` | Shared helpers. `jan_move` is the only mover |
| `tool/janitor-core.zsh` | The engine |
| `tool/janitor-undo.zsh` | Reverses the last run |
| `tool/janitor-setup.zsh` | The wizard |
| `tool/janitor-uninstall.zsh` | Removes the schedule. Touches no files |

The `.command` files are thin shims. All the work is in `tool/`.

## How it works

**Phase 1 — sort.** Walks the top level of Downloads only. For each item:
reject it if it's hidden, a symlink, a partial download, a pointer file, an
ordinary folder, or a library bundle. Otherwise take `max(birth, mtime)` as its
arrival time, skip it if that's inside the grace period, and file it under
`Category/yyyy-MM/`.

Arrival time has to be the *later* of created and modified. A file unpacked
from a zip carries the archive's old date; using that alone would file
something that landed seconds ago under 2019 and bypass the grace period
entirely.

**Phase 2 — report.** Recurses the whole tree looking for things unchanged
past the stale threshold, and writes `Where are my files.html`. Packages are
listed as one row and never descended into, so a single `.app` can't produce
ten thousand rows. Folders that aren't ours get one roll-up row each, aged by
their *most recent* activity — reporting the oldest file would make a folder
look more abandoned than it is, and this list invites deletion.

`Documents`, `Spreadsheets`, `Accounting`, `Certificates` and `3D & CAD` are
exempt from the report entirely. An archived contract is doing its job.

## Safety invariants

These are the rules the code is shaped around. Breaking one is a bug, not a
tradeoff.

1. **Nothing belonging to the user is ever deleted.**
2. **`jan_move` is the only code that relocates anything.** It takes no force
   flag, calls `mv -n`, and *verifies afterwards* — because BSD `mv -n` exits 0
   even when it declines to overwrite.
3. **The journal is written before the move.** A run killed halfway through is
   still completely undoable.
4. **A move that can't be journalled doesn't happen.** If the undo record can't
   be written, the run stops before touching anything.
5. **Preview is the default.** Moving requires `--apply`.
6. **File contents are never read.**
7. **Undo never overwrites either.** If something now occupies the original
   path, the file is restored beside it as `name (put back).ext`.

The tool also refuses to run against a home folder, a disk root, iCloud Drive,
or `/Applications` — pointing it at `Documents` by accident would be a
disaster.

## macOS specifics

| Windows original | Here |
|---|---|
| `_All X.lnk` + `search-ms:` | `.savedSearch` Smart Folder |
| Task Scheduler | launchd LaunchAgent, Sunday noon, 0–900 s jitter |
| `Unblock-File` | `xattr -dr com.apple.quarantine` |
| Known-folder registry GUID | `path to downloads folder` via osascript |
| `%LOCALAPPDATA%` | `~/Library/Application Support/TidyMyDownloads` |
| System file attribute | Leading-dot filenames |
| n/a | Finder tag, Quick Action, Notification Center |

Two problems exist here that don't on Windows:

- **Downloads is permission-gated.** A refused folder lists as *empty*, which
  looks exactly like "nothing to tidy" rather than "I'm not allowed to look".
  The read is probed up front and the run stops with an explanation. The weekly
  run posts a notification in that case, since nobody is watching a terminal.
- **Filenames may contain tabs and newlines.** Either would tear the
  tab-separated undo journal in half, so paths are percent-escaped going in and
  decoded coming out.

Locale handling is deliberate throughout: dates are built from integer parts so
a shifted calendar can't name a folder `2569-08`, and ASCII `I` is folded by
hand before lowercasing so a Turkish Mac doesn't turn `.AI` into a dotless `i`
and stop matching the map.

## Changing how things are sorted

Edit `tool/janitor-categories.zsh`. Nothing else. It is sourced by the engine,
so a mistake in it cannot break the engine.

```zsh
_jan_cat 'Photos'  jpg jpeg png heic webp      # extension → category
_jan_bundle        app rtfd logicx             # folders Finder shows as files
_jan_library       photoslibrary framework     # ...that must never move
```

Extensions are lowercase and **without** the leading dot. Category names become
folder names. Never remove an entry from `JAN_LEGACY_FOLDERS` — that list is
what stops a folder made by an older version being reported to the user as junk
they could delete.

Currently 707 extensions across 15 categories.

## Command line

The engine is usable directly. Default is always a dry run.

```bash
zsh tool/janitor-core.zsh                          # preview, changes nothing
zsh tool/janitor-core.zsh --apply                  # actually move
zsh tool/janitor-core.zsh --path ~/Desktop/test --grace-days 7 --apply
```

| Option | Meaning |
|---|---|
| `--path DIR` | Folder to tidy. Default: your Downloads folder |
| `--grace-days N` | Never touch anything newer than this. Default 30 |
| `--stale-days N` | Report clutter unchanged this long. Default 90 |
| `--apply` | Move things. Without it nothing changes |
| `--quiet` | No console output. Used by the weekly run |
| `--notify` | Post a Notification Center alert when finished |
| `--no-tag` | Don't apply the Finder tag |
| `--log-dir DIR` | Where the log and undo journal live |
| `--random-delay N` | Sleep 0–N seconds first. Used by the weekly agent |
| `-h`, `--help` | Print the header block from the script itself |

Exit codes: `0` fine, `2` refused before changing anything. There is no `1` —
see the note about the missing catch-all handler under Status.

## Building the zip

`Tidy My Downloads.zip` is committed prebuilt, and **goes stale the moment you
edit a script** — rebuild it after any change.

It cannot be built with Windows zip tooling. Windows has no execute bit, so the
archive records no Unix mode and every `.command` file arrives on the Mac
unrunnable. The mode has to be written into each entry by hand:

```python
import os, stat, zipfile
EXEC = (".command", ".zsh")
SKIP = {"README.md", ".gitattributes"}          # note: NOT "READ ME FIRST.txt"
with zipfile.ZipFile("Tidy My Downloads.zip", "w", zipfile.ZIP_DEFLATED) as z:
    for root, _, files in os.walk("."):
        for fn in sorted(files):
            full = os.path.join(root, fn)
            rel  = os.path.relpath(full, ".").replace(os.sep, "/")
            if rel in SKIP or rel.startswith(".git/") or rel.endswith(".zip"):
                continue
            zi = zipfile.ZipInfo("Tidy My Downloads/" + rel, (2026, 1, 1, 0, 0, 0))
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.create_system = 3                      # 3 = Unix, so macOS reads the mode
            mode = 0o755 if rel.endswith(EXEC) else 0o644
            zi.external_attr = (mode | stat.S_IFREG) << 16
            z.writestr(zi, open(full, "rb").read())
```

Built on a Mac instead, plain `zip -r` preserves the bits and this is
unnecessary.

## Status

**This has never been executed.** It was written and reviewed on a Windows
machine with no zsh available, so not even `zsh -n` has run against it. Verified
offline: block structure on all nine scripts, every generated plist well-formed,
the category map free of collisions, and the classification logic re-implemented
in Python and checked against 35 hand-picked filenames.

Run it against a **copy** of a Downloads folder first. Preview mode — answer no
at step 3 — touches nothing.

Three pieces are unverifiable without a Mac, in descending order of how likely
they are to be wrong:

1. **The Quick Action.** A hand-built Automator `document.wflow`. Worst case it
   doesn't appear in the right-click menu. No data risk, and the uninstaller
   removes it.
2. **The `.savedSearch` query keys.** Worst case the Smart Folders open empty.
   The engine runs `plutil -lint` and deletes the file rather than leave a
   broken-looking item in someone's folder.
3. **TCC under launchd.** The weekly job runs `/bin/zsh`, not Terminal, so macOS
   may refuse it Downloads access even after the manual run was allowed. It
   detects this and notifies rather than failing silently.

One known regression from the Windows original: there is no catch-all error
handler. PowerShell's `try/catch` meant a friend never saw a stack trace; zsh
has no clean equivalent that isn't noisy, so a genuinely unexpected failure
prints raw zsh errors. Every individual file operation is guarded, so the window
is narrow — but it is a real gap.

## Requirements

macOS 10.15 Catalina or newer (anything with `/bin/zsh`, which is every Mac
since 2019). Apple Silicon and Intel. No admin rights, no installer, no
dependencies. Everything it writes goes in `~/Library`.
