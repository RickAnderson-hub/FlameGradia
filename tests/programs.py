#!/usr/bin/env python3
"""Runs the finished programs with their command line options. Needs the session of run-headless.py."""

import argparse
import os
import shutil
import subprocess
import sys
import time
import unittest
from pathlib import Path

import gi

gi.require_version('Gio', '2.0')
from gi.repository import Gio, GLib  # noqa: E402

HOME = Path.home()
SHOTS = HOME / 'Pictures/Screenshots'
PORTAL = ('org.freedesktop.portal.Desktop', '/org/freedesktop/portal/desktop', 'org.flamegradia.Test')
options = None


def bus():
    return Gio.bus_get_sync(Gio.BusType.SESSION)


def portal(method, *args):
    parameters = GLib.Variant('(' + 's' * len(args) + ')', args) if args else None
    result = bus().call_sync(*PORTAL, method, parameters, None, Gio.DBusCallFlags.NONE, 5000, None)
    return result.unpack()


def running(name):
    result = bus().call_sync('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'NameHasOwner',
                             GLib.Variant('(s)', (name,)), None, Gio.DBusCallFlags.NONE, 5000, None)
    return result.unpack()[0]


def owner(name):
    result = bus().call_sync('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus',
                             'GetConnectionUnixProcessID', GLib.Variant('(s)', (name,)), None, Gio.DBusCallFlags.NONE, 5000, None)
    return result.unpack()[0]


def wait_for(condition, timeout=10):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        if condition():
            return True
        time.sleep(0.05)
    return False


def write_settings(*lines):
    path = HOME / '.config/glib-2.0/settings/keyfile'
    path.parent.mkdir(parents=True, exist_ok=True)
    group = options.id.replace('.Devel', '-devel').replace('.', '/')
    path.write_text('\n'.join([f'[{group}]', *lines, '']))


def png(width, height):
    """A plain image, made without needing another library."""
    import struct
    import zlib

    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
    rows = (b'\0' + b'\x40\x80\xc0' * width) * height
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(rows)) + chunk(b'IEND', b''))


class Programs(unittest.TestCase):
    def setUp(self):
        (HOME / 'screen.png').write_bytes(png(1280, 800))
        shutil.rmtree(SHOTS, ignore_errors=True)
        SHOTS.mkdir(parents=True)
        portal('Set', 'screenshot', 'ok')
        portal('Calls')
        self.started = []
        # Otherwise closing a window asks first
        write_settings("exit-method='none'")

    def tearDown(self):
        for process in self.started:
            if process.poll() is None:
                process.terminate()
            process.communicate()

    def start(self, *args, stdin=subprocess.DEVNULL):
        process = subprocess.Popen([options.app, *args], stdin=stdin, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                   env={**os.environ, 'GSETTINGS_BACKEND': 'keyfile'})
        self.started.append(process)
        return process

    def windows(self):
        """How many windows the app has, asked through its D-Bus objects."""
        path = '/' + options.id.replace('.', '/').replace('-', '_') + '/window'
        try:
            xml = bus().call_sync(options.id, path, 'org.freedesktop.DBus.Introspectable', 'Introspect', None, None,
                                  Gio.DBusCallFlags.NONE, 5000, None).unpack()[0]
        except GLib.Error:
            return 0
        return len(Gio.DBusNodeInfo.new_for_xml(xml).nodes)

    def action(self, name, window=None):
        path = '/' + options.id.replace('.', '/').replace('-', '_') + (f'/window/{window}' if window else '')
        bus().call_sync(options.id, path, 'org.gtk.Actions', 'Activate', GLib.Variant('(sava{sv})', (name, [], {})),
                        None, Gio.DBusCallFlags.NONE, 5000, None)

    def close(self, process, window=1):
        self.action('quit', window)
        out, err = process.communicate(timeout=15)
        self.assertEqual(process.returncode, 0, err.decode())
        self.assertNotIn(b'CRITICAL', err)
        return err.decode()

    def test_help(self):
        out, _ = self.start('--help').communicate(timeout=15)
        self.assertIn(b'--screenshot[=MODE]', out)

    def test_opens_a_file(self):
        (HOME / 'one.png').write_bytes(png(200, 100))
        process = self.start(str(HOME / 'one.png'))
        self.assertTrue(wait_for(lambda: self.windows() == 1))
        # A second start hands its file to the first one
        second = self.start(str(HOME / 'one.png'))
        self.assertTrue(wait_for(lambda: self.windows() == 2))
        self.assertEqual(second.wait(10), 0)
        time.sleep(1)
        self.action('quit', 2)
        self.close(process, 1)

    def test_reads_standard_input(self):
        process = self.start(stdin=subprocess.PIPE)
        process.stdin.write(png(200, 100))
        process.stdin.close()
        process.stdin = None
        self.assertTrue(wait_for(lambda: self.windows() == 1))
        self.assertEqual(len(list((HOME / '.cache/flamegradia/stdin').glob('*.png'))), 1)
        time.sleep(1)
        self.close(process)

    def test_full_screenshot(self):
        process = self.start('--screenshot=FULL', '--delay=100')
        self.assertTrue(wait_for(lambda: self.windows() == 1))
        self.assertEqual(len(list(SHOTS.iterdir())), 1)
        time.sleep(1)
        self.close(process)

    def test_wrong_delay(self):
        process = self.start('--screenshot=FULL', '--delay=soon')
        self.assertTrue(wait_for(lambda: self.windows() == 1))
        time.sleep(1)
        self.assertIn('Invalid delay', self.close(process))

    def test_cancelled_screenshot(self):
        portal('Set', 'screenshot', 'cancelled')
        process = self.start('--screenshot=FULL')
        _, err = process.communicate(timeout=15)
        self.assertEqual(process.returncode, 1)
        self.assertIn(b'cancelled or failed', err)

    def test_refused_screenshot(self):
        portal('Set', 'screenshot', 'refused')
        process = self.start('--screenshot=FULL')
        # Stays open and asks for the permission
        self.assertTrue(wait_for(lambda: self.windows() == 1))
        self.assertIsNone(process.poll())

    def test_overlay(self):
        for arguments in (['--screenshot'], ['--screenshot=OVERLAY', '--delay=50']):
            process = self.start(*arguments)
            self.assertTrue(wait_for(lambda: self.windows() == 1), arguments)
            self.assertTrue(wait_for(lambda: any(SHOTS.iterdir())))
            process.terminate()
            process.wait(10)
            shutil.rmtree(SHOTS)
            SHOTS.mkdir()

    def test_pinned_image(self):
        (HOME / 'pin.png').write_bytes(png(200, 100))
        process = self.start('--pin', str(HOME / 'pin.png'))
        self.assertEqual(process.stdout.readline(), b'GRADIA_PIN_READY\n')

    def test_missing_files(self):
        for argument, message in (('--pin', b'no files provided'), ('--ocr-file=/none.png', b'does not exist')):
            _, err = self.start(argument).communicate(timeout=15)
            self.assertIn(message, err)


class Daemon(unittest.TestCase):
    """The background service that listens for global shortcuts."""

    def start(self, *args):
        self.name = options.id + '.Daemon'
        process = subprocess.Popen([options.daemon, *args], stdin=subprocess.DEVNULL,
                                   env={**os.environ, 'GSETTINGS_BACKEND': 'keyfile'})
        self.addCleanup(self.stop, process)
        self.assertTrue(wait_for(lambda: running(self.name)))
        time.sleep(0.3)
        return process

    def stop(self, process):
        if process.poll() is None:
            process.terminate()
        process.wait()

    def set_shortcuts(self, screenshot, overlay):
        bus().call_sync(self.name, '/be/alexandervanhee/gradia/Daemon', self.name, 'SetShortcuts',
                        GLib.Variant('(bb)', (screenshot, overlay)), None, Gio.DBusCallFlags.NONE, 5000, None)

    def setUp(self):
        portal('Calls')

    def test_binds_what_was_asked(self):
        for arguments, expected, other in ((['--overlay'], 'screenshot-overlay', 'screenshot-full'),
                                           (['--screenshot'], 'screenshot-full', 'screenshot-overlay')):
            process = self.start(*arguments)
            self.assertTrue(wait_for(lambda: self.collect('BindShortcuts')))
            self.assertIn(expected, self.calls)
            self.assertNotIn(other, self.calls)
            # Switching everything off ends it
            self.set_shortcuts(False, False)
            self.assertEqual(process.wait(10), 0)

    calls = ''

    def collect(self, wanted):
        self.calls = '\n'.join(portal('Calls')[0])
        return wanted in self.calls

    def test_only_runs_once(self):
        self.start('--overlay')
        self.assertEqual(subprocess.run([options.daemon, '--overlay'], timeout=10).returncode, 0)

    def test_unchanged_shortcuts(self):
        process = self.start('--overlay')
        self.set_shortcuts(False, True)
        time.sleep(0.3)
        self.assertIsNone(process.poll())

    def test_shortcuts_start_the_app(self):
        if not options.installed:
            self.skipTest('The daemon only starts an installed app')
        # The app tells the daemon its settings, which would stop it with the shortcuts off
        write_settings('run-in-background=true', 'overlay-shortcut=true')
        process = self.start('--overlay', '--screenshot')
        portal('Set', 'screenshot', 'cancelled')
        for shortcut in ('screenshot-full', 'screenshot', 'screenshot-overlay'):
            portal('Calls')
            portal('Activate', shortcut)
            self.assertTrue(wait_for(lambda: self.collect('Screenshot ')), shortcut)
            # The overlay is asked for before the app has its name on the bus
            if shortcut != 'screenshot-full':
                self.assertTrue(wait_for(lambda: running(options.id)))
            self.assertTrue(wait_for(lambda: not running(options.id)))
        # New shortcuts restart it as the same process
        self.set_shortcuts(True, False)
        self.assertTrue(wait_for(lambda: self.collect('BindShortcuts')))
        self.assertNotIn('screenshot-overlay', self.calls)
        self.assertEqual(owner(self.name), process.pid)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('app')
    parser.add_argument('daemon')
    parser.add_argument('id')
    parser.add_argument('--installed', action='store_true')
    options, rest = parser.parse_known_args()
    unittest.main(argv=sys.argv[:1] + rest)
