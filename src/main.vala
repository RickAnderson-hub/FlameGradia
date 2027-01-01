string? take_startup_screenshot (Xdp.ScreenshotFlags flags, int delay_ms, out bool refused) {
    var failed = false;
    var loop = new MainLoop ();
    string? result = null;

    SourceFunc start = () => {
        try {
            var portal = new Xdp.Portal.initable_new ();
            portal.take_screenshot.begin (null, flags, null, (obj, res) => {
                try {
                    var uri = portal.take_screenshot.end (res);
                    result = uri != null ? File.new_for_uri (uri).get_path () : null;
                    if (result == null)
                        printerr ("Screenshot failed: Failed to get local file path from URI\n");
                } catch (Error e) {
                    // The user cancelling is reported separately, so this is a missing permission
                    failed = e is IOError.FAILED;
                    printerr ("Screenshot failed: %s\n", e.message);
                }
                loop.quit ();
            });
        } catch (Error e) {
            printerr ("Screenshot failed: %s\n", e.message);
            loop.quit ();
        }
        return Source.REMOVE;
    };

    if (delay_ms > 0)
        Timeout.add (delay_ms, (owned) start);
    else
        start ();
    loop.run ();
    refused = failed;
    return result;
}

// Tells the portal who is asking, so that GNOME stores the screenshot permission for FlameGradia only.
// The registration belongs to the returned connection, which has to stay open during the capture.
DBusConnection? register_with_portal () {
    if (FileUtils.test ("/.flatpak-info", FileTest.EXISTS) || Environment.get_variable ("SNAP") != null)
        return null;
    DBusConnection? bus = null;
    try {
        bus = Bus.get_sync (BusType.SESSION);
        bus.call_sync ("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
                       "org.freedesktop.host.portal.Registry", "Register",
                       new Variant ("(sa{sv})", Config.APP_ID, null), null, DBusCallFlags.NONE, 1000);
    } catch (Error e) {
        info ("Could not register with the portal: %s", e.message);
    }
    return bus;
}

// The shortcut also works on the lock screen, where the overlay would wait behind it until the user is back
bool screen_locked () {
    try {
        var reply = Bus.get_sync (BusType.SESSION).call_sync (
            "org.gnome.Shell.ScreenShield", "/org/gnome/ScreenSaver", "org.gnome.ScreenSaver", "GetActive",
            null, new VariantType ("(b)"), DBusCallFlags.NO_AUTO_START, 1000);
        return reply.get_child_value (0).get_boolean ();
    } catch (Error e) {
        // Other desktops do not have this
        info ("Could not ask whether the screen is locked: %s", e.message);
        return false;
    }
}

int main (string[] args) {
    // Keeps glibc from raising the threshold, so freed image buffers go back to the system
    Malloc.set_option (Malloc.MMAP_THRESHOLD, 1024 * 1024);
    Intl.bindtextdomain (Config.GETTEXT_PACKAGE, Config.LOCALE_DIR);
    Intl.bind_textdomain_codeset (Config.GETTEXT_PACKAGE, "UTF-8");
    Intl.textdomain (Config.GETTEXT_PACKAGE);
    Environment.set_prgname ("flamegradia");

    string[] argv = args;
    string? mode = null;
    var delay = 0;
    foreach (var arg in args[1:args.length]) {
        if (arg.has_prefix ("--screenshot-file")) {
            continue;
        } else if (arg.has_prefix ("--screenshot")) {
            mode = Gd.App.screenshot_mode (arg);
        } else if (arg.has_prefix ("--delay")) {
            var parts = arg.split ("=", 2);
            if (parts.length == 2 && !int.try_parse (parts[1], out delay)) {
                printerr ("Invalid delay value. Using default of 0.\n");
                delay = 0;
            }
        }
    }

    if (mode != null && screen_locked ())
        return 0;

    if (mode == "FULL") {
        var bus = register_with_portal ();
        bool refused;
        var path = take_startup_screenshot (Xdp.ScreenshotFlags.NONE, delay, out refused);
        bus = null;
        if (refused) {
            argv += "--ask-permission=" + mode;
        } else if (path == null) {
            printerr ("Screenshot was cancelled or failed. Exiting.\n");
            return 1;
        }
        if (path != null)
            argv += "--screenshot-file=" + path;
    }

    var stdin_image = Gd.App.read_image_from_stdin ();
    if (stdin_image != null)
        argv += stdin_image;
    return new Gd.App () { capture_early = Gd.App.opens_overlay (mode) && delay <= 0 }.run (argv);
}
