#!/usr/bin/env python3
"""Runs a command in a desktop session of its own, away from the user's session.

The session has a private D-Bus, home folder, compositor and desktop portal, no hardware sound and,
where the system allows it, no network. Exits with 77, which Meson counts as skipped, when a
program it needs is missing.
"""

import argparse
import ctypes
import fcntl
import os
import shutil
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import time
from pathlib import Path

SKIP = 77
HERE = Path(__file__).resolve().parent
WAYLAND = 'flamegradia-test'
# No service folders, so nothing from the real desktop can be started on this bus
BUS_CONFIG = """<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <listen>unix:path={path}</listen>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
"""
# Everything else is dropped, above all the addresses of the user's own display and bus
KEPT = ('PATH', 'LD_LIBRARY_PATH', 'XDG_DATA_DIRS', 'GI_TYPELIB_PATH', 'GSETTINGS_SCHEMA_DIR', 'LIBGL_ALWAYS_SOFTWARE',
        'GSK_RENDERER', 'G_TEST_SRCDIR', 'G_TEST_BUILDDIR', 'MALLOC_PERTURB_', 'GCOV_PREFIX', 'GCOV_PREFIX_STRIP')


def leave_network():
    """Moves into a network of its own, with only a loopback device."""
    uid, gid = os.getuid(), os.getgid()
    libc = ctypes.CDLL(None, use_errno=True)
    if libc.unshare(0x10000000 | 0x40000000) != 0:  # CLONE_NEWUSER | CLONE_NEWNET
        return False
    Path('/proc/self/setgroups').write_text('deny')
    Path('/proc/self/uid_map').write_text(f'{uid} {uid} 1')
    Path('/proc/self/gid_map').write_text(f'{gid} {gid} 1')
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        fcntl.ioctl(s, 0x8914, struct.pack('16sh22x', b'lo', 0x1 | 0x40))  # SIOCSIFFLAGS, IFF_UP | IFF_RUNNING
    return True


def private_environment(root):
    env = {name: os.environ[name] for name in KEPT if name in os.environ}
    folders = {'HOME': 'home', 'XDG_RUNTIME_DIR': 'run', 'XDG_CONFIG_HOME': 'home/.config',
               'XDG_CACHE_HOME': 'home/.cache', 'XDG_DATA_HOME': 'home/.local/share', 'TMPDIR': 'tmp'}
    for name, folder in folders.items():
        path = root / folder
        path.mkdir(mode=0o700, parents=True, exist_ok=True)
        env[name] = str(path)
    (root / 'home/Pictures/Screenshots').mkdir(parents=True)
    (root / 'home/.config/user-dirs.dirs').write_text('XDG_PICTURES_DIR="$HOME/Pictures"\n')
    env.setdefault('XDG_DATA_DIRS', '/usr/local/share:/usr/share')
    env.update({
        'LC_ALL': 'C.UTF-8',
        'LANGUAGE': 'en',
        'GSETTINGS_BACKEND': 'memory',
        'GTK_A11Y': 'none',
        'GIO_USE_VFS': 'local',
        'GIO_USE_VOLUME_MONITOR': 'unix',
        'GDK_BACKEND': 'wayland',
        'XDG_CURRENT_DESKTOP': 'GNOME',
        'NO_AT_BRIDGE': '1',
    })
    return env


def wait_for(condition, what, timeout=20):
    end = time.monotonic() + timeout
    while not condition():
        if time.monotonic() > end:
            raise TimeoutError(f'{what} did not start')
        time.sleep(0.02)


def stop(process):
    if process.poll() is None:
        process.send_signal(signal.SIGTERM)
        try:
            process.wait(5)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()


def run(args, root):
    offline = leave_network()
    env = private_environment(root)
    if not args.own_dialogs:
        # File dialogs and links then go to the fake portal instead of real programs
        env['GDK_DEBUG'] = 'portals'
    if offline:
        env['FLAMEGRADIA_TEST_OFFLINE'] = '1'
    bus_path = root / 'run/bus'
    config = root / 'bus.conf'
    config.write_text(BUS_CONFIG.format(path=bus_path))
    env['DBUS_SESSION_BUS_ADDRESS'] = f'unix:path={bus_path}'
    log = open(root / 'session.log', 'w')
    started = []

    def start(command):
        started.append(subprocess.Popen(command, env=env, stdin=subprocess.DEVNULL, stdout=log, stderr=log))

    code = 1
    try:
        start(['dbus-daemon', f'--config-file={config}', '--nofork'])
        wait_for(bus_path.exists, 'The D-Bus daemon')
        start([sys.executable, str(HERE / 'fake-portal.py'), str(root / 'portal-ready')])
        wait_for((root / 'portal-ready').exists, 'The fake portal')
        if args.monitor:
            command = ['mutter', '--headless', '--wayland', '--no-x11', f'--wayland-display={WAYLAND}']
            for monitor in args.monitor:
                command += ['--virtual-monitor', monitor]
            start(command)
            wait_for((root / 'run' / WAYLAND).exists, 'The compositor')
            env['WAYLAND_DISPLAY'] = WAYLAND
            if args.scale != 1:
                subprocess.run([sys.executable, str(HERE / 'set-scale.py'), str(args.scale)], env=env, check=True)
        code = subprocess.run(args.command, env=env, stdin=subprocess.DEVNULL).returncode
    except (TimeoutError, subprocess.CalledProcessError) as e:
        print(e, file=sys.stderr)
    finally:
        for process in reversed(started):
            stop(process)
        log.close()
        if code not in (0, SKIP):
            print('--- Log of the session ---', file=sys.stderr)
            print((root / 'session.log').read_text()[-6000:], file=sys.stderr)
    return code if code >= 0 else 128 - code


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--monitor', action='append', default=[], metavar='WxH', help='adds a monitor to the compositor')
    parser.add_argument('--scale', type=float, default=1)
    parser.add_argument('--own-dialogs', action='store_true',
                        help="uses GTK's file dialogs. Cancelling a dialog of the portal freezes GTK 4.24.")
    parser.add_argument('command', nargs=argparse.REMAINDER)
    args = parser.parse_args()
    if args.command[:1] == ['--']:
        args.command = args.command[1:]

    needed = ['dbus-daemon'] + (['mutter'] if args.monitor else [])
    missing = [name for name in needed if shutil.which(name) is None]
    try:
        import gi  # noqa: F401
    except ImportError:
        missing.append('PyGObject')
    if missing:
        print(f'Skipped, not installed: {", ".join(missing)}')
        return SKIP

    # Sockets have a short limit on the length of their path, so this cannot be inside the build folder
    root = Path(tempfile.mkdtemp(prefix='flamegradia-', dir='/tmp'))
    try:
        return run(args, root)
    finally:
        shutil.rmtree(root, ignore_errors=True)


if __name__ == '__main__':
    sys.exit(main())
