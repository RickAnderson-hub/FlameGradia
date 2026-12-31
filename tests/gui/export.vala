namespace Gd.Tests {
    private Editor edited (Gdk.Texture texture = plain (400, 300)) {
        var editor = new Editor (texture);
        editor.input.tap ('r');
        editor.drag (100, 100, 200, 200);
        return editor;
    }

    private void test_saving () {
        var editor = edited ();
        foreach (var name in new string[] { "saved.png", "saved.jpg", "saved.webp" }) {
            Portal.set ("save", home_path (name));
            editor.run ("save");
            assert_true (wait_until (() => load_image (home_path (name))?.width == 400));
            var saved = load_image (home_path (name));
            assert_true (similar (pixel (saved, 300, 50), WHITE));
            assert_false (similar (pixel (saved, 101, 150), WHITE, 40));
        }
        assert_true (editor.says ("Image Saved"));
        assert_false (editor.window.show_close_confirmation);
        assert_cmpstr (Settings.get_default ().last_save_folder, CompareOperator.EQ, Environment.get_home_dir ());
        Portal.calls ();
        click_button (editor.window, "Show in Files");
        assert_true (wait_until (() => "Open" in Portal.calls ()));
        editor.close ();
    }

    private void test_saving_fails () {
        var editor = edited ();
        editor.window.show_close_confirmation = true;
        Portal.set ("save", home_path ("saved.bmp"));
        editor.run ("save");
        assert_true (editor.says ("Unsupported image file extension"));
        assert_false (exists (home_path ("saved.bmp")));
        editor.dismiss_messages ();
        Portal.set ("save", "/no/such/folder/saved.png");
        editor.run ("save");
        assert_true (editor.says ("Export Failed"));
        expect_warning ("Failed to save image");
        // Nothing was saved, so closing still has to ask
        assert_true (editor.window.show_close_confirmation);
        editor.close ();
    }

    private Gdk.Texture? clipboard_image () {
        Gdk.Texture? texture = null;
        var done = false;
        ImageIO.read_clipboard.begin (Gdk.Display.get_default ().get_clipboard (), (obj, res) => {
            try {
                texture = ImageIO.read_clipboard.end (res);
            } catch (Error e) {
                stderr.printf ("# %s\n", e.message);
            }
            done = true;
        });
        wait_until (() => done);
        return texture;
    }

    private string? clipboard_text () {
        string? text = null;
        var done = false;
        Gdk.Display.get_default ().get_clipboard ().read_text_async.begin (null, (obj, res) => {
            try {
                text = ((Gdk.Clipboard) obj).read_text_async.end (res);
            } catch (Error e) {
                stderr.printf ("# %s\n", e.message);
            }
            done = true;
        });
        wait_until (() => done);
        return text;
    }

    private void test_copying () {
        var editor = edited ();
        editor.run ("copy");
        assert_true (editor.says ("Image Copied"));
        var copied = clipboard_image ();
        assert_cmpint (copied.width, CompareOperator.EQ, 400);
        assert_false (similar (pixel (copied, 101, 150), WHITE, 40));
        assert_false (editor.window.show_close_confirmation);

        Settings.get_default ().close_after_copy = true;
        editor.input.tap (Gdk.Key.c, Gdk.Key.Control_L);
        assert_true (wait_until (() => is_gone (editor.window), 5000));
    }

    private bool upload (Editor editor, string command, string message) {
        Settings.get_default ().custom_export_command = command;
        editor.dismiss_messages ();
        editor.run ("command");
        var said = editor.says (message);
        wait_until (() => editor.enabled ("command"));
        return said;
    }

    private void test_uploading () {
        var settings = Settings.get_default ();
        settings.show_export_confirm_dialog = false;
        settings.provider_name = "Test";
        var editor = edited ();
        // The command gets the finished picture as a file
        var copy = home_path ("uploaded.png");
        assert_true (upload (editor, "cp \"$1\" '%s'; echo https://example.org/1".printf (copy), "Link generated successfully"));
        assert_cmpstr (clipboard_text (), CompareOperator.EQ, "https://example.org/1");
        assert_cmpint (load_image (copy).width, CompareOperator.EQ, 400);
        Portal.calls ();
        click_button (editor.window, "Open Link");
        assert_true (wait_until (() => "https://example.org/1" in Portal.calls ()));

        assert_true (upload (editor, "echo done $1 | cut -c1-4", "Result copied to clipboard"));
        assert_cmpstr (clipboard_text (), CompareOperator.EQ, "done");
        assert_true (upload (editor, "test -f $1", "No output from command"));
        assert_true (upload (editor, "test -f $1; echo broken >&2; exit 3", "Custom command failed: broken"));
        assert_true (upload (editor, "test -f $1; echo careful >&2", "Warning: careful"));
        assert_true (upload (editor, "echo no file", "Failed to run custom export command"));
        expect_warning ("must include $1");

        settings.show_export_confirm_dialog = true;
        settings.custom_export_command = "touch '%s' $1".printf (home_path ("asked"));
        editor.run ("command");
        answer (editor.window, "Cancel");
        settle (200);
        assert_false (exists (home_path ("asked")));
        editor.run ("command");
        answer (editor.window, "Upload");
        assert_true (wait_until (() => exists (home_path ("asked"))));
        editor.close ();
    }

    private bool is_gone (Gtk.Window window) {
        return the_app ().get_windows ().index (window) < 0;
    }

    private bool closes (MainWindow window) {
        window.close ();
        return wait_until (() => is_gone (window), 2500);
    }

    private void test_closing_asks () {
        var editor = edited ();
        assert_false (closes (editor.window));
        answer (editor.window, "Cancel");
        assert_true (editor.window.visible);

        editor.window.close ();
        var dialog = (ConfirmCloseDialog) dialog_of (editor.window);
        var ask = (Gtk.CheckButton) need (dialog, typeof (Gtk.CheckButton));
        ask.active = true;
        assert_cmpstr (Settings.get_default ().exit_method, CompareOperator.EQ, "none");
        ask.active = false;
        assert_cmpstr (Settings.get_default ().exit_method, CompareOperator.EQ, "confirm");
        dialog.response ("copy");
        dialog.force_close ();
        assert_true (wait_until (() => is_gone (editor.window), 4000));
        assert_cmpint (clipboard_image ().width, CompareOperator.EQ, 400);
    }

    // Without annotations there is nothing to lose
    private void test_closing_unchanged () {
        var editor = new Editor (plain (400, 300));
        editor.window.show_close_confirmation = true;
        assert_cmpstr (Settings.get_default ().exit_method, CompareOperator.EQ, "confirm");
        assert_true (closes (editor.window));
    }

    private MainWindow with_screenshot (string name, out string path) {
        // Without a keyboard no window gets the focus
        Input.get_default ();
        path = save_image (name, plain (400, 300));
        var window = new MainWindow (the_app (), null, path);
        window.fullscreen ();
        window.present ();
        assert_true (wait_until (() => window.image_ready && window.is_active));
        settle (100);
        return window;
    }

    // An annotated screenshot only replaces its file when the user chose that
    private void test_closing_overwrites () {
        var settings = Settings.get_default ();
        settings.exit_method = "none";
        foreach (var overwrite in new bool[] { false, true }) {
            settings.overwrite_screenshot = overwrite;
            string path;
            var window = with_screenshot ("shot.png", out path);
            window.drawing_overlay.adopt_actions ({ new RectAction (at (100, 100), at (200, 200), false, new ToolOption (DrawingMode.SQUARE)) }, 0, 0);
            assert_true (closes (window));
            assert_true (similar (pixel (load_image (path), 101, 150), WHITE) != overwrite);
        }
        settings.overwrite_screenshot = false;
        settings.exit_method = "copy";
        string path;
        assert_true (closes (with_screenshot ("shot.png", out path)));
        assert_true (exists (path));
        assert_true (clipboard_image () != null);
    }

    private void test_trashing_screenshots () {
        string path;
        var window = with_screenshot ("trash-me.png", out path);
        assert_true (window.lookup_action ("delete-screenshots").enabled);
        window.lookup_action ("delete-screenshots").activate (null);
        answer (window, "Cancel");
        assert_true (exists (path));
        window.lookup_action ("delete-screenshots").activate (null);
        answer (window, "Trash");
        assert_false (exists (path));
        assert_false (window.lookup_action ("delete-screenshots").enabled);
        Dialogs.present_delete_screenshots_dialog.begin (window, {});
        Settings.get_default ().exit_method = "none";
        assert_true (closes (window));

        Settings.get_default ().exit_method = "none";
        Settings.get_default ().trash_screenshots_on_close = true;
        window = with_screenshot ("trash-me-too.png", out path);
        assert_true (closes (window));
        assert_false (exists (path));
    }

    private void test_opening_files () {
        var editor = new Editor ();
        Portal.set ("open", save_image ("opened.png", plain (320, 200)));
        editor.run ("open");
        assert_true (wait_until (() => editor.window.image_ready));
        assert_cmpstr (editor.window.image.get_proper_name (), CompareOperator.EQ, "opened.png");
        assert_cmpstr (editor.window.image.get_proper_name (false), CompareOperator.EQ, "opened");
        assert_cmpstr (editor.window.image.get_proper_folder (), CompareOperator.EQ, Path.get_basename (Environment.get_home_dir ()));

        // A broken file leaves the open image alone
        var before = editor.window.image;
        try {
            FileUtils.set_contents (home_path ("broken.png"), "nothing");
        } catch (FileError e) {
            Test.fail ();
        }
        editor.run ("open-path", new Variant.string (home_path ("broken.png")));
        assert_true (editor.says ("Failed to load image"));
        expect_warning ("Error loading image");
        assert_true (editor.window.image == before);

        Portal.calls ();
        editor.run ("open-folder");
        assert_true (wait_until (() => "Open" in Portal.calls ()));
        editor.close ();
    }

    private bool drop (Gtk.Widget widget, Value value) {
        var controllers = widget.observe_controllers ();
        for (var i = 0; i < controllers.get_n_items (); i++) {
            var target = controllers.get_item (i) as Gtk.DropTarget;
            if (target != null)
                return target.drop (value, widget.get_width () / 2, widget.get_height () / 2);
        }
        return false;
    }

    private void test_dropping_files () {
        var editor = new Editor ();
        var file = Value (typeof (File));
        file.set_object (File.new_for_path (save_image ("dropped.png", plain (320, 200))));
        assert_true (drop (need (editor.window, typeof (WelcomePage)), file));
        assert_true (wait_until (() => editor.window.image_ready));
        assert_cmpstr (editor.window.image.get_proper_name (), CompareOperator.EQ, "dropped.png");
        // The next ones are added to the open image, where they were dropped
        settle (300);
        assert_true (drop (editor.window.image_bin, file));
        assert_true (wait_until (() => editor.drawing.actions.size == 1));
        var texture = Value (typeof (Gdk.Texture));
        texture.set_object (plain (50, 50, RED));
        assert_true (drop (editor.window.image_bin, texture));
        assert_true (wait_until (() => editor.drawing.actions.size == 2));
        same_point (editor.drawing.actions[1].pivot (), 160, 100, 8);
        file.set_object (File.new_for_path (home_path ("missing.png")));
        drop (editor.window.image_bin, file);
        settle (200);
        expect_warning ("Failed to add dropped image");
        editor.close ();
    }

    // From a server inside this process, reachable without a network
    private void test_opening_links () {
        var server = new Soup.Server ("server-header", "test");
        var png = new Bytes ({});
        try {
            png = ImageIO.encode (plain (123, 45));
            server.listen_local (0, 0);
        } catch (Error e) {
            error ("Could not start a server: %s", e.message);
        }
        server.add_handler ("/picture.png", (s, message) => {
            message.set_status (200, null);
            message.set_response ("image/png", Soup.MemoryUse.COPY, png.get_data ());
        });
        var port = server.get_uris ().data.get_port ();
        var editor = new Editor ();
        editor.window.import_manager.open (File.new_for_uri ("http://localhost:%d/picture.png".printf (port)));
        assert_true (wait_until (() => editor.window.image_ready));
        assert_cmpint (editor.window.image.texture.width, CompareOperator.EQ, 123);
        editor.window.import_manager.open (File.new_for_uri ("http://localhost:%d/missing.png".printf (port)));
        assert_true (editor.says ("HTTP 404"));
        expect_warning ("HTTP 404");
        editor.close ();
    }

    private void test_corners () {
        // An odd width puts the last pixels in blocks that the graphics card only fills partly
        foreach (var width in new int[] { 400, 401 }) {
            var editor = new Editor (plain (width, 300, BLUE));
            var texture = editor.render ();
            foreach (var x in new int[] { 0, width - 1 })
                foreach (var y in new int[] { 0, 299 })
                    assert_true (similar (pixel (texture, x, y), BLUE, 0));
            editor.close ();
        }
    }

    private void test_large_images () {
        // Two screens wide, in a size that goes to the graphics card in parts
        var editor = new Editor (texture_of (3000, 1500, (x, y) => y < 750 ? RED : BLUE));
        assert_cmpfloat (editor.window.image.unit_scale, CompareOperator.GT, 2);
        editor.input.tap ('r');
        editor.drag (1000, 500, 2000, 1000);
        var texture = editor.render ();
        assert_cmpint (texture.width, CompareOperator.EQ, 3000);
        assert_cmpint (texture.height, CompareOperator.EQ, 1500);
        assert_true (similar (pixel (texture, 100, 100), RED));
        assert_true (similar (pixel (texture, 2900, 1400), BLUE));
        editor.close ();
    }

    private void test_encoding () {
        var texture = texture_of (60, 40, (x, y) => x < 30 ? RED : 0);
        try {
            var png = ImageIO.load_bytes (ImageIO.encode (texture));
            assert_cmphex (pixel (png, 50, 20), CompareOperator.EQ, 0);
            // There is no transparency in this format, so it becomes white
            var jpeg = ImageIO.load_bytes (ImageIO.encode (texture, "image/jpeg", 95));
            assert_true (similar (pixel (jpeg, 50, 20), WHITE, 12));
            assert_true (similar (pixel (jpeg, 10, 20), RED, 12));
            var small = ImageIO.load (File.new_for_path (save_image ("small.png", plain (400, 200))), 100, 100);
            assert_cmpint (small.width, CompareOperator.GE, 100);
        } catch (Error e) {
            stderr.printf ("# %s\n", e.message);
            Test.fail ();
        }
        assert_true (ImageIO.is_supported ("a.png") && ImageIO.is_supported ("b.JPG"));
        assert_false (ImageIO.is_supported ("notes.txt"));
    }

    private void add_export_tests () {
        add ("/gui/export/saving", test_saving);
        add ("/gui/export/saving-fails", test_saving_fails);
        add ("/gui/export/copying", test_copying);
        add ("/gui/export/uploading", test_uploading);
        add ("/gui/export/closing-asks", test_closing_asks);
        add ("/gui/export/closing-asks-unchanged", test_closing_unchanged);
        add ("/gui/export/closing-overwrites", test_closing_overwrites);
        add ("/gui/export/trashing", test_trashing_screenshots);
        add ("/gui/export/opening-files", test_opening_files);
        add ("/gui/export/dropping-files", test_dropping_files);
        add ("/gui/export/opening-links", test_opening_links);
        add ("/gui/export/corners", test_corners);
        add ("/gui/export/large-images", test_large_images);
        add ("/gui/export/encoding", test_encoding);
    }
}
