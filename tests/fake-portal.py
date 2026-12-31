#!/usr/bin/env python3
"""Stands in for the desktop portal. The tests choose its answers through org.flamegradia.Test."""

import os
import shutil
import sys
from pathlib import Path

from gi.repository import Gio, GLib

PATH = '/org/freedesktop/portal/desktop'
PORTAL = 'org.freedesktop.portal.'
OK, CANCELLED, REFUSED = 0, 1, 2

XML = """<node>
<interface name="org.flamegradia.Test">
  <method name="Set"><arg type="s" direction="in"/><arg type="s" direction="in"/></method>
  <method name="Calls"><arg type="as" direction="out"/></method>
  <method name="Activate"><arg type="s" direction="in"/></method>
</interface>
<interface name="org.freedesktop.host.portal.Registry">
  <method name="Register"><arg type="s" direction="in"/><arg type="a{sv}" direction="in"/></method>
</interface>
<interface name="org.freedesktop.portal.Screenshot">
  <method name="Screenshot"><arg type="s" direction="in"/><arg type="a{sv}" direction="in"/><arg type="o" direction="out"/></method>
  <property name="version" type="u" access="read"/>
</interface>
<interface name="org.freedesktop.portal.FileChooser">
  <method name="OpenFile"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="a{sv}" direction="in"/><arg type="o" direction="out"/></method>
  <method name="SaveFile"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="a{sv}" direction="in"/><arg type="o" direction="out"/></method>
  <property name="version" type="u" access="read"/>
</interface>
<interface name="org.freedesktop.portal.OpenURI">
  <method name="OpenURI"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="a{sv}" direction="in"/><arg type="o" direction="out"/></method>
  <method name="OpenFile"><arg type="s" direction="in"/><arg type="h" direction="in"/><arg type="a{sv}" direction="in"/><arg type="o" direction="out"/></method>
  <method name="OpenDirectory"><arg type="s" direction="in"/><arg type="h" direction="in"/><arg type="a{sv}" direction="in"/><arg type="o" direction="out"/></method>
  <property name="version" type="u" access="read"/>
</interface>
<interface name="org.freedesktop.portal.Background">
  <method name="RequestBackground"><arg type="s" direction="in"/><arg type="a{sv}" direction="in"/><arg type="o" direction="out"/></method>
  <property name="version" type="u" access="read"/>
</interface>
<interface name="org.freedesktop.portal.GlobalShortcuts">
  <method name="CreateSession"><arg type="a{sv}" direction="in"/><arg type="o" direction="out"/></method>
  <method name="BindShortcuts"><arg type="o" direction="in"/><arg type="a(sa{sv})" direction="in"/><arg type="s" direction="in"/><arg type="a{sv}" direction="in"/><arg type="o" direction="out"/></method>
  <signal name="Activated"><arg type="o"/><arg type="s"/><arg type="t"/><arg type="a{sv}"/></signal>
  <property name="version" type="u" access="read"/>
</interface>
<interface name="org.freedesktop.portal.Settings">
  <method name="ReadAll"><arg type="as" direction="in"/><arg type="a{sa{sv}}" direction="out"/></method>
  <method name="Read"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="out"/></method>
  <method name="ReadOne"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="out"/></method>
  <signal name="SettingChanged"><arg type="s"/><arg type="s"/><arg type="v"/></signal>
  <property name="version" type="u" access="read"/>
</interface>
</node>"""


class Portal:
    def __init__(self, bus):
        self.bus = bus
        self.answers = {}
        self.calls = []
        self.waiting = []
        self.shots = 0
        for interface in Gio.DBusNodeInfo.new_for_xml(XML).interfaces:
            bus.register_object(PATH, interface, self.on_call, self.on_get, None)

    def on_get(self, bus, sender, path, interface, name):
        return GLib.Variant('u', 5)

    def on_call(self, bus, sender, path, interface, method, parameters, invocation):
        args = parameters.unpack()
        if interface == 'org.flamegradia.Test':
            return self.on_test_call(method, args, invocation)
        if interface == PORTAL + 'Settings':
            if method == 'ReadAll':
                return invocation.return_value(GLib.Variant('(a{sa{sv}})', ({},)))
            return invocation.return_dbus_error('org.freedesktop.portal.Error.NotFound', 'Requested setting not found')

        self.calls.append(' '.join([method] + [str(a) for a in args]))
        if method == 'Register':
            return invocation.return_value(None)
        options = args[-1]
        token = options.get('handle_token', 'none')
        request = f'{PATH}/request/{sender[1:].replace(".", "_")}/{token}'
        invocation.return_value(GLib.Variant('(o)', (request,)))
        # Two interfaces have a method called OpenFile
        answer = self.on_open if interface == PORTAL + 'OpenURI' else getattr(self, 'on_' + method.lower())
        # The caller only listens once it has the reply
        GLib.timeout_add(20, lambda: answer(lambda *response: self.respond(sender, request, *response), args) and False)

    def on_test_call(self, method, args, invocation):
        if method == 'Set':
            self.answers[args[0]] = args[1]
            if args[0] == 'screenshot' and args[1] != 'wait':
                waiting, self.waiting = self.waiting, []
                for respond in waiting:
                    self.on_screenshot(respond, None)
            invocation.return_value(None)
        elif method == 'Calls':
            calls, self.calls = self.calls, []
            invocation.return_value(GLib.Variant('(as)', (calls,)))
        else:
            self.bus.emit_signal(None, PATH, PORTAL + 'GlobalShortcuts', 'Activated',
                                 GLib.Variant('(osta{sv})', (PATH + '/session/test', args[0], 0,
                                                             {'activation_token': GLib.Variant('s', 'test-token')})))
            invocation.return_value(None)

    def respond(self, sender, request, code, results=None):
        self.bus.emit_signal(sender, request, PORTAL + 'Request', 'Response',
                             GLib.Variant('(ua{sv})', (code, results or {})))

    def on_screenshot(self, respond, args):
        answer = self.answers.get('screenshot', 'ok')
        if answer == 'wait':
            self.waiting.append(respond)
        elif answer == 'refused':
            respond(REFUSED)
        elif answer == 'cancelled':
            respond(CANCELLED)
        else:
            self.shots += 1
            target = Path.home() / f'Pictures/Screenshots/Screenshot-{self.shots}.png'
            if answer == 'broken':
                target.write_text('not an image')
            else:
                shutil.copy(Path.home() / 'screen.png', target)
            respond(OK, {'uri': GLib.Variant('s', target.as_uri())})

    def choose(self, respond, path):
        if path:
            respond(OK, {'uris': GLib.Variant('as', [Path(path).as_uri()])})
        else:
            respond(CANCELLED)

    def on_openfile(self, respond, args):
        self.choose(respond, self.answers.get('open'))

    def on_savefile(self, respond, args):
        self.choose(respond, self.answers.get('save'))

    def on_open(self, respond, args):
        respond(OK)

    def on_requestbackground(self, respond, args):
        granted = self.answers.get('background', 'ok') == 'ok'
        respond(OK, {'background': GLib.Variant('b', granted), 'autostart': GLib.Variant('b', granted)})

    def on_createsession(self, respond, args):
        respond(OK, {'session_handle': GLib.Variant('s', PATH + '/session/test')})

    def on_bindshortcuts(self, respond, args):
        respond(OK)


def main():
    ready = Path(sys.argv[1])
    Gio.bus_own_name(Gio.BusType.SESSION, PORTAL + 'Desktop', Gio.BusNameOwnerFlags.NONE,
                     lambda bus, name: Portal(bus), lambda bus, name: ready.touch(), lambda bus, name: os._exit(1))
    GLib.MainLoop().run()


if __name__ == '__main__':
    main()
