<p align="center">
  <img src="data/icons/hicolor/scalable/apps/be.alexandervanhee.gradia.svg" alt="Gradia Logo" height="128">
</p>

<h1 align="center">FlameGradia</h1>
<p align="center"><em>Flameshot's capture overlay, built on Gradia, for GNOME.</em></p>

<p align="center">
  <img src="screenshots/overlay.png" alt="The capture overlay: a selected area of a dimmed desktop with an arrow and a rectangle drawn on it, and round purple tool buttons below" width="900">
</p>

FlameGradia is a fork of [Gradia](https://github.com/AlexanderVanhee/Gradia) with a capture overlay modelled on [Flameshot](https://flameshot.org/).

> [!NOTE]
> If you don't need the overlay, get the original Gradia from [Flathub](https://flathub.org/apps/be.alexandervanhee.gradia) or the [Snap Store](https://snapcraft.io/gradia). Those packages do not include the changes in this fork.

## Why this exists

I love Flameshot, but it has only worked flawlessly for me on KDE, and I don't see fixes for GNOME on the way. Gradia is great and fits GNOME well, but I like Flameshot's UI. So this project puts the two together: the way Flameshot looks and works, on top of the app Gradia already is.

## What it adds to Gradia

- **Capture overlay:** taking a screenshot freezes and dims the desktop. Drag to select an area and annotate it in place.
- **Buttons around the selection:** the tools sit in round buttons next to the area you selected.
- **Flameshot's controls:** the mouse wheel changes thickness, right-click opens a color wheel, and the tool shortcuts follow Flameshot's.
- **Gradia's extras in a side panel:** press <kbd>Space</kbd> for backgrounds, padding, rounded corners and shadows.
- **Continue in the editor:** press <kbd>Ctrl</kbd>+<kbd>O</kbd> to open the selection in Gradia's normal editor, with your annotations still editable.

## Status

This is a new project. It has only been tested on GNOME 51 with Wayland and a single real monitor.

- Flameshot's magnifier, color grabber and invert tool are not included.
- Text added by this fork is only in English so far.

## Install

There are no packages yet, so you build it from source. You need GTK 4.18 and libadwaita 1.8 or newer.

1. Install what the build needs. On Arch Linux:

   ```sh
   sudo pacman -S --needed base-devel git meson vala blueprint-compiler \
     gtk4 libadwaita gtksourceview5 libsoup3 json-glib libgee libportal libportal-gtk4 \
     glycin glycin-gtk4 libepoxy mesa vulkan-headers vulkan-icd-loader
   ```

   To extract text from screenshots, also install `tesseract` and the data for your language, such as `tesseract-data-eng`.

2. Build and install it for your user:

   ```sh
   git clone https://github.com/RickAnderson-hub/FlameGradia.git
   cd FlameGradia
   meson setup build --prefix ~/.local --bindir lib/flamegradia
   meson install -C build
   ```

3. Start it with `~/.local/lib/flamegradia/gradia`.

> [!WARNING]
> **If Gradia is installed too:** keep the default debug build, as above. It has its own app ID and settings, so both can be installed. A release build (`--buildtype release`) uses the same ID as Gradia and conflicts with it. Both apps are called "Gradia" in the app list.

## Open it with Print Screen

1. In GNOME Settings, go to **Keyboard → View and Customize Shortcuts → Custom Shortcuts** and add a shortcut.
2. Use this command, with your own user name:

   ```
   /home/YOUR_NAME/.local/lib/flamegradia/gradia --screenshot
   ```

3. Set the shortcut to <kbd>Print</kbd>. GNOME offers to replace its own screenshot shortcut.

The first time, GNOME needs your permission: click **Continue**, then **Allow**. You only do this once.

## Keys

| Key | In the overlay |
|---|---|
| <kbd>Enter</kbd> or <kbd>Ctrl</kbd>+<kbd>C</kbd> | Copy and close |
| <kbd>Ctrl</kbd>+<kbd>S</kbd> | Save and close |
| <kbd>Space</kbd> | Open or close the side panel |
| <kbd>Ctrl</kbd>+<kbd>O</kbd> | Continue in the editor |
| Arrow keys | Move the selection, or resize it with <kbd>Shift</kbd> |
| <kbd>Ctrl</kbd>+<kbd>A</kbd> | Select the whole screen |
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

- **[Gradia](https://github.com/AlexanderVanhee/Gradia)** by Alexander Vanhee and its contributors and translators. FlameGradia is their app with changes on top: the editor, annotation tools, backgrounds, rendering and export all come from Gradia. If you find it useful, please [support Gradia's author](https://ko-fi.com/alexandervanhee).
- **[Flameshot](https://github.com/flameshot-org/flameshot)** by its contributors. The overlay's design comes from Flameshot: the selection, the button layout, the colors and the controls. It is reimplemented here in Vala, following the values and button placement rules in Flameshot's source.

FlameGradia is not affiliated with or endorsed by either project. Please report problems with this fork here, not to them.

## The editor

These pictures of the normal editor are from the original Gradia.

<div align="center" style="display: flex; justify-content: center; align-items: center; gap: 5%;">
  <img src="screenshots/showcase.png" alt="Showcase screenshot" style="height:300px; object-fit: contain;">
  <img src="screenshots/home.png" alt="Home screenshot" style="height:300px; object-fit: contain;">
</div>


## Building with GNOME Builder

These steps come from Gradia and have not been tested with this fork.

1. Install Builder from [Flathub](https://flathub.org/apps/org.gnome.Builder).
2. Click the **Clone Repository** button at the bottom right and enter the repository URL.
3. Once cloned, locate the dropdown menu next to the `be.alexandervanhee.gradia.json` text at the top of the screen.
4. In the dropdown, use the **Active Configuration** option to select either the *Devel* Flatpak build file or the regular one, then press the **Run** button.

## License

FlameGradia is licensed under the [GNU General Public License v3](COPYING), like Gradia.

This project follows the [GNOME Code of Conduct](CODE_OF_CONDUCT.md).
