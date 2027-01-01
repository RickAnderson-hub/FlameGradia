<p align="center">
  <img src="data/icons/hicolor/scalable/apps/io.github.rickanderson_hub.FlameGradia.svg" alt="FlameGradia logo" height="128">
</p>

<h1 align="center">FlameGradia</h1>
<p align="center"><em>Flameshot's capture overlay, built on Gradia, for GNOME.</em></p>

<p align="center">
  <img src="screenshots/overlay.png" alt="The capture overlay: a selected area of a dimmed desktop with an arrow and a rectangle drawn on it, and round purple tool buttons below" width="900">
</p>

FlameGradia is a screenshot tool with a capture overlay that looks and works like [Flameshot](https://flameshot.org/). It started as a fork of [Gradia](https://github.com/AlexanderVanhee/Gradia) and is now developed on its own.

> [!NOTE]
> Gradia now has a capture overlay of its own, which is not in version 1.14.0 but should come in a later release. If you don't need Flameshot's look and controls, get the original Gradia from [Flathub](https://flathub.org/apps/be.alexandervanhee.gradia) or the [Snap Store](https://snapcraft.io/gradia). Those packages do not include the changes made here.

## Why this exists

I love Flameshot, but it has only worked flawlessly for me on KDE, and I don't see fixes for GNOME on the way. Gradia is great and fits GNOME well, but I like Flameshot's UI. So this project puts the two together: the way Flameshot looks and works, on top of the app Gradia already is.

Gradia had no overlay in its releases when I started. It has since added one, and FlameGradia's uses parts of it.

## What the overlay does

You drag to select an area of the frozen screen, also across several monitors, annotate it in place, and change the thickness with the mouse wheel. It also has:

- **Buttons around the selection:** the tools sit in round buttons next to the area you selected, instead of in toolbars.
- **Flameshot's controls:** right-click opens a color wheel, the arrow keys move or resize the selection, and the tool shortcuts follow Flameshot's.
- **The editor's extras in a side panel:** press <kbd>Space</kbd> for backgrounds, padding, rounded corners and shadows, without leaving the overlay.
- **Saving from the overlay:** press <kbd>Ctrl</kbd>+<kbd>S</kbd> to save the selection to a file.
- **Annotations you can still edit:** press <kbd>Ctrl</kbd>+<kbd>O</kbd> to open the selection in the normal editor.

## Status

This is a new project. It has only been tested on GNOME 51 with Wayland and a single real monitor.

- Flameshot's magnifier, color grabber and invert tool are not included.
- The translations of text that was added since the fork are machine-drafted, and still need a review by native speakers.

## Install

FlameGradia has its own name, app ID and settings, so you can keep Gradia installed next to it.

### Arch Linux

Download the `.pkg.tar.zst` file from the [latest release](https://github.com/RickAnderson-hub/FlameGradia/releases/latest), then install it from the folder you saved it in:

```sh
sudo pacman -U flamegradia-VERSION-x86_64.pkg.tar.zst
```

Replace `VERSION` with the one in the file name, such as `0.3.1-1`. pacman installs everything it needs. The package is not signed and does not update itself, so check the releases page for new versions. Installing a newer file updates the app and keeps your settings. To extract text from screenshots, also install `tesseract` and the data for your language, such as `tesseract-data-eng`.

To build the package yourself, run `makepkg -si` in `build-aux/arch`.

### Flatpak

For other distributions. You need [Flathub](https://flathub.org/setup) set up, to get the GNOME 51 runtime. Download the `.flatpak` file from the [latest release](https://github.com/RickAnderson-hub/FlameGradia/releases/latest), then run this in the folder you saved it in, with the version from the file name:

```sh
flatpak install --user flamegradia-VERSION-x86_64.flatpak
flatpak run io.github.rickanderson_hub.FlameGradia
```

It does not update itself either. Install either the Arch package or the Flatpak, not both, because they are the same app.

### From source

You need GTK 4.18 and libadwaita 1.8 or newer. On Arch Linux, this installs what the build needs:

```sh
sudo pacman -S --needed base-devel git meson vala blueprint-compiler \
  gtk4 libadwaita gtksourceview5 libsoup3 json-glib libgee libportal libportal-gtk4 \
  glycin glycin-gtk4 libepoxy mesa vulkan-headers vulkan-icd-loader zxing-cpp
```

Then build and install it for your user:

```sh
git clone https://github.com/RickAnderson-hub/FlameGradia.git
cd FlameGradia
meson setup build --prefix ~/.local --buildtype release
meson install -C build
```

Start it with `~/.local/bin/flamegradia`.

## Open it with Print Screen

In FlameGradia, open **Preferences** and turn on **Print Screen Key**. If something else uses the key, it asks before replacing it, and turning the switch off brings the old shortcut back. The Flatpak does not have this switch, because it cannot change that setting.

To use another key, add a custom shortcut in GNOME's keyboard settings that runs `flamegradia --screenshot`. The command is different for these:

- **Flatpak:** `flatpak run io.github.rickanderson_hub.FlameGradia --screenshot`
- **Built from source:** `/home/YOUR_NAME/.local/bin/flamegradia --screenshot`

GNOME ignores shortcuts that you add yourself while one of its menus is open, such as the calendar. The **Print Screen Key** switch takes care of this. For your own shortcut, run this before you choose the key, with the number of your shortcut in place of `custom0`:

```sh
gsettings set org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0/ enable-in-lockscreen true
```

If the shortcut already has a key, remove the key and then choose it again. GNOME then also runs the command on the lock screen, where FlameGradia does nothing. Do not use this with the Flatpak, which cannot tell that the screen is locked.

The first time, GNOME needs your permission: click **Continue**, then **Allow**. You only do this once.

## Keys

| Key | In the overlay |
|---|---|
| <kbd>Enter</kbd> or <kbd>Ctrl</kbd>+<kbd>C</kbd> | Copy and close |
| <kbd>Ctrl</kbd>+<kbd>S</kbd> | Save and close |
| <kbd>Space</kbd> | Open or close the side panel |
| <kbd>Ctrl</kbd>+<kbd>O</kbd> | Continue in the editor |
| Arrow keys | Move the selection, or resize it with <kbd>Shift</kbd> |
| <kbd>Ctrl</kbd>+<kbd>A</kbd> | Select the whole monitor |
| <kbd>Ctrl</kbd>+<kbd>Backspace</kbd> | Clear the selection |
| <kbd>Esc</kbd> | Close the panel, then cancel |

| Key | Tool | Key | Tool |
|---|---|---|---|
| <kbd>S</kbd> | Select | <kbd>M</kbd> | Marker |
| <kbd>P</kbd> | Pen | <kbd>T</kbd> | Text |
| <kbd>D</kbd> | Line | <kbd>N</kbd> | Number |
| <kbd>A</kbd> | Arrow | <kbd>B</kbd> | Censor |
| <kbd>R</kbd> | Rectangle | <kbd>F</kbd> | Spotlight |
| <kbd>C</kbd> | Circle | | |

## Credits

This project stands on the work of two others:

- **[Gradia](https://github.com/AlexanderVanhee/Gradia)** by Alexander Vanhee and its contributors and translators. FlameGradia is built on their app: the editor, annotation tools, backgrounds, rendering and export all come from Gradia.
- **[Flameshot](https://github.com/flameshot-org/flameshot)** by its contributors. The overlay's design comes from Flameshot: the selection, the button layout, the colors and the controls. It is reimplemented here in Vala, following the values and button placement rules in Flameshot's source.

FlameGradia is not affiliated with or endorsed by either project. Please report problems with FlameGradia here, not to them.

## The editor

These pictures of the normal editor are from the original Gradia.

<div align="center" style="display: flex; justify-content: center; align-items: center; gap: 5%;">
  <img src="screenshots/showcase.png" alt="Showcase screenshot" style="height:300px; object-fit: contain;">
  <img src="screenshots/home.png" alt="Home screenshot" style="height:300px; object-fit: contain;">
</div>


## Building with GNOME Builder

These steps have not been tested since the fork from Gradia.

1. Install Builder from [Flathub](https://flathub.org/apps/org.gnome.Builder).
2. Click the **Clone Repository** button at the bottom right and enter the repository URL.
3. Once cloned, locate the dropdown menu next to the `io.github.rickanderson_hub.FlameGradia.json` text at the top of the screen.
4. In the dropdown, use the **Active Configuration** option to select either the *Devel* Flatpak build file or the regular one, then press the **Run** button.

## License

FlameGradia is licensed under the [GNU General Public License v3](COPYING), like Gradia.
