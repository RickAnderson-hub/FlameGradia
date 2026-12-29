<p align="center">
  <img src="data/icons/hicolor/scalable/apps/be.alexandervanhee.gradia.svg" alt="Gradia Logo" height="128">
</p>

<h1 align="center">FlameGradia</h1>
<p align="center"><em>Flameshot's capture overlay, built on Gradia, for GNOME.</em></p>

FlameGradia is a fork of [Gradia](https://github.com/AlexanderVanhee/Gradia) with a capture overlay modelled on [Flameshot](https://flameshot.org/).

## Why this exists

I love Flameshot, but it doesn't work well for me on pure GNOME. Gradia is great and fits GNOME well, but I like Flameshot's UI. So this project puts the two together: the way Flameshot looks and works, on top of the app Gradia already is.

## What it adds to Gradia

- **Capture overlay:** taking a screenshot freezes and dims the desktop. Drag to select an area and annotate it in place.
- **Buttons around the selection:** the tools sit in round buttons next to the area you selected.
- **Flameshot's controls:** the mouse wheel changes thickness, right-click opens a color wheel, and the tool shortcuts follow Flameshot's.
- **Gradia's extras in a side panel:** press <kbd>Space</kbd> for backgrounds, padding, rounded corners and shadows.
- **Continue in the editor:** press <kbd>Ctrl</kbd>+<kbd>O</kbd> to open the selection in Gradia's normal editor, with your annotations still editable.

| Key | In the overlay |
|---|---|
| <kbd>Enter</kbd> or <kbd>Ctrl</kbd>+<kbd>C</kbd> | Copy and close |
| <kbd>Ctrl</kbd>+<kbd>S</kbd> | Save |
| <kbd>Space</kbd> | Open or close the side panel |
| <kbd>Ctrl</kbd>+<kbd>O</kbd> | Continue in the editor |
| <kbd>Esc</kbd> | Close the panel, then cancel |

To open the overlay with a key, add a custom shortcut in GNOME's keyboard settings that runs `gradia --screenshot`, using the full path to your FlameGradia build if Gradia is installed too.

## Credits

This project stands on the work of two others:

- **[Gradia](https://github.com/AlexanderVanhee/Gradia)** by Alexander Vanhee and its contributors and translators. FlameGradia is their app with changes on top: the editor, annotation tools, backgrounds, rendering and export all come from Gradia. If you find it useful, please [support Gradia's author](https://ko-fi.com/alexandervanhee).
- **[Flameshot](https://github.com/flameshot-org/flameshot)** by its contributors. The overlay's design comes from Flameshot: the selection, the button layout, the colors and the controls. It is reimplemented here in Vala, following the values and button placement rules in Flameshot's source.

FlameGradia is not affiliated with or endorsed by either project. Please report problems with this fork here, not to them.

If you don't need the overlay, get the original Gradia from [Flathub](https://flathub.org/apps/be.alexandervanhee.gradia) or the [Snap Store](https://snapcraft.io/gradia). Those packages do not include the changes in this fork.

## Screenshots

These show the editor, from the original Gradia.

<div align="center" style="display: flex; justify-content: center; align-items: center; gap: 5%;">
  <img src="screenshots/showcase.png" alt="Showcase screenshot" style="height:300px; object-fit: contain;">
  <img src="screenshots/home.png" alt="Home screenshot" style="height:300px; object-fit: contain;">
</div>


## How to build

### GNOME Builder

1. Install Builder from [Flathub](https://flathub.org/apps/org.gnome.Builder).
2. Click the **Clone Repository** button at the bottom right and enter the repository URL.
3. Once cloned, locate the dropdown menu next to the `be.alexandervanhee.gradia.json` text at the top of the screen.
4. In the dropdown, use the **Active Configuration** option to select either the *Devel* Flatpak build file or the regular one, then press the **Run** button.

## License

FlameGradia is licensed under the [GNU General Public License v3](COPYING), like Gradia.

This project follows the [GNOME Code of Conduct](CODE_OF_CONDUCT.md).
