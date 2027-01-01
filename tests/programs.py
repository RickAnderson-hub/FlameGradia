#!/usr/bin/env python3
"""Runs the finished programs with their command line options. Needs the session of run-headless.py."""

import shutil
import subprocess
import time
import unittest

from gi.repository import Gio, GLib

from desktop import ENVIRONMENT, HOME, SHOTS, AppTest, bus, main, options, png, portal, wait_for, write_settings


def running(name):
    result = bus().call_sync('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'NameHasOwner',
                             GLib.Variant('(s)', (name,)), None, Gio.DBusCallFlags.NONE, 5000, None)
    return result.unpack()[0]


def owner(name):
    result = bus().call_sync('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus',
                             'GetConnectionUnixProcessID', GLib.Variant('(s)', (name,)), None, Gio.DBusCallFlags.NONE, 5000, None)
    return result.unpack()[0]


class Programs(AppTest):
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

    def test_locked_screen(self):
        xml = """<node><interface name="org.gnome.ScreenSaver">
          <method name="GetActive"><arg type="b" direction="out"/></method></interface></node>"""
        asked = []

        def on_call(connection, sender, path, interface, method, parameters, invocation):
            asked.append(method)
            invocation.return_value(GLib.Variant('(b)', (True,)))

        shield = 'org.gnome.Shell.ScreenShield'
        registration = bus().register_object('/org/gnome/ScreenSaver', Gio.DBusNodeInfo.new_for_xml(xml).interfaces[0],
                                             on_call, None, None)
        name = Gio.bus_own_name_on_connection(bus(), shield, Gio.BusNameOwnerFlags.NONE, None, None)
        try:
            self.assertTrue(wait_for(lambda: running(shield)))
            for argument in ('--screenshot', '--screenshot=FULL'):
                self.finish(self.start(argument))
            self.assertEqual(asked, ['GetActive'] * 2)
            self.assertFalse([call for call in portal('Calls')[0] if call.startswith('Screenshot')])
        finally:
            Gio.bus_unown_name(name)
            bus().unregister_object(registration)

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
                                   env=ENVIRONMENT)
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
    main()
