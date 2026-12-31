public class Gd.UploadProvider {
    public string name;
    public string description;
    public string details;
    public string picture;
    public string homepage;
    public string terms;
    public string[] advantages;
    public string[] drawbacks;
    // Run by bash with the image as $1, and prints the link
    public string command;

    public static UploadProvider gofile () {
        return new UploadProvider () {
            name = "GoFile",
            description = _("Free file sharing without an account"),
            details = _("GoFile is a file sharing service. Anyone with the link can see an uploaded image."),
            picture = "/be/alexandervanhee/gradia/images/gofile.png",
            homepage = "https://gofile.io",
            terms = "https://gofile.io/terms",
            advantages = {
                _("No registration or account required"),
                _("Supports large files"),
            },
            drawbacks = {
                _("Files are kept for a limited time"),
                _("The number of uploads is limited"),
                _("May not be available in some countries"),
            },
            command = """curl -s -F "file=@$1" https://upload.gofile.io/uploadfile | sed -n 's/.*"downloadPage": *"\([^"]*\)".*/\1/p'"""
        };
    }
}

[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/provider_list_page.ui")]
public class Gd.ProviderListPage : Adw.NavigationPage {
    [GtkChild] private unowned Adw.PreferencesGroup providers_group;

    private weak Adw.PreferencesDialog preferences_dialog;

    public signal void selected ();

    public ProviderListPage (Adw.PreferencesDialog preferences_dialog, bool can_pop = true) {
        this.preferences_dialog = preferences_dialog;
        this.can_pop = can_pop;
        providers_group.add (create_provider_row (UploadProvider.gofile ()));
        providers_group.add (create_custom_provider_row ());
    }

    private void open (ProviderPage page) {
        page.chosen.connect ((name, command) => {
            var settings = Settings.get_default ();
            settings.provider_name = name;
            settings.custom_export_command = command;
            preferences_dialog.pop_subpage ();
            selected ();
        });
        preferences_dialog.push_subpage (page);
    }

    private Adw.ActionRow create_provider_row (UploadProvider provider) {
        var row = new Adw.ActionRow () { title = provider.name, subtitle = provider.description, activatable = true };
        row.add_prefix (new Gtk.Image.from_resource (provider.picture) { pixel_size = 32 });
        row.add_suffix (new Gtk.Image.from_icon_name ("go-next-symbolic"));
        row.activated.connect (() => open (new ProviderDetailPage (provider)));
        return row;
    }

    private Adw.ActionRow create_custom_provider_row () {
        var row = new Adw.ActionRow () {
            title = _("_Custom Provider"),
            subtitle = _("Create your own custom upload command"),
            activatable = true,
            use_underline = true
        };
        var icon = new Gtk.Image.from_icon_name ("engineering-symbolic") { valign = Gtk.Align.CENTER };
        icon.add_css_class ("symbolic-circular");
        row.add_prefix (icon);
        row.add_suffix (new Gtk.Image.from_icon_name ("go-next-symbolic"));
        row.activated.connect (() => open (new CustomProviderPage ()));
        return row;
    }
}

public abstract class Gd.ProviderPage : Adw.NavigationPage {
    public signal void chosen (string name, string command);
}

[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/provider_detail_page.ui")]
public class Gd.ProviderDetailPage : ProviderPage {
    [GtkChild] private unowned Gtk.Label title_label;
    [GtkChild] private unowned Gtk.Label subtitle_label;
    [GtkChild] private unowned Gtk.Picture provider_picture;
    [GtkChild] private unowned Adw.PreferencesGroup details_group;
    [GtkChild] private unowned Adw.ActionRow homepage_row;
    [GtkChild] private unowned Adw.ActionRow tos_row;
    [GtkChild] private unowned Adw.PreferencesGroup features_group;
    [GtkChild] private unowned Gtk.Label command_label;

    private UploadProvider provider;

    public ProviderDetailPage (UploadProvider provider) {
        this.provider = provider;
        title = title_label.label = provider.name;
        subtitle_label.label = provider.description;
        details_group.description = provider.details;
        provider_picture.set_resource (provider.picture);
        homepage_row.subtitle = provider.homepage;
        tos_row.subtitle = provider.terms;
        command_label.label = provider.command;
        foreach (var text in provider.advantages)
            add_feature (text, "object-select-symbolic", "success");
        foreach (var text in provider.drawbacks)
            add_feature (text, "dialog-error-symbolic", "error");
    }

    private void add_feature (string text, string icon_name, string style) {
        var row = new Adw.ActionRow () { title = text };
        row.add_prefix (new Gtk.Image.from_icon_name (icon_name) { css_classes = { style } });
        features_group.add (row);
    }

    [GtkCallback]
    private void _on_select_provider () {
        chosen (provider.name, provider.command);
    }

    [GtkCallback]
    private void _on_link_activated (Adw.ActionRow row) {
        new Gtk.UriLauncher (row.subtitle).launch.begin (get_root () as Gtk.Window, null);
    }
}

[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/custom_provider_page.ui")]
public class Gd.CustomProviderPage : ProviderPage {
    private const string ORIGINAL_TEXT = "echo $1";

    [GtkChild] private unowned Gtk.Button custom_save_button;
    [GtkChild] private unowned GtkSource.View source_view;

    construct {
        var buffer = (GtkSource.Buffer) source_view.buffer;
        buffer.language = GtkSource.LanguageManager.get_default ().get_language ("sh");
        buffer.text = ORIGINAL_TEXT;
        Adw.StyleManager.get_default ().bind_property ("dark", buffer, "style-scheme", BindingFlags.SYNC_CREATE, (b, from, ref to) => {
            to.set_object (GtkSource.StyleSchemeManager.get_default ().get_scheme (from.get_boolean () ? "Adwaita-dark" : "Adwaita"));
            return true;
        });
        buffer.changed.connect (update_save_button_sensitivity);
    }

    private void update_save_button_sensitivity () {
        var text = source_view.buffer.text.strip ();
        custom_save_button.sensitive = text != ORIGINAL_TEXT && text != "";
    }

    [GtkCallback]
    private void _on_save_custom_provider () {
        chosen (_("Custom"), source_view.buffer.text);
    }
}
