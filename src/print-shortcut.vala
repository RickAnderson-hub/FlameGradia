// Lets the Print Screen key open the capture overlay, through GNOME's own custom shortcuts.
// Whatever used the key before is remembered, and put back when this is turned off.
public class Gd.PrintShortcut : Object {
    private const string KEY = "Print";
    private const string MEDIA_KEYS = "org.gnome.settings-daemon.plugins.media-keys";
    private const string CUSTOM = MEDIA_KEYS + ".custom-keybinding";
    private const string FOLDER = "/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/";
    private const string SHELL = "org.gnome.shell.keybindings";
    private const string SHELL_KEY = "show-screenshot-ui";
    // Despite its name, GNOME also needs this for the key to work while one of its menus is open
    private const string IN_MENUS = "enable-in-lockscreen";
    private const uint RELEASE_DELAY = 300;

    private GLib.Settings media_keys = new GLib.Settings (MEDIA_KEYS);
    private GLib.Settings shell = new GLib.Settings (SHELL);
    private Settings settings = Settings.get_default ();

    // Sandboxed apps cannot change the settings of the desktop
    public static bool available () {
        if (FileUtils.test ("/.flatpak-info", FileTest.EXISTS) || Environment.get_variable ("SNAP") != null)
            return false;
        if (!("GNOME" in (Environment.get_variable ("XDG_CURRENT_DESKTOP") ?? "").split (":")))
            return false;
        var schemas = SettingsSchemaSource.get_default ();
        return schemas.lookup (MEDIA_KEYS, true) != null && schemas.lookup (CUSTOM, true) != null
            && (schemas.lookup (SHELL, true)?.has_key (SHELL_KEY) ?? false);
    }

    public bool active {
        get {
            var path = find_entry ();
            return path != null && is_ours (entry (path)) && !(KEY in shell.get_strv (SHELL_KEY));
        }
    }

    // What the key does now, or null when it is free or already opens the overlay
    public string? current_use () {
        if (KEY in shell.get_strv (SHELL_KEY))
            return _("GNOME’s screenshot tool");
        var path = find_entry ();
        if (path == null || is_ours (entry (path)))
            return null;
        var name = entry (path).get_string ("name");
        return name != "" ? name : entry (path).get_string ("command");
    }

    // Shortcuts made by older versions did nothing while a menu of GNOME was open
    public static async void upgrade () {
        var path = Settings.get_default ().print_shortcut_path;
        if (path == "" || !available ())
            return;
        var shortcut = entry (path);
        if (is_ours (shortcut) && shortcut.get_string ("binding") == KEY)
            yield allow_in_menus (shortcut);
    }

    public async void enable () {
        if (active)
            return;

        var shell_keys = shell.get_strv (SHELL_KEY);
        if (KEY in shell_keys) {
            settings.print_shortcut_shell_keys = shell_keys;
            shell.set_strv (SHELL_KEY, without (shell_keys, KEY));
            GLib.Settings.sync ();
            // The key can only be taken once the shell has let go of it
            Timeout.add (RELEASE_DELAY, enable.callback);
            yield;
        }

        var path = find_entry ();
        if (path != null && is_ours (entry (path))) {
            yield allow_in_menus (entry (path));
            return;
        }
        var created = path == null;
        path = path ?? free_path ();
        var shortcut = entry (path);
        settings.print_shortcut_path = path;
        settings.print_shortcut_previous = created ? new string[0]
            : new string[] { shortcut.get_string ("name"), shortcut.get_string ("command") };

        shortcut.set_string ("name", "FlameGradia");
        var program = Path.build_filename (Config.BINDIR, "flamegradia");
        // GNOME Settings shows the command, so it is only quoted when it has to be
        shortcut.set_string ("command", (" " in program ? Shell.quote (program) : program) + " --screenshot");
        yield allow_in_menus (shortcut);
        if (created) {
            shortcut.set_string ("binding", KEY);
            var paths = media_keys.get_strv ("custom-keybindings");
            paths += path;
            media_keys.set_strv ("custom-keybindings", paths);
        }
        GLib.Settings.sync ();
    }

    public async void disable () {
        var path = find_entry ();
        if (path != null && is_ours (entry (path))) {
            var shortcut = entry (path);
            var previous = settings.print_shortcut_previous;
            if (path == settings.print_shortcut_path && previous.length == 2) {
                shortcut.set_string ("name", previous[0]);
                shortcut.set_string ("command", previous[1]);
                if (settings.print_shortcut_in_menus)
                    yield set_in_menus (shortcut, false);
            } else {
                media_keys.set_strv ("custom-keybindings", without (media_keys.get_strv ("custom-keybindings"), path));
                foreach (var key in new string[] { "name", "command", "binding", IN_MENUS })
                    shortcut.reset (key);
            }
        }
        // Without a record, the key only goes back to GNOME when nothing else uses it
        if (!(KEY in shell.get_strv (SHELL_KEY))) {
            if (settings.print_shortcut_shell_keys.length > 0)
                shell.set_strv (SHELL_KEY, settings.print_shortcut_shell_keys);
            else if (find_entry () == null)
                shell.reset (SHELL_KEY);
        }
        foreach (var key in new string[] { "print-shortcut-path", "print-shortcut-previous", "print-shortcut-shell-keys",
                                             "print-shortcut-in-menus" })
            settings.gsettings.reset (key);
        GLib.Settings.sync ();
    }

    private static async void allow_in_menus (GLib.Settings shortcut) {
        if (shortcut.get_boolean (IN_MENUS))
            return;
        Settings.get_default ().print_shortcut_in_menus = true;
        yield set_in_menus (shortcut, true);
    }

    private static async void set_in_menus (GLib.Settings shortcut, bool allowed) {
        shortcut.set_boolean (IN_MENUS, allowed);
        var binding = shortcut.get_string ("binding");
        if (binding == "")
            return;
        // GNOME only looks at this again when the key changes, and misses a change that is undone at once.
        // The app must not end in between, because the key would be gone.
        var app = GLib.Application.get_default ();
        app?.hold ();
        shortcut.set_string ("binding", "");
        GLib.Settings.sync ();
        Timeout.add (RELEASE_DELAY, set_in_menus.callback);
        yield;
        shortcut.set_string ("binding", binding);
        GLib.Settings.sync ();
        app?.release ();
    }

    private string? find_entry () {
        foreach (var path in media_keys.get_strv ("custom-keybindings"))
            if (entry (path).get_string ("binding") == KEY)
                return path;
        return null;
    }

    private string free_path () {
        var paths = media_keys.get_strv ("custom-keybindings");
        for (var i = 0; ; i++) {
            var path = "%scustom%d/".printf (FOLDER, i);
            if (!(path in paths))
                return path;
        }
    }

    private static GLib.Settings entry (string path) {
        return new GLib.Settings.with_path (CUSTOM, path);
    }

    private static bool is_ours (GLib.Settings shortcut) {
        string[] argv;
        try {
            Shell.parse_argv (shortcut.get_string ("command"), out argv);
        } catch (ShellError e) {
            return false;
        }
        return Path.get_basename (argv[0]) == "flamegradia" && "--screenshot" in argv;
    }

    private static string[] without (string[] values, string removed) {
        string[] kept = {};
        foreach (var value in values)
            if (value != removed)
                kept += value;
        return kept;
    }
}
