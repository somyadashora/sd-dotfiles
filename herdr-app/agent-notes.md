# The Herdr app, as sd-dotfiles sets it up

Notes for an agent asked to change this Herdr app: its keys, layout,
theme or mods. The person's dotfiles (sd-dotfiles) set the app up, so
most of what is in the app's home is a link into that repository or a
file one of its scripts writes. **Change the source in the repo, never the
copy**, then check it as below. Paths here are relative to the repo; the
sd-dotfiles block in the app's `AGENTS.local.md` (the block that sent you
here) says where it is. The whole story is the `## Herdr app` section of
the repo's `CLAUDE.md`.

The app's own guide (`AGENTS.md` beside `AGENTS.local.md`) still holds
for how mods, layouts and keys work. These notes only say which files are
whose.

## What is whose

| In the app's home | What it is | To change it |
|---|---|---|
| `keys.json` | a link to `herdr-app/keys.json` (`keys.macos.json` on a Mac), **generated** | edit `herdr-app/gen-keys`, then run `python3 herdr-app/gen-keys` |
| `mods/sd-*` | links to `herdr-app/mods/sd-*` | edit them there: those files are the repo's |
| `mods/git-panel`, `mods/git-diff`, `mods/spaces-sidebar`, `mods/machine-stats` | Herdr Power Tools: links into a checkout pinned and patched by `herdr-app/powertools` (`$OPT_DIR`, default `~/.somyadashora/sd-tools/herdr-powertools`) | never edit the checkout: change `herdr-app/powertools.patch`, then run `herdr-app/powertools` |
| `themes/sd-*.json` | links, **generated** by `rex/gen-themes` | edit the palettes in `rex/gen-themes`, then run it |
| `layouts/sd.json` | the SD layout, written (not linked) by `herdr-app/sd-layout` from the app's own `layouts/main.json` | a change meant to last goes into `sd-layout`: `sd-layout --force` rewrites the file from `main` after a Herdr update, and a hand edit is lost then |
| `settings.json` | the app's own; `install.sh` only set a theme and a font where there were none | edit it freely (SD's options, Settings → Look, live under `layouts.sd`) |
| `AGENTS.local.md` | the person's notes; one marked block in it is sd-dotfiles' | write notes about this machine outside that block |

Editing a linked file in the app's home edits the repo (`git status` there
shows it); editing a generated one is undone the next time its script
runs, and the repo's checks fail until then.

## Keys

- The app has no prefix keys of its own. `Ctrl+b` and `Ctrl+Space` open
  the `sd-prefix` popup, which runs the next key. Those keys are the
  `GROUPS` table in `herdr-app/gen-keys` (multi-key ones in `TABLES`), the
  same keys as tmux and the herdr TUI: add or change a `row(...)` there.
- A key pressed on its own (no prefix) goes into `keys_json()` in
  `gen-keys`. `keys.json` is the app's WHOLE key set, so `DEFAULTS` there
  carries the app's own defaults (as of Herdr 0.1.21): a default that a
  newer Herdr added is copied into `DEFAULTS` by hand.
- One run writes `keys.json`, `keys.macos.json`,
  `mods/sd-prefix/table.js` and `cheatsheet.txt`. The app picks up
  `keys.json` at once; a change to a mod needs the app restarted.
- `ctrl-alt-shift-escape`, the app's escape hatch, moves `keys.json` (the
  link) aside as `keys.json.reset-<time>`. Running the repo's
  `./install.sh` links it again.

## Mods

- Mods are read when the app starts: after changing one, run
  `herdr-app check <mod folder>`, then restart the app (`Ctrl+b r`, or
  `herdr-app do app.restart`); terminals keep running.
- A new mod goes in `herdr-app/mods/sd-<name>/`; `./install.sh` links it
  into the app's `mods/`. If the SD layout shows it, give it a layout
  option that can hide it (as `sidebar` and `board` do in `sd-layout`):
  a layout that needs a mod which is not there drops out of the app's
  list without a word.
- Never name a mod method `close`: it is the view's teardown hook.
- Colours come from the theme (`theme()` tokens and the terminal's ansi
  slots), never hard-coded, so all seven SD themes keep working.

## Checking a change

```sh
python3 herdr-app/gen-keys --check      # keys.json and friends match the table
python3 rex/gen-themes --check          # themes match their palettes and contrast floors
herdr-app check herdr-app/mods/<mod>    # a mod loads
tests/shell-smoke.sh                    # all of it, and install.sh in a temp home
```

The app also writes `<name>.error` beside a file it refuses
(`keys.error`, `layout.error`, `settings.error`) and keeps the last good
version.

The repo is a git checkout the person updates with `getdotfiles`. Commit
or push only when they ask.
