#!/usr/bin/env python3
"""Uses the finished app as a person would, and only looks at what comes out: files, the clipboard and the exit code.

The pointer, the keys and the clipboard go through the compositor. Needs the session of run-headless.py.
"""

import os
import subprocess

import gi

gi.require_version('GdkPixbuf', '2.0')
from gi.repository import GdkPixbuf, Gio, GLib  # noqa: E402

from desktop import ENVIRONMENT, HOME, SHOTS, AppTest, bus, main, options, png, portal, settle, wait_for  # noqa: E402

KEYS = {'Return': 0xff0d, 'Escape': 0xff1b, 'Tab': 0xff09, 'Up': 0xff52, 'Right': 0xff53,
        'Shift': 0xffe1, 'Ctrl': 0xffe3, 'Super': 0xffeb}
RED, GREEN, BLUE, YELLOW = (200, 30, 30), (30, 160, 30), (30, 30, 200), (220, 220, 30)
WIDTH, HEIGHT = 1280, 800


def quarters(x, y):
    """Gives each quarter of a monitor a color of its own, so that a picture shows where it was taken."""
    x %= WIDTH
    if y < HEIGHT / 2:
        return RED if x < WIDTH / 2 else GREEN
    return BLUE if x < WIDTH / 2 else YELLOW


class Desktop:
    """The person in front of the screen."""

    NAME = 'org.gnome.Mutter.RemoteDesktop'

    def __init__(self):
        self.session = self.call('/org/gnome/Mutter/RemoteDesktop', self.NAME, 'CreateSession')[0]
        self.offered = None
        bus().signal_subscribe(self.NAME, self.NAME + '.Session', 'SelectionTransfer', self.session, None,
                               Gio.DBusSignalFlags.NONE, self.on_transfer)
        self.send('Start')
        self.send('EnableClipboard', '(a{sv})', {})
        self.x = self.y = 0
        self.send('NotifyPointerMotionRelative', '(dd)', -100000, -100000)
        # The compositor only has a keyboard to focus after its first key
        self.key('Shift')

    def call(self, path, interface, method, parameters=None):
        return bus().call_sync(self.NAME, path, interface, method, parameters, None, Gio.DBusCallFlags.NONE, 5000, None).unpack()

    def send(self, method, signature=None, *args):
        return self.call(self.session, self.NAME + '.Session', method, GLib.Variant(signature, args) if signature else None)

    def move(self, x, y):
        self.send('NotifyPointerMotionRelative', '(dd)', x - self.x, y - self.y)
        self.x, self.y = x, y
        settle(0.03)

    def drag(self, x0, y0, x1, y1):
        self.move(x0, y0)
        self.send('NotifyPointerButton', '(ib)', 0x110, True)
        for i in range(1, 5):
            self.move(x0 + (x1 - x0) * i / 4, y0 + (y1 - y0) * i / 4)
        self.send('NotifyPointerButton', '(ib)', 0x110, False)
        settle(0.1)

    def key(self, keys):
        """Presses one key, or several together, such as Ctrl+s."""
        codes = [KEYS.get(name) or ord(name) for name in keys.split('+')]
        for code in codes:
            self.send('NotifyKeyboardKeysym', '(ub)', code, True)
            settle(0.03)
        for code in reversed(codes):
            self.send('NotifyKeyboardKeysym', '(ub)', code, False)
            settle(0.03)

    def pasted(self, kind):
        """What another app would get when pasting now."""
        try:
            reply, files = bus().call_with_unix_fd_list_sync(
                self.NAME, self.session, self.NAME + '.Session', 'SelectionRead', GLib.Variant('(s)', (kind,)),
                None, Gio.DBusCallFlags.NONE, 5000, None, None)
        except GLib.Error:
            return b''
        pipe = files.get(reply.unpack()[0])
        os.set_blocking(pipe, True)
        with os.fdopen(pipe, 'rb') as file:
            return file.read()

    def copy(self, kind, data):
        """Copies something in another app."""
        self.offered = data
        self.send('SetSelection', '(a{sv})', {'mime-types': GLib.Variant('as', [kind])})

    def on_transfer(self, connection, sender, path, interface, signal, parameters):
        serial = parameters.unpack()[1]
        reply, files = bus().call_with_unix_fd_list_sync(
            self.NAME, self.session, self.NAME + '.Session', 'SelectionWrite', GLib.Variant('(u)', (serial,)),
            None, Gio.DBusCallFlags.NONE, 5000, None, None)
        with os.fdopen(files.get(reply.unpack()[0]), 'wb') as file:
            file.write(self.offered)
        self.send('SelectionWriteDone', '(ub)', serial, True)


class Picture:
    def __init__(self, data):
        loader = GdkPixbuf.PixbufLoader()
        loader.write(data)
        loader.close()
        self.pixbuf = loader.get_pixbuf()
        self.size = self.pixbuf.get_width(), self.pixbuf.get_height()
        self.bytes = self.pixbuf.get_pixels()
        if self.pixbuf.get_has_alpha() and set(self.bytes[3::4]) != {255}:
            raise AssertionError('Part of the picture is see-through')

    def at(self, x, y):
        start = y * self.pixbuf.get_rowstride() + x * self.pixbuf.get_n_channels()
        return tuple(self.bytes[start:start + 3])

    def changed(self, original):
        """The edges of the part that differs from what a function gives for each pixel."""
        points = [(x, y) for y in range(self.size[1]) for x in range(self.size[0]) if self.at(x, y) != original(x, y)]
        if not points:
            return None
        xs, ys = zip(*points)
        return min(xs), min(ys), max(xs), max(ys)


class Journey(AppTest):
    screen = png(WIDTH, HEIGHT, quarters)

    @classmethod
    def setUpClass(cls):
        cls.desktop = Desktop()

    @classmethod
    def tearDownClass(cls):
        cls.desktop.send('Stop')

    def setUp(self):
        super().setUp()
        self.saved = HOME / 'saved.png'
        self.saved.unlink(missing_ok=True)
        portal('Set', 'save', str(self.saved))
        self.desktop.copy('text/plain', b'before')

    def open(self, *args, windows=1, **kwargs):
        process = self.start(*args, **kwargs)
        self.assertTrue(wait_for(lambda: self.windows() == windows), 'No window opened')
        # Mutter zooms a new window in, and the picture is still loading
        settle(1.5)
        return process

    def open_editor(self, *args, **kwargs):
        process = self.open(*args, **kwargs)
        self.desktop.key('Super+Up')
        settle(1)
        return process

    def select(self, x0, y0, x1, y1):
        self.desktop.drag(x0, y0, x1, y1)
        settle(0.2)

    def saved_picture(self):
        self.assertTrue(wait_for(lambda: self.saved.exists() and self.saved.stat().st_size > 0), 'Nothing was saved')
        return Picture(self.saved.read_bytes())

    def copied_picture(self):
        self.assertTrue(wait_for(lambda: self.desktop.pasted('image/png')), 'Nothing was copied')
        return Picture(self.desktop.pasted('image/png'))

    def assert_near(self, actual, expected, distance):
        self.assertIsNotNone(actual, 'Nothing changed')
        for a, b in zip(actual, expected, strict=True):
            self.assertLessEqual(abs(a - b), distance, f'{actual} is not close to {expected}')


class Overlay(Journey):
    # From the red quarter into the other three
    AREA = (440, 250, 840, 550)

    def assert_area(self, picture):
        self.assertEqual(picture.size, (400, 300))
        self.assertEqual([picture.at(5, 5), picture.at(394, 5), picture.at(5, 294), picture.at(394, 294)],
                         [RED, GREEN, BLUE, YELLOW])

    def drawn(self, picture):
        return picture.changed(lambda x, y: quarters(x + self.AREA[0], y + self.AREA[1]))

    def test_draw_and_save(self):
        process = self.open('--screenshot')
        self.select(*self.AREA)
        self.desktop.key('r')
        self.desktop.drag(500, 300, 700, 450)
        self.desktop.key('Ctrl+s')
        self.finish(process)
        picture = self.saved_picture()
        self.assert_area(picture)
        self.assert_near(self.drawn(picture), (60, 50, 260, 200), 6)
        # A rectangle is hollow
        self.assertEqual(picture.at(100, 100), RED)
        self.assertEqual(list(SHOTS.iterdir()), [])

    def test_copy_and_paste(self):
        process = self.open('--screenshot')
        self.select(*self.AREA)
        self.desktop.key('Return')
        picture = self.copied_picture()
        self.assert_area(picture)
        self.assertIsNone(self.drawn(picture))
        self.assertEqual(list(SHOTS.iterdir()), [])
        # The picture has to stay available until something else is copied
        settle(1)
        self.assertIsNone(process.poll())
        self.desktop.copy('text/plain', b'something else')
        self.finish(process)

    def test_undone_annotation(self):
        process = self.open('--screenshot')
        self.select(*self.AREA)
        self.desktop.key('r')
        self.desktop.drag(500, 300, 700, 450)
        self.desktop.key('Ctrl+z')
        self.desktop.key('Ctrl+s')
        self.finish(process)
        self.assertIsNone(self.drawn(self.saved_picture()))

    def test_adjust_with_keys(self):
        process = self.open('--screenshot')
        self.select(*self.AREA)
        for _ in range(3):
            self.desktop.key('Right')
        self.desktop.key('Shift+Right')
        self.desktop.key('Ctrl+s')
        self.finish(process)
        picture = self.saved_picture()
        self.assertEqual(picture.size, (401, 300))
        self.assertIsNone(picture.changed(lambda x, y: quarters(x + 443, y + 250)))

    def test_cancel(self):
        process = self.open('--screenshot')
        self.select(*self.AREA)
        self.desktop.key('Escape')
        self.finish(process)
        self.assertEqual(list(SHOTS.iterdir()), [])
        self.assertFalse(self.saved.exists())
        self.assertEqual(self.desktop.pasted('image/png'), b'')

    def test_continue_in_editor(self):
        process = self.open('--screenshot')
        self.select(*self.AREA)
        self.desktop.key('r')
        self.desktop.drag(500, 300, 700, 450)
        self.desktop.key('Ctrl+o')
        settle(2)
        self.assertEqual(self.windows(), 1)
        self.desktop.key('Ctrl+s')
        picture = self.saved_picture()
        self.assert_area(picture)
        self.assert_near(self.drawn(picture), (60, 50, 260, 200), 6)
        self.desktop.key('Ctrl+q')
        self.finish(process)


class SecondMonitor(Journey):
    screen = png(2 * WIDTH, HEIGHT, lambda x, y: quarters(x, y) if x >= WIDTH else (90, 90, 90))

    def test_save(self):
        process = self.open('--screenshot', windows=2)
        self.select(WIDTH + 600, 350, WIDTH + 700, 450)
        self.desktop.key('Ctrl+s')
        self.finish(process)
        picture = self.saved_picture()
        self.assertEqual(picture.size, (100, 100))
        self.assertIsNone(picture.changed(lambda x, y: quarters(x + 600, y + 350)))

    def test_save_across_both(self):
        process = self.open('--screenshot', windows=2)
        self.select(WIDTH - 200, 350, WIDTH + 300, 450)
        self.desktop.key('Ctrl+s')
        self.finish(process)
        picture = self.saved_picture()
        self.assertEqual(picture.size, (500, 100))
        self.assertIsNone(picture.changed(lambda x, y: quarters(x - 200, y + 350) if x >= 200 else (90, 90, 90)))


class Editor(Journey):
    def setUp(self):
        super().setUp()
        self.original = HOME / 'original.png'
        self.original.write_bytes(png(800, 500))

    def plain(self, x, y):
        return 0x40, 0x80, 0xc0

    def test_draw_and_save(self):
        process = self.open_editor(str(self.original))
        before = self.original.read_bytes()
        self.desktop.key('r')
        self.desktop.drag(690, 300, 890, 500)
        self.desktop.key('Ctrl+s')
        picture = self.saved_picture()
        self.assertEqual(picture.size, (800, 500))
        # The picture is centered next to the sidebar, so the square is in its middle
        left, top, right, bottom = picture.changed(self.plain)
        self.assert_near(((left + right) / 2, (top + bottom) / 2, right - left), (400, 250, bottom - top), 6)
        self.assertEqual(self.original.read_bytes(), before)
        self.desktop.key('Ctrl+q')
        self.finish(process)

    def test_paste_from_another_app(self):
        process = self.open_editor()
        self.desktop.copy('image/png', png(320, 200, lambda x, y: RED if x < 160 else BLUE))
        self.desktop.key('Ctrl+v')
        settle(1.5)
        self.desktop.key('Ctrl+s')
        picture = self.saved_picture()
        self.assertEqual(picture.size, (320, 200))
        self.assertIsNone(picture.changed(lambda x, y: RED if x < 160 else BLUE))
        self.desktop.key('Ctrl+q')
        self.finish(process)

    def test_first_upload(self):
        """Chooses GoFile with the keyboard. A stand-in for curl keeps what would have been sent."""
        tools = HOME / 'tools'
        tools.mkdir(exist_ok=True)
        (tools / 'curl').write_text('''#!/bin/sh
for argument; do case "$argument" in file=@*) cp "${argument#file=@}" "$HOME/sent.png" ;; esac; done
echo '{ "status": "ok", "data": { "downloadPage": "https://gofile.io/d/abc123" } }'
''')
        (tools / 'curl').chmod(0o755)
        process = self.open_editor(str(self.original), env={**ENVIRONMENT, 'PATH': f'{tools}:{ENVIRONMENT["PATH"]}'})
        self.desktop.key('Ctrl+m')
        settle(1)
        # GoFile and Select have the focus when their pages open, and Cancel when it asks whether to upload
        for keys in (['Return'], ['Return'], ['Tab', 'Return']):
            for key in keys:
                self.desktop.key(key)
            settle(1)
        self.assertTrue(wait_for(lambda: self.desktop.pasted('text/plain') not in (b'before', b'')), 'No link was copied')
        self.assertEqual(self.desktop.pasted('text/plain'), b'https://gofile.io/d/abc123')
        picture = Picture((HOME / 'sent.png').read_bytes())
        self.assertEqual(picture.size, (800, 500))
        self.assertIsNone(picture.changed(self.plain))
        self.desktop.key('Ctrl+q')
        self.finish(process)


class Shortcut(Journey):
    settings = ("exit-method='none'", 'overlay-shortcut=true')

    def test_shortcut_to_clipboard(self):
        """From the global shortcut, through the background service, to a copied picture."""
        if not options.installed:
            self.skipTest('The daemon only starts an installed app')
        daemon = subprocess.Popen([options.daemon, '--overlay'], stdin=subprocess.DEVNULL, env=ENVIRONMENT)
        self.addCleanup(daemon.wait)
        self.addCleanup(daemon.terminate)
        self.assertTrue(wait_for(lambda: 'BindShortcuts' in '\n'.join(portal('Calls')[0])))
        portal('Activate', 'screenshot-overlay')
        self.assertTrue(wait_for(lambda: self.windows() == 1), 'No overlay opened')
        settle(1.5)
        self.select(600, 350, 700, 450)
        self.desktop.key('Return')
        picture = self.copied_picture()
        self.assertEqual(picture.size, (100, 100))
        self.assertIsNone(picture.changed(lambda x, y: quarters(x + 600, y + 350)))
        self.desktop.copy('text/plain', b'something else')
        self.assertTrue(wait_for(lambda: self.windows() == 0))


if __name__ == '__main__':
    main()
