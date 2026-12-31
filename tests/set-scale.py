#!/usr/bin/env python3
"""Sets the scale of every monitor of the compositor on this bus."""

import sys

from gi.repository import Gio, GLib

NAME = 'org.gnome.Mutter.DisplayConfig'
OBJECT = '/org/gnome/Mutter/DisplayConfig'
TEMPORARY, LOGICAL = 1, 1


def main():
    scale = float(sys.argv[1])
    bus = Gio.bus_get_sync(Gio.BusType.SESSION)

    def call(method, parameters=None):
        return bus.call_sync(NAME, OBJECT, NAME, method, parameters, None, Gio.DBusCallFlags.NONE, 5000, None).unpack()

    serial, monitors, _, _ = call('GetCurrentState')
    x = 0
    logical = []
    for index, ((connector, *_), modes, _) in enumerate(monitors):
        mode = next(m for m in modes if m[6].get('is-current'))
        logical.append((x, 0, scale, 0, index == 0, [(connector, mode[0], {})]))
        x += int(mode[1] / scale)
    call('ApplyMonitorsConfig', GLib.Variant('(uua(iiduba(ssa{sv}))a{sv})',
                                             (serial, TEMPORARY, logical, {'layout-mode': GLib.Variant('u', LOGICAL)})))


if __name__ == '__main__':
    main()
