[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/preferences_window.ui")]
public class Gd.PreferencesWindow : Adw.PreferencesDialog {
    private const string[] EXIT_METHODS = { "confirm", "copy", "none" };

    [GtkChild] private unowned Adw.SwitchRow print_switch;
    [GtkChild] private unowned Adw.SwitchRow background_switch;
    [GtkChild] private unowned Adw.SwitchRow overlay_switch;
    [GtkChild] private unowned Adw.SwitchRow delete_screenshot_switch;
    [GtkChild] private unowned Adw.SwitchRow overwrite_screenshot_switch;
    [GtkChild] private unowned Adw.SwitchRow close_after_copy_switch;
    [GtkChild] private unowned Adw.SwitchRow confirm_upload_switch;
    [GtkChild] private unowned Adw.ComboRow save_format_combo;
    [GtkChild] private unowned Gtk.Label provider_name;
    [GtkChild] private unowned Adw.ComboRow exiting_combo;
    [GtkChild] private unowned Gtk.Label folder_label;

    public bool ocr_enabled { get; default = Config.OCR_ENABLED; }

    private ulong print_handler;
    private PrintShortcut? print_shortcut;

    construct {
        var settings = Settings.get_default ();

        string[] format_names = {};
        foreach (var format in AppConstants.supported_export_formats ())
            format_names += format.shortname;
        save_format_combo.model = new Gtk.StringList (format_names);

        // The settings live as long as the app, so a handler that refers back to this dialog would keep it alive
        var both_ways = BindingFlags.SYNC_CREATE | BindingFlags.BIDIRECTIONAL;
        settings.bind_property ("export-format", save_format_combo, "selected", both_ways, format_to_index, index_to_format);
        settings.bind_property ("exit-method", exiting_combo, "selected", both_ways, exit_method_to_index, index_to_exit_method);
        settings.bind_property ("provider-name", provider_name, "label", BindingFlags.SYNC_CREATE, provider_to_label);
        settings.bind_property ("screenshot-folder", folder_label, "label", BindingFlags.SYNC_CREATE, folder_to_label);

        settings.bind ("trash-screenshots-on-close", delete_screenshot_switch, "active");
        settings.bind ("show-export-confirm-dialog", confirm_upload_switch, "active");
        settings.bind ("overwrite-screenshot", overwrite_screenshot_switch, "active");
        settings.bind ("close-after-copy", close_after_copy_switch, "active");
        settings.bind ("run-in-background", background_switch, "active");
        settings.bind ("overlay-shortcut", overlay_switch, "active");
        background_switch.notify["active"].connect (() => update_shortcuts.begin (background_switch.active));
        overlay_switch.notify["active"].connect (() => update_shortcuts.begin (overlay_switch.active));

        print_switch.visible = PrintShortcut.available ();
        if (print_switch.visible) {
            print_shortcut = new PrintShortcut ();
            print_switch.active = print_shortcut.active;
            print_handler = print_switch.notify["active"].connect (() => change_print_shortcut.begin (print_switch.active));
        }
    }

    private static bool format_to_index (Binding binding, Value from, ref Value to) {
        var formats = AppConstants.supported_export_formats ();
        for (var i = 0; i < formats.length; i++)
            if (formats[i].id == from.get_string ())
                to.set_uint (i);
        return true;
    }

    private static bool index_to_format (Binding binding, Value from, ref Value to) {
        var formats = AppConstants.supported_export_formats ();
        var index = from.get_uint ();
        if (index >= formats.length)
            return false;
        to.set_string (formats[index].id);
        return true;
    }

    private static bool exit_method_to_index (Binding binding, Value from, ref Value to) {
        for (var i = 0; i < EXIT_METHODS.length; i++)
            if (EXIT_METHODS[i] == from.get_string ())
                to.set_uint (i);
        return true;
    }

    private static bool index_to_exit_method (Binding binding, Value from, ref Value to) {
        var index = from.get_uint ();
        if (index >= EXIT_METHODS.length)
            return false;
        to.set_string (EXIT_METHODS[index]);
        return true;
    }

    private static bool provider_to_label (Binding binding, Value from, ref Value to) {
        var name = from.get_string ();
        to.set_string (name != "" ? name : _("None Selected"));
        return true;
    }

    private static bool folder_to_label (Binding binding, Value from, ref Value to) {
        var folder = from.get_string ();
        to.set_string (Path.get_basename (folder != "" ? folder : "Screenshots"));
        return true;
    }

    private async void change_print_shortcut (bool enabled) {
        print_switch.sensitive = false;
        if (!enabled)
            yield print_shortcut.disable ();
        else if (yield confirm_print_shortcut ())
            yield print_shortcut.enable ();
        SignalHandler.block (print_switch, print_handler);
        print_switch.active = print_shortcut.active;
        SignalHandler.unblock (print_switch, print_handler);
        print_switch.sensitive = true;
    }

    private async bool confirm_print_shortcut () {
        var use = print_shortcut.current_use ();
        if (use == null)
            return true;
        var dialog = new Adw.AlertDialog (_("Replace Print Screen Shortcut?"),
            _("Print Screen is currently used by “%s”. Turning this switch off again brings that back.").printf (use)) {
            close_response = "cancel",
            default_response = "replace"
        };
        dialog.add_response ("cancel", _("Cancel"));
        dialog.add_response ("replace", _("Replace"));
        dialog.set_response_appearance ("replace", Adw.ResponseAppearance.SUGGESTED);
        return (yield dialog.choose (this, null)) == "replace";
    }

    private async void update_shortcuts (bool switched_on) {
        if (!yield request_background ())
            background_switch.active = overlay_switch.active = false;
        else if (switched_on)
            yield request_screenshot_permission ();
        yield App.update_daemon ();
    }

    private async bool request_background () {
        var command = App.daemon_command ();
        var enabled = command.length > 1;
        var snap_data = Environment.get_variable ("SNAP_USER_DATA");
        if (snap_data != null) {
            var dir = Path.build_filename (snap_data, ".config", "autostart");
            var file = Path.build_filename (dir, "flamegradia-background.desktop");
            try {
                if (enabled) {
                    DirUtils.create_with_parents (dir, 0755);
                    FileUtils.set_contents (file, "[Desktop Entry]\nType=Application\nName=FlameGradia\nExec=%s\n".printf (string.joinv (" ", command)));
                } else {
                    FileUtils.remove (file);
                }
            } catch (FileError e) {
                warning ("Could not update the background setting: %s", e.message);
            }
            return true;
        }
        var commandline = new GenericArray<weak string> ();
        foreach (unowned var arg in command)
            commandline.add (arg);
        try {
            var granted = yield new Xdp.Portal ().request_background (Xdp.parent_new_gtk ((Gtk.Window) get_root ()),
                                                                      _("Take screenshots with a keyboard shortcut"), commandline,
                                                                      enabled ? Xdp.BackgroundFlags.AUTOSTART : Xdp.BackgroundFlags.NONE, null);
            return granted || !enabled;
        } catch (Error e) {
            warning ("Background request failed: %s", e.message);
            return true;
        }
    }

    private async void request_screenshot_permission () {
        try {
            var uri = yield new Xdp.Portal ().take_screenshot (Xdp.parent_new_gtk ((Gtk.Window) get_root ()),
                                                               Xdp.ScreenshotFlags.NONE, null);
            if (uri != null)
                yield File.new_for_uri (uri).delete_async (Priority.DEFAULT, null);
        } catch (Error e) {
            warning ("Screenshot permission request failed: %s", e.message);
        }
    }

    [GtkCallback]
    private void on_choose_provider_clicked () {
        var providers = new ProviderListPage (this);
        providers.selected.connect (() => pop_subpage ());
        push_subpage (providers);
    }

    [GtkCallback]
    private void on_folder_row_clicked () {
        choose_folder.begin ();
    }

    private async void choose_folder () {
        try {
            var path = (yield new Gtk.FileDialog ().select_folder (get_root () as Gtk.Window, null))?.get_path ();
            if (path != null)
                Settings.get_default ().screenshot_folder = path;
        } catch (Error e) {
        }
    }

    [GtkCallback]
    private void on_manage_language_models_clicked () {
        push_subpage (new OCRModelPage (this));
    }
}
