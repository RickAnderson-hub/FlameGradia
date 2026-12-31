namespace Gd.Tests {
    // The switch or row with this title, as shown to the user
    private Gtk.Widget row_named (Gtk.Widget root, string title) {
        return need (root, typeof (Adw.PreferencesRow), (w) => ((Adw.PreferencesRow) w).title.replace ("_", "") == title);
    }

    private Adw.PreferencesDialog open_preferences (Editor editor) {
        editor.run ("preferences");
        return (Adw.PreferencesDialog) dialog_of (editor.window);
    }

    private void test_preferences () {
        var editor = new Editor (plain (400, 300));
        var settings = Settings.get_default ();
        var dialog = open_preferences (editor);
        var switches = new HashTable<string, string> (str_hash, str_equal);
        switches["Confirm on Upload"] = "show-export-confirm-dialog";
        switches["Close After Copying"] = "close-after-copy";
        switches["Overwrite Last Screenshot on Close"] = "overwrite-screenshot";
        switches["Trash Screenshots on Close"] = "trash-screenshots-on-close";
        switches.foreach ((title, key) => {
            var row = (Adw.SwitchRow) row_named (dialog, title);
            var before = settings.gsettings.get_boolean (key);
            assert_true (row.active == before);
            row.active = !before;
            assert_true (settings.gsettings.get_boolean (key) != before);
        });
        var closing = (Adw.ComboRow) row_named (dialog, "When Exiting");
        closing.selected = 1;
        assert_cmpstr (settings.exit_method, CompareOperator.EQ, "copy");
        settings.exit_method = "none";
        assert_cmpuint (closing.selected, CompareOperator.EQ, 2);
        var format = (Adw.ComboRow) row_named (dialog, "Save Format");
        format.selected = 1;
        assert_cmpstr (settings.export_format, CompareOperator.EQ, AppConstants.supported_export_formats ()[1].id);

        DirUtils.create (home_path ("Shots"), 0755);
        Portal.set ("open", home_path ("Shots"));
        row_named (dialog, "Recent Directory").activate ();
        assert_true (wait_until (() => settings.screenshot_folder == home_path ("Shots")));
        close_dialog (dialog);
        editor.close ();
    }

    // An old dialog would keep reacting to the settings, and ask for every permission again
    private void test_preferences_are_freed () {
        var editor = new Editor (plain (400, 300));
        var freed = false;
        var dialog = open_preferences (editor);
        dialog.weak_ref (() => freed = true);
        close_dialog (dialog);
        dialog = null;
        assert_true (wait_until (() => freed));
        editor.close ();
    }

    // The daemon itself is not running here, only the requests are tested
    private void test_background_permission () {
        save_image ("screen.png", plain (1280, 800));
        var editor = new Editor (plain (400, 300));
        var settings = Settings.get_default ();
        Portal.set ("screenshot", "ok");
        Portal.set ("background", "refused");
        Portal.calls ();
        var dialog = open_preferences (editor);
        var overlay = (Adw.SwitchRow) row_named (dialog, "Overlay");
        overlay.active = true;
        assert_true (wait_until (() => !overlay.active));
        assert_false (settings.overlay_shortcut);
        assert_true ("RequestBackground" in Portal.calls ());

        Portal.set ("background", "ok");
        settle (100);
        overlay.active = true;
        string calls = "";
        assert_true (wait_until (() => "Screenshot" in (calls += Portal.calls ())));
        assert_true ("--overlay" in calls);
        settle (300);
        assert_true (settings.overlay_shortcut);
        expect_warning ("Failed to reach the background service");
        overlay.active = false;
        settle (200);
        close_dialog (dialog);
        editor.close ();
    }

    private void test_print_switch () {
        if (!PrintShortcut.available ()) {
            Test.skip ("There are no GNOME settings here");
            return;
        }
        var editor = new Editor (plain (400, 300));
        var dialog = open_preferences (editor);
        var row = (Adw.SwitchRow) row_named (dialog, "Print Screen Key");
        assert_false (row.active);
        row.active = true;
        settle (200);
        // Asks before it takes the key away from something else
        var question = find (dialog, typeof (Adw.AlertDialog)) as Adw.AlertDialog
            ?? find (editor.window, typeof (Adw.AlertDialog)) as Adw.AlertDialog;
        if (question != null) {
            question.response ("replace");
            question.force_close ();
        }
        assert_true (wait_until (() => row.sensitive));
        assert_true (new PrintShortcut ().active);
        row.active = false;
        assert_true (wait_until (() => row.sensitive));
        assert_false (new PrintShortcut ().active);
        close_dialog (dialog);
        editor.close ();
    }

    private void test_upload_providers () {
        if (Environment.get_variable ("FLAMEGRADIA_TEST_OFFLINE") == null) {
            Test.skip ("This would ask a real server");
            return;
        }
        var editor = new Editor (plain (400, 300));
        var dialog = open_preferences (editor);
        row_named (dialog, "Provider").activate ();
        settle (500);
        expect_warning ("Failed to load providers data");
        // Without a connection there is still the custom one
        row_named (dialog, "Custom Provider").activate ();
        settle (500);
        var page = need (dialog, typeof (CustomProviderPage));
        var save = button_named (page, "Save");
        assert_false (save.sensitive);
        ((Gtk.TextView) need (page, typeof (Gtk.TextView))).buffer.text = "upload $1";
        assert_true (save.sensitive);
        save.clicked ();
        assert_cmpstr (Settings.get_default ().custom_export_command, CompareOperator.EQ, "upload $1");
        assert_cmpstr (Settings.get_default ().provider_name, CompareOperator.EQ, "Custom");
        settle (400);
        close_dialog (dialog);
        editor.close ();
    }

    private void test_provider_details () {
        var data = Misc.parse_json_object ("""{ "name": "Example", "description": "A host", "upload_command": "send $1",
            "homepage_url": "https://example.org/home", "details": "Details", "features": [
            { "type": "positive", "text": "Fast" }, { "type": "negative", "text": "Public" }, { "type": "other", "text": "Large" } ] }""");
        var page = new ProviderDetailPage (data);
        expect_warning ("No icon");
        string? name = null, command = null;
        page.chosen.connect ((n, c) => {
            name = n;
            command = c;
        });
        click_button (page, "Select");
        assert_cmpstr (name, CompareOperator.EQ, "Example");
        assert_cmpstr (command, CompareOperator.EQ, "send $1");
        assert_nonnull (row_named (page, "Large"));
        assert_true (row_named (page, "Homepage").visible);
        assert_false (row_named (page, "Terms of Service").visible);
        Portal.calls ();
        ((Adw.ActionRow) row_named (page, "Homepage")).activated ();
        assert_true (wait_until (() => "https://example.org/home" in Portal.calls ()));
    }

    // Letters as large blocks, so that this does not depend on a font
    private Gdk.Texture picture_of_text (string text) {
        var surface = new Cairo.ImageSurface (Cairo.Format.ARGB32, 400, 120);
        var context = new Cairo.Context (surface);
        context.set_source_rgb (1, 1, 1);
        context.paint ();
        context.set_source_rgb (0, 0, 0);
        context.select_font_face ("sans-serif", Cairo.FontSlant.NORMAL, Cairo.FontWeight.NORMAL);
        context.set_font_size (56);
        context.move_to (30, 80);
        context.show_text (text);
        surface.flush ();
        unowned uint8[] data = surface.get_data ();
        data.length = surface.get_stride () * 120;
        return new Gdk.MemoryTexture (400, 120, Gdk.MemoryFormat.B8G8R8A8_PREMULTIPLIED, new Bytes (data), surface.get_stride ());
    }

    private void test_text_extraction () {
        if (!OCR.is_available () || !OCR.get_default ().has_models ()) {
            Test.skip ("Tesseract or its models are not installed");
            return;
        }
        var editor = new Editor (picture_of_text ("Hello 42"));
        editor.run ("ocr");
        var dialog = dialog_of (editor.window);
        assert_true (wait_until (() => find (dialog, typeof (Gtk.Label), (w) => "Hello 42" in ((Gtk.Label) w).label) != null, 20000));
        click_button (dialog, "Copy");
        assert_cmpstr (clipboard_text (), CompareOperator.EQ, "Hello 42");
        close_dialog (dialog);
        editor.close ();

        editor = new Editor (plain (400, 300));
        editor.run ("ocr");
        dialog = dialog_of (editor.window);
        var stack = (Gtk.Stack) need (dialog, typeof (Gtk.Stack));
        assert_true (wait_until (() => stack.visible_child_name == "no-text", 20000));
        close_dialog (dialog);
        editor.close ();
    }

    private void test_qr_code () {
        if (!QrScan.AVAILABLE || !OCR.is_available ()) {
            Test.skip ("Built without zxing-cpp, or Tesseract is not installed");
            return;
        }
        var editor = new Editor (picture_of_code ());
        editor.run ("ocr");
        var dialog = dialog_of (editor.window);
        var button = (Gtk.Button) need (dialog, typeof (Gtk.Button), (w) => w.get_buildable_id () == "qr_button");
        assert_true (button.visible);
        button.clicked ();
        settle (400);
        Portal.calls ();
        ((Gtk.Button) need (dialog, typeof (Gtk.Button), (w) => w.get_buildable_id () == "open_code_button")).clicked ();
        assert_true (wait_until (() => "https://example.com" in Portal.calls ()));
        close_dialog (dialog);
        editor.close ();
    }

    private void test_text_models () {
        var ocr = OCR.get_default ();
        // Not a real model, so reading with it fails
        DirUtils.create_with_parents (ocr.user_folder, 0755);
        try {
            FileUtils.set_contents (Path.build_filename (ocr.user_folder, "nld.traineddata"), "nothing");
        } catch (FileError e) {
            Test.fail ();
        }
        var model = ocr.find ("nld");
        assert_null (ocr.find ("no-such-language"));
        model.folder = ocr.user_folder;
        assert_true (ocr.has_models ());

        var editor = new Editor (plain (400, 300));
        if (OCR.is_available ()) {
            Settings.get_default ().trained_data = "nld";
            editor.run ("ocr");
            var dialog = dialog_of (editor.window);
            var stack = (Gtk.Stack) need (dialog, typeof (Gtk.Stack));
            assert_true (wait_until (() => stack.visible_child_name == "error", 20000));
            close_dialog (dialog);
        }

        var preferences = open_preferences (editor);
        row_named (preferences, "Language Models").activate ();
        settle (500);
        var page = need (preferences, typeof (OCRModelPage));
        var search = (Gtk.SearchEntry) need (page, typeof (Gtk.SearchEntry));
        var stack = (Gtk.Stack) need (page, typeof (Gtk.Stack));
        search.text = "nothing like this";
        settle (400);
        assert_cmpstr (stack.visible_child_name, CompareOperator.EQ, "empty");
        search.text = "dutch";
        settle (400);
        assert_cmpstr (stack.visible_child_name, CompareOperator.EQ, "list");
        click_button (row_named (page, model.name), "Delete Model");
        assert_false (exists (Path.build_filename (ocr.user_folder, "nld.traineddata")));
        assert_null (model.folder);
        if (Environment.get_variable ("FLAMEGRADIA_TEST_OFFLINE") != null) {
            click_button (row_named (page, model.name), "Download Model");
            settle (500);
            expect_warning ("Download failed");
            assert_null (model.folder);
        }
        close_dialog (preferences);
        editor.close ();
    }

    private void test_source_snippets () {
        var editor = new Editor ();
        editor.run ("create-source-image");
        SourceImageGeneratorWindow? window = null;
        wait_until (() => {
            foreach (var other in Gtk.Window.list_toplevels ())
                if (other is SourceImageGeneratorWindow && other.get_width () > 100)
                    window = (SourceImageGeneratorWindow) other;
            return window != null;
        });
        assert_nonnull (window);
        settle (200);
        var settings = Settings.get_default ();
        ((Gtk.TextView) need (window, typeof (GtkSource.View))).buffer.text = "int main () { return 0; }";
        assert_cmpstr (settings.source_snippet_code_text, CompareOperator.EQ, "int main () { return 0; }");
        var languages = (Gtk.DropDown) need (window, typeof (Gtk.DropDown));
        languages.selected = 3;
        assert_cmpstr (settings.source_snippet_language, CompareOperator.EQ, ((Gtk.StringObject) languages.selected_item).string);
        var previews = (Gtk.MenuButton) need (window, typeof (Gtk.MenuButton), (w) => ((Gtk.MenuButton) w).popover != null
            && find (((Gtk.MenuButton) w).popover, typeof (GtkSource.StyleSchemePreview)) != null);
        ((GtkSource.StyleSchemePreview) need (previews.popover, typeof (GtkSource.StyleSchemePreview),
                                             (w) => ((GtkSource.StyleSchemePreview) w).scheme.id == "oblivion")).activate ();
        assert_cmpstr (settings.source_snippet_style_scheme, CompareOperator.EQ, "oblivion");
        settings.source_snippet_show_frame = false;
        settings.source_snippet_show_line_numbers = false;
        settle ();
        settings.source_snippet_show_frame = true;
        settle (200);
        ((Gtk.Entry) need (window, typeof (Gtk.Entry), (w) => w.has_css_class ("title-entry"))).text = "main.c";
        assert_cmpstr (settings.source_snippet_title, CompareOperator.EQ, "main.c");

        need (window, typeof (Gtk.Button), (w) => w.has_css_class ("suggested-action")).activate ();
        assert_true (wait_until (() => editor.window.image_ready));
        // Drawn at twice the size, on the dark background of that style
        assert_cmpint (editor.window.image.texture.width, CompareOperator.GT, 1200);
        var texture = editor.window.image.texture;
        assert_true (similar (pixel (texture, texture.width / 2, texture.height - 60), 0x2e3436ff, 6));
        editor.close ();
    }

    private void test_welcome_page () {
        var folder = home_path ("Pictures/Screenshots");
        DirUtils.create_with_parents (folder, 0755);
        for (var i = 0; i < 3; i++)
            save_image ("Pictures/Screenshots/shot-%d.png".printf (i), plain (200 + i, 100, RED));
        Settings.get_default ().screenshot_folder = folder;
        var editor = new Editor ();
        var picker = (RecentPicker) need (editor.window, typeof (RecentPicker));
        var grid = (Gtk.FlowBox) need (picker, typeof (Gtk.FlowBox));
        assert_true (wait_until (() => find (picker, typeof (ShadowedImageCard)) != null));
        settle (300);
        picker.compact = true;
        picker.compact = false;
        picker.large = true;
        settle (300);
        var opened = grid.get_child_at_index (0).child.tooltip_text;
        editor.input.click_widget (grid.get_child_at_index (0));
        assert_true (wait_until (() => editor.window.image_ready));
        assert_cmpstr (editor.window.image.get_proper_name (), CompareOperator.EQ, opened);
        editor.close ();

        // A folder that does not exist
        Settings.get_default ().screenshot_folder = home_path ("nowhere");
        editor = new Editor ();
        settle (100);
        assert_null (find (editor.window, typeof (ShadowedImageCard)));
        Settings.get_default ().screenshot_folder = "";
        assert_true (wait_until (() => find (editor.window, typeof (ShadowedImageCard)) != null));
        editor.close ();
    }

    private void test_about () {
        var editor = new Editor (plain (400, 300));
        editor.run ("about");
        var dialog = (Adw.AboutDialog) dialog_of (editor.window);
        assert_cmpstr (dialog.version, CompareOperator.EQ, Config.VERSION);
        close_dialog (dialog);
        Portal.calls ();
        editor.run ("donate");
        assert_true (wait_until (() => "OpenURI" in Portal.calls ()));
        editor.close ();
    }

    private void test_pinned_image () {
        the_app ().open_pin_window (save_image ("pin.png", plain (300, 200, BLUE)));
        var window = the_app ().get_windows ().data;
        assert_true (window is PinWindow);
        assert_true (wait_until (() => window.get_width () >= 300));
        window.destroy ();
        the_app ().open_pin_window (home_path ("missing.png"));
        expect_warning ("Failed to load pinned image");
        the_app ().get_windows ().data.destroy ();
        the_app ().open_pin_window (null);
        expect_warning ("no file path");
        the_app ().get_windows ().data.destroy ();
    }

    private void add_dialog_tests () {
        add ("/gui/dialogs/preferences", test_preferences);
        add ("/gui/dialogs/preferences-freed", test_preferences_are_freed);
        add ("/gui/dialogs/background-permission", test_background_permission);
        add ("/gui/dialogs/print-switch", test_print_switch);
        add ("/gui/dialogs/providers", test_upload_providers);
        add ("/gui/dialogs/provider-details", test_provider_details);
        add ("/gui/dialogs/text-extraction", test_text_extraction);
        add ("/gui/dialogs/qr-code", test_qr_code);
        add ("/gui/dialogs/text-models", test_text_models);
        add ("/gui/dialogs/source-snippets", test_source_snippets);
        add ("/gui/dialogs/welcome-page", test_welcome_page);
        add ("/gui/dialogs/about", test_about);
        add ("/gui/dialogs/pinned-image", test_pinned_image);
    }
}
