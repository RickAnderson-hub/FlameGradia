"""What the tests of the finished programs share. Needs the session of run-headless.py."""

import argparse
import functools
import os
import shutil
import struct
import subprocess
import sys
import time
import unittest
import zlib
from pathlib import Path

from gi.repository import Gio, GLib

HOME = Path.home()
SHOTS = HOME / 'Pictures/Screenshots'
PORTAL = ('org.freedesktop.portal.Desktop', '/org/freedesktop/portal/desktop', 'org.flamegradia.Test')
ENVIRONMENT = {**os.environ, 'GSETTINGS_BACKEND': 'keyfile'}
# Filled in from the command line
options = argparse.Namespace()


# Kept, because the compositor ends a session when its connection is gone
@functools.cache
def bus():
    return Gio.bus_get_sync(Gio.BusType.SESSION)


def portal(method, *args):
    parameters = GLib.Variant('(' + 's' * len(args) + ')', args) if args else None
    result = bus().call_sync(*PORTAL, method, parameters, None, Gio.DBusCallFlags.NONE, 5000, None)
    return result.unpack()


def settle(seconds):
    """Waits, and answers what arrives on the bus in the meantime."""
    wait_for(lambda: False, seconds)


def wait_for(condition, timeout=10):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        while GLib.MainContext.default().iteration(False):
            pass
        if condition():
            return True
        time.sleep(0.02)
    return False


def write_settings(*lines):
    path = HOME / '.config/glib-2.0/settings/keyfile'
    path.parent.mkdir(parents=True, exist_ok=True)
    group = options.id.replace('.Devel', '-devel').replace('.', '/')
    path.write_text('\n'.join([f'[{group}]', *lines, '']))


def png(width, height, color=lambda x, y: (0x40, 0x80, 0xc0)):
    """An image made without needing another library."""
    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
    rows = b''.join(b'\0' + b''.join(bytes(color(x, y)) for x in range(width)) for y in range(height))
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(rows)) + chunk(b'IEND', b''))


class AppTest(unittest.TestCase):
    """Starts the app with settings of its own, and stops it again."""

    settings = ("exit-method='none'",)  # Otherwise closing a window asks first
    screen = png(1280, 800)

    def setUp(self):
        (HOME / 'screen.png').write_bytes(self.screen)
        shutil.rmtree(SHOTS, ignore_errors=True)
        SHOTS.mkdir(parents=True)
        portal('Set', 'screenshot', 'ok')
        portal('Calls')
        self.started = []
        write_settings(*self.settings)

    def tearDown(self):
        for process in self.started:
            if process.poll() is None:
                process.terminate()
            process.communicate()

    def start(self, *args, stdin=subprocess.DEVNULL, env=ENVIRONMENT):
        process = subprocess.Popen([options.app, *args], stdin=stdin, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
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
        return self.finish(process)

    def finish(self, process):
        """Expects the app to end by itself, and returns what it logged."""
        self.assertTrue(wait_for(lambda: process.poll() is not None, 15), 'The app is still running')
        _, err = process.communicate()
        self.assertEqual(process.returncode, 0, err.decode())
        self.assertNotIn(b'CRITICAL', err)
        return err.decode()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('app')
    parser.add_argument('daemon')
    parser.add_argument('id')
    parser.add_argument('--installed', action='store_true')
    _, rest = parser.parse_known_args(namespace=options)
    # PyGObject's main loop warns about asyncio with every use
    unittest.main(argv=sys.argv[:1] + rest, warnings='ignore')
