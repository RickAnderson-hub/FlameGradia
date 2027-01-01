// Runs on settings that only exist in memory, see GSETTINGS_BACKEND in tests/meson.build
namespace Gd.Tests {
    private const string MEDIA_KEYS = "org.gnome.settings-daemon.plugins.media-keys";
    private const string OTHER = "/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0/";

    private class Desktop {
        public GLib.Settings media_keys = new GLib.Settings (MEDIA_KEYS);
        public GLib.Settings shell = new GLib.Settings ("org.gnome.shell.keybindings");

        public Desktop () {
            shell.reset ("show-screenshot-ui");
            media_keys.reset ("custom-keybindings");
            foreach (var key in new string[] { "name", "command", "binding", "enable-in-lockscreen" })
                entry (OTHER).reset (key);
        }

        public GLib.Settings entry (string path) {
            return new GLib.Settings.with_path (MEDIA_KEYS + ".custom-keybinding", path);
        }

        public void add_other (string name, string binding = "Print") {
            media_keys.set_strv ("custom-keybindings", { OTHER });
            entry (OTHER).set_string ("name", name);
            entry (OTHER).set_string ("command", "flameshot gui");
            entry (OTHER).set_string ("binding", binding);
        }

        public bool works_in_menus (string path) {
            return entry (path).get_boolean ("enable-in-lockscreen");
        }

        public bool shell_has_print () {
            return "Print" in shell.get_strv ("show-screenshot-ui");
        }
    }

    private void enable (PrintShortcut shortcut) {
        var done = false;
        shortcut.enable.begin (() => done = true);
        assert_true (wait_until (() => done));
    }

    private void disable (PrintShortcut shortcut) {
        var done = false;
        shortcut.disable.begin (() => done = true);
        assert_true (wait_until (() => done));
    }

    private void upgrade () {
        var done = false;
        PrintShortcut.upgrade.begin (() => done = true);
        assert_true (wait_until (() => done));
    }

    private void test_shortcut_from_gnome () {
        var desktop = new Desktop ();
        desktop.shell.set_strv ("show-screenshot-ui", { "Print", "<Super>p" });
        var shortcut = new PrintShortcut ();
        assert_false (shortcut.active);
        assert_true (shortcut.current_use () != null);

        enable (shortcut);
        assert_true (shortcut.active);
        assert_true (shortcut.current_use () == null);
        // Only the Print key is taken, not the other key of GNOME's tool
        assert_cmpstr (string.joinv (",", desktop.shell.get_strv ("show-screenshot-ui")), CompareOperator.EQ, "<Super>p");
        var paths = desktop.media_keys.get_strv ("custom-keybindings");
        assert_cmpint (paths.length, CompareOperator.EQ, 1);
        assert_true (desktop.entry (paths[0]).get_string ("command").has_suffix ("flamegradia --screenshot"));
        assert_true (desktop.works_in_menus (paths[0]));

        // Turning it on twice must not add a second shortcut
        enable (shortcut);
        assert_cmpint (desktop.media_keys.get_strv ("custom-keybindings").length, CompareOperator.EQ, 1);

        disable (shortcut);
        assert_false (shortcut.active);
        assert_cmpstr (string.joinv (",", desktop.shell.get_strv ("show-screenshot-ui")), CompareOperator.EQ, "Print,<Super>p");
        assert_cmpint (desktop.media_keys.get_strv ("custom-keybindings").length, CompareOperator.EQ, 0);
        assert_cmpstr (desktop.entry (paths[0]).get_string ("command"), CompareOperator.EQ, "");
        assert_false (desktop.works_in_menus (paths[0]));
        assert_cmpstr (Settings.get_default ().print_shortcut_path, CompareOperator.EQ, "");
    }

    private void test_shortcut_from_other_program () {
        var desktop = new Desktop ();
        desktop.shell.set_strv ("show-screenshot-ui", {});
        desktop.add_other ("Flameshot");
        var shortcut = new PrintShortcut ();
        assert_cmpstr (shortcut.current_use (), CompareOperator.EQ, "Flameshot");
        desktop.entry (OTHER).set_string ("name", "");
        assert_cmpstr (shortcut.current_use (), CompareOperator.EQ, "flameshot gui");
        desktop.entry (OTHER).set_string ("name", "Flameshot");

        enable (shortcut);
        assert_true (shortcut.active);
        assert_cmpstr (desktop.entry (OTHER).get_string ("name"), CompareOperator.EQ, "FlameGradia");
        assert_true (desktop.works_in_menus (OTHER));
        assert_cmpstr (desktop.entry (OTHER).get_string ("binding"), CompareOperator.EQ, "Print");

        disable (shortcut);
        assert_cmpstr (desktop.entry (OTHER).get_string ("name"), CompareOperator.EQ, "Flameshot");
        assert_cmpstr (desktop.entry (OTHER).get_string ("command"), CompareOperator.EQ, "flameshot gui");
        assert_false (desktop.works_in_menus (OTHER));
        assert_cmpstr (desktop.entry (OTHER).get_string ("binding"), CompareOperator.EQ, "Print");
        assert_cmpint (desktop.media_keys.get_strv ("custom-keybindings").length, CompareOperator.EQ, 1);
        // Flameshot has the key again, so GNOME does not get it as well
        assert_false (desktop.shell_has_print ());
    }

    private void test_shortcut_keeps_others () {
        var desktop = new Desktop ();
        desktop.shell.set_strv ("show-screenshot-ui", {});
        desktop.add_other ("Terminal", "<Super>t");
        var shortcut = new PrintShortcut ();
        assert_true (shortcut.current_use () == null);
        enable (shortcut);
        assert_cmpint (desktop.media_keys.get_strv ("custom-keybindings").length, CompareOperator.EQ, 2);
        assert_cmpstr (desktop.entry (OTHER).get_string ("name"), CompareOperator.EQ, "Terminal");
        disable (shortcut);
        assert_cmpstr (string.joinv (",", desktop.media_keys.get_strv ("custom-keybindings")), CompareOperator.EQ, OTHER);
        // Nothing else uses the key, so it goes back to GNOME
        assert_true (desktop.shell_has_print ());
    }

    private void test_shortcut_broken_command () {
        var desktop = new Desktop ();
        desktop.shell.set_strv ("show-screenshot-ui", {});
        desktop.add_other ("Broken");
        desktop.entry (OTHER).set_string ("command", "flamegradia '--screenshot");
        assert_false (new PrintShortcut ().active);
        desktop.entry (OTHER).set_string ("command", "'/opt/my apps/flamegradia' --screenshot");
        assert_true (new PrintShortcut ().active);
        // Opening an image is not the overlay
        desktop.entry (OTHER).set_string ("command", "flamegradia image.png");
        assert_false (new PrintShortcut ().active);
    }

    private void test_shortcut_keeps_lockscreen_choice () {
        var desktop = new Desktop ();
        desktop.shell.set_strv ("show-screenshot-ui", {});
        desktop.add_other ("Flameshot");
        desktop.entry (OTHER).set_boolean ("enable-in-lockscreen", true);
        var shortcut = new PrintShortcut ();
        enable (shortcut);
        disable (shortcut);
        assert_true (desktop.works_in_menus (OTHER));
    }

    private void test_shortcut_upgrade () {
        Environment.set_variable ("XDG_CURRENT_DESKTOP", "GNOME", true);
        if (!PrintShortcut.available ()) {
            Test.skip ("Not possible in a sandbox");
            return;
        }
        var desktop = new Desktop ();
        var settings = Settings.get_default ();
        desktop.shell.set_strv ("show-screenshot-ui", {});
        desktop.add_other ("FlameGradia");
        desktop.entry (OTHER).set_string ("command", "flamegradia --screenshot");

        // One that the user made is left alone
        settings.print_shortcut_path = "";
        upgrade ();
        assert_false (desktop.works_in_menus (OTHER));

        settings.print_shortcut_path = OTHER;
        upgrade ();
        assert_true (desktop.works_in_menus (OTHER));
        assert_cmpstr (desktop.entry (OTHER).get_string ("binding"), CompareOperator.EQ, "Print");

        // The user has given the shortcut to something else since
        desktop.entry (OTHER).set_string ("command", "flameshot gui");
        desktop.entry (OTHER).set_boolean ("enable-in-lockscreen", false);
        upgrade ();
        assert_false (desktop.works_in_menus (OTHER));
        foreach (var key in new string[] { "print-shortcut-path", "print-shortcut-in-menus" })
            settings.gsettings.reset (key);
    }

    private void test_shortcut_available () {
        if (exists ("/.flatpak-info")) {
            assert_false (PrintShortcut.available ());
            return;
        }
        var desktop = Environment.get_variable ("XDG_CURRENT_DESKTOP");
        Environment.set_variable ("XDG_CURRENT_DESKTOP", "ubuntu:GNOME", true);
        assert_true (PrintShortcut.available ());
        Environment.set_variable ("SNAP", "/snap/flamegradia/1", true);
        assert_false (PrintShortcut.available ());
        Environment.unset_variable ("SNAP");
        Environment.set_variable ("XDG_CURRENT_DESKTOP", "KDE", true);
        assert_false (PrintShortcut.available ());
        Environment.set_variable ("XDG_CURRENT_DESKTOP", desktop ?? "GNOME", true);
    }

    private void add_shortcut_tests () {
        add ("/logic/print-shortcut/gnome", test_shortcut_from_gnome);
        add ("/logic/print-shortcut/other-program", test_shortcut_from_other_program);
        add ("/logic/print-shortcut/keeps-others", test_shortcut_keeps_others);
        add ("/logic/print-shortcut/broken-command", test_shortcut_broken_command);
        add ("/logic/print-shortcut/keeps-lockscreen-choice", test_shortcut_keeps_lockscreen_choice);
        add ("/logic/print-shortcut/upgrade", test_shortcut_upgrade);
        add ("/logic/print-shortcut/available", test_shortcut_available);
    }
}
