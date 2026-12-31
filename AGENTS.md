# AGENTS.md

Shared instructions for every coding agent (Claude Code imports this file from `CLAUDE.md`). Trust
config and code over prose when they disagree: versions and dependencies live in `meson.build` and
`src/meson.build`.

FlameGradia is a GNOME screenshot tool in Vala, GTK 4 and libadwaita. It is a fork of
[Gradia](https://github.com/AlexanderVanhee/Gradia) that adds a capture overlay in the style of Flameshot.

## This is a fork: keep upstream merges easy

Gradia's changes are merged in regularly, so every needless difference becomes a conflict later.

- **Keep edits to Gradia's files small.** Prefer a subclass, a `virtual` method or a new file. Do not
  reformat, rename or tidy code there.
- **Fix Gradia's code when it is wrong.** Do that where the problem is, even if it makes a merge harder,
  instead of working around it or making tests accept it.
- **Keep Gradia's internal names**: the `Gd` namespace, `gradia-*` files and the `/be/alexandervanhee/gradia`
  resource and D-Bus paths. What users see is FlameGradia, with app ID `io.github.rickanderson_hub.FlameGradia`.
- **Land upstream merges with a merge commit, never a squash or rebase.** Losing the ancestry brings the
  same conflicts back at the next merge.

This fork's own source files, all in `src/`: `flame-capture-window`, `capture-area`, `capture-buttons`,
`capture-frame`, `capture-layout`, `capture-permission`, `color-wheel` and `print-shortcut` (`.vala`).
Other `capture-*` files, such as `capture-window` and `capture-session`, come from Gradia. To see what
the fork changed in a file, diff it against the last merged upstream commit.

## Commands

From the repo root. The packages needed are listed in `README.md` under "From source".

```bash
meson setup build --prefix "$PWD/_devenv"    # debug build, once
meson compile -C build
meson test -C build --print-errorlogs        # see Testing, add --suite or a name to run less
meson install -C build                       # needed before running: installs the settings schema
XDG_DATA_DIRS="$PWD/_devenv/share:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}" \
  _devenv/bin/flamegradia image.png </dev/null
```

- `build` and `_devenv` are ignored by git.
- Debug builds use the app ID with `.Devel` added, so their settings are separate from an installed release.
- The app reads an image from stdin, so start it from scripts with `</dev/null`.

## Architecture

- `main.vala` handles startup options, then `application.vala` (`Gd.App`) opens windows and overlays.
- **Overlay**: `CaptureSession` takes the screenshot through the desktop portal and opens one
  `FlameCaptureWindow` per monitor. That class extends Gradia's `CaptureWindow`, and its `CaptureArea`
  extends `CropOverlay`. `CaptureLayout` places the round buttons, and `CaptureFrame` adds the background
  and padding.
- **Editor**: `MainWindow` in `window.vala`. The overlay hands its selection and annotations to it
  through `open_capture`.
- **Drawing**, shared by both: `DrawingOverlay` handles input, `drawing-actions.vala` holds the
  annotations, and `gl/` with `shaders/` does the rendering.
- **Daemon**: `gradia-daemon.c` is a separate small C program that listens for global shortcuts.
- **UI files** are Blueprint (`.blp`), compiled during the build.

## When you add something

- **Vala file** → `gradia_sources` in `src/meson.build`
- **Test file** → `test_sources` in `tests/meson.build`, and its tests in an `add_…_tests ()` function
- **Blueprint file** → `blueprints` in `src/meson.build`, and its `.ui` name in `src/gradia.gresource.xml`
- **Icon** → `src/gradia.gresource.xml`
- **File with translatable strings** → `po/POTFILES.in`. Wrap text that users see in `_()`.
- **Setting** → `data/io.github.rickanderson_hub.FlameGradia.gschema.xml` only. `build-aux/gen-settings.py`
  generates the Vala property.
- **Overlay key or tool** → `flame-capture-window.vala` or `capture-buttons.vala`, plus the key tables in
  `README.md`. Editor keys are also listed in `src/shortcuts-dialog.blp`.
- **Command-line option** → `data/help.txt`
- **Dependency** → `src/meson.build`, `README.md`, `PKGBUILD` and `.SRCINFO` in `build-aux/arch`, both
  Flatpak manifests, and `build-aux/snap/snapcraft.yaml`

Do not run the `flamegradia-update-po` target as part of a feature: it rewrites every translation file.

## Conventions

- **Match the surrounding code**: 4 spaces, a space before `(`, and `var` when the type is obvious. Indent
  `.blp`, JSON, XML, YAML and `meson.build` by 2 (`.editorconfig`).
- **Comments explain why**, in a short plain sentence. Skip comments that repeat the code.
- **Prefer a functional style in this fork's own files**: pure functions, early returns and expressions,
  with I/O and settings at the edges.
- **No deprecated GTK or libadwaita APIs**. Find the recommended replacement.
- **Write user-facing text in plain English**, including the README and release notes.
- **Make all commits logical commits**: one self-contained change each, so each can be reviewed or reverted
  alone. Split unrelated changes into separate commits, even when they were made together, and make sure
  every commit builds. Stage files by name so other work in the tree isn't swept in.
- **Commit subjects are plain imperative sentences**, such as "Free the capture windows after each
  screenshot". Do not use `feat:` or `fix:` prefixes. Explain the reason in the body when it isn't obvious.
- **No `Co-Authored-By` trailers** in commit messages, even if your tool adds them by default.

## Testing

`meson test` checks the metadata and runs the tests in `tests/`:

- **`Logic`** (`tests/logic/`) needs no display. It is the only one that runs in CI.
- **The `desktop` suite** (`tests/gui/`, and `tests/programs.py` for the finished app and daemon) uses real
  pointer and keyboard input in a headless Mutter with its own bus, home folder and fake portal.
  `tests/run-headless.py` sets that up. It is skipped where Mutter or PyGObject is missing.

Add a test for every change in behavior, next to those of the same part. A test fails when the app logs an
unexpected warning. Fix the cause, or use `expect_warning` where the warning is right. To run one test:

```bash
meson compile -C build flamegradia-tests test-schemas    # a plain compile leaves the tests out
GSETTINGS_SCHEMA_DIR=build/tests python3 tests/run-headless.py --monitor 1280x800 -- \
  build/tests/flamegradia-tests -p /capture/cancelled
```

Naming a group with `-p` does not include the groups inside it, so give each one: `-p /gui/editor -p /gui/export`.

`meson test` skips the test in which the daemon starts the app, because that needs an installed build. After
`meson install -C build`, run it with:

```bash
XDG_DATA_DIRS="$PWD/_devenv/share:/usr/share" python3 tests/run-headless.py --monitor 1280x800 -- \
  python3 tests/programs.py --installed _devenv/bin/flamegradia _devenv/bin/flamegradia-daemon \
  io.github.rickanderson_hub.FlameGradia.Devel
```

Keep the coverage of the code in `src/` at 80% or more:

```bash
meson setup build-coverage -Db_coverage=true --prefix "$PWD/_devenv"
meson test -C build-coverage
python3 tests/coverage.py build-coverage src --fail-under 80 --missing window.vala
```

Tests do not show how something looks, so also try the change in the running app, and say what you did
not test.

- **Test the overlay in a headless session**, not on the user's desktop: `mutter --headless
  --virtual-monitor 1920x1080` under `dbus-run-session`, with its own `HOME` and `XDG_RUNTIME_DIR` and a
  fake Screenshot portal.
- **If that session needs WirePlumber, start it only as `wireplumber -p policy`.** The default profile opens
  the real sound card, and has crashed the kernel's sound driver.
- **Cover the risky cases** for overlay changes: several monitors, display scaling, animations turned
  off, and cancelling or saving part-way.

### Gotchas

- **Signal handlers can leak whole windows.** A closure that captures the object it is connected to keeps
  it alive, along with its full-screen images. Use the handler's own arguments or `this.field` instead of
  a captured local or constructor parameter.
- **Cancelling a capture deletes the screenshot file.** Check every path that saves or closes, so that it
  never deletes a file the user saved.
- **Sandboxes differ.** Flatpak and Snap builds cannot change GNOME's settings, so features like
  `PrintShortcut` check for them first.

## CI and releases

- `.github/workflows/build.yml` runs codespell, builds the Flatpak and runs `meson test`, on pull requests and pushes to
  `main`. Renovate proposes dependency updates.
- **The version is in five files**: `meson.build`, the metainfo file in `data/` (with release notes),
  `PKGBUILD` and `.SRCINFO` in `build-aux/arch`, and `build-aux/snap/snapcraft.yaml`.
- The `PKGBUILD` checksum covers the release tag, so it can only be updated after tagging. Regenerate
  `.SRCINFO` with `makepkg --printsrcinfo > .SRCINFO` whenever `PKGBUILD` changes.
- `GRADIA_VERSION` in `meson.build` is the upstream release this fork is based on, and selects the list of
  upload providers on Gradia's site. Do not change it along with the app version.
- **Published GitHub releases are immutable.** Create a draft, attach and check every file, then publish.

## Ask first

Building, local testing and read-only `gh` commands are fine. Do not do these unprompted, because they
are public, hard to undo, or change the user's desktop:

- pushing, merging, tagging, publishing a release, or submitting to the AUR or a store
- posting anything to Gradia's or Flameshot's repositories
- changing the user's real GNOME settings or shortcuts, or installing outside the repo
