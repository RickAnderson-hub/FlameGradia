namespace Gd.Tests {
    // Each monitor has its own color, and a grid makes every place on it different
    private uint32 screen_color (int x, int y) {
        var base_color = x < SCREEN_WIDTH ? 0x204060ffu : 0x602040ffu;
        return base_color + ((uint32) (x / 10 % 16) << 24) + ((uint32) (y / 10 % 16) << 16);
    }

    // The capture overlay, opened with a screenshot of all monitors
    private class Capture {
        public Input input = Input.get_default ();
        public GenericArray<CaptureWindow> windows = new GenericArray<CaptureWindow> ();
        public string file;
        public double scale;

        public CaptureWindow window {
            get { return windows[0]; }
        }

        public DrawingOverlay drawing {
            owned get { return (DrawingOverlay) shared (typeof (DrawingOverlay)); }
        }

        public CaptureArea area {
            owned get { return (CaptureArea) shared (typeof (CaptureArea)); }
        }

        public bool is_open {
            get { return the_app ().get_windows ().index (window) >= 0; }
        }

        // There is one for all monitors, inside the window that had the pointer last
        private Gtk.Widget shared (Type type) {
            for (var i = 0; i < windows.length; i++) {
                var found = find (windows[i], type);
                if (found != null)
                    return found;
            }
            return need (window, type);
        }

        public Capture (MainWindow? origin = null) {
            var monitors = Gdk.Display.get_default ().get_monitors ();
            scale = ((Gdk.Monitor) monitors.get_item (0)).scale;
            save_image ("screen.png", texture_of ((int) (SCREEN_WIDTH * scale) * (int) monitors.get_n_items (), (int) (SCREEN_HEIGHT * scale), screen_color));
            Portal.set ("screenshot", "ok");
            the_app ().take_screenshot (true, origin);
            assert_true (wait_until (() => find_windows ().length == monitors.get_n_items ()));
            windows = find_windows ();
            input.wait_for_window (window);
            settle (300);
            file = newest_screenshot ();
        }

        // The monitor at the left comes first
        private GenericArray<CaptureWindow> find_windows () {
            var found = new GenericArray<CaptureWindow> ();
            foreach (var window in the_app ().get_windows ())
                if (window is CaptureWindow && window.get_width () > 100)
                    found.add ((CaptureWindow) window);
            found.sort ((a, b) => left_of (a) - left_of (b));
            return found;
        }

        private static int left_of (Gtk.Window window) {
            return window.get_display ().get_monitor_at_surface (window.get_surface ()).geometry.x;
        }

        public void key (uint key, Gdk.ModifierType state = 0) {
            window.on_key (key, 0, state);
            settle (100);
        }

        public Gdk.Rectangle selected () {
            double x, y, w, h;
            area.get_crop_rectangle (out x, out y, out w, out h);
            var width = SCREEN_WIDTH * windows.length;
            return { (int) Math.round (x * width), (int) Math.round (y * SCREEN_HEIGHT),
                     (int) Math.round (w * width), (int) Math.round (h * SCREEN_HEIGHT) };
        }

        public bool closes () {
            return wait_until (() => {
                foreach (var window in the_app ().get_windows ())
                    if (window is CaptureWindow)
                        return false;
                return true;
            });
        }
    }

    private string? newest_screenshot () {
        string? newest = null;
        var number = 0;
        try {
            var dir = Dir.open (home_path ("Pictures/Screenshots"));
            string? name;
            while ((name = dir.read_name ()) != null) {
                var n = int.parse (name.replace ("Screenshot-", ""));
                if (name.has_prefix ("Screenshot-") && n > number) {
                    number = n;
                    newest = home_path ("Pictures/Screenshots/" + name);
                }
            }
        } catch (FileError e) {
            Test.fail ();
        }
        return newest;
    }

    private void same_area (Gdk.Rectangle actual, int x, int y, int width, int height, int tolerance = 1) {
        stdout.printf ("# area %d %d %d %d\n", actual.x, actual.y, actual.width, actual.height);
        assert_cmpint ((actual.x - x).abs (), CompareOperator.LE, tolerance);
        assert_cmpint ((actual.y - y).abs (), CompareOperator.LE, tolerance);
        assert_cmpint ((actual.width - width).abs (), CompareOperator.LE, tolerance);
        assert_cmpint ((actual.height - height).abs (), CompareOperator.LE, tolerance);
    }

    private MainWindow? editor_window () {
        MainWindow? editor = null;
        wait_until (() => {
            foreach (var window in the_app ().get_windows ())
                if (window is MainWindow && ((MainWindow) window).image_ready)
                    editor = (MainWindow) window;
            return editor != null;
        });
        assert_nonnull (editor);
        return editor;
    }

    private void close_editors () {
        Settings.get_default ().exit_method = "none";
        foreach (var window in the_app ().get_windows ().copy ())
            window.close ();
        wait_until (() => the_app ().get_windows () == null, 3000);
    }

    private void test_copied_area () {
        var capture = new Capture ();
        assert_true (exists (capture.file));
        capture.input.drag (200, 150, 600, 450);
        same_area (capture.selected (), 200, 150, 400, 300);
        capture.input.tap (Gdk.Key.c, Gdk.Key.Control_L);
        assert_true (capture.closes ());
        // The copy is in the clipboard, so the screenshot itself is no longer needed
        assert_false (exists (capture.file));
        var copied = clipboard_image ();
        assert_cmpint ((copied.width - (int) (400 * capture.scale)).abs (), CompareOperator.LE, 2);
        var x = (int) (205 * capture.scale);
        assert_true (similar (pixel (copied, 5, 5), screen_color (x, (int) (155 * capture.scale)), 6));
    }

    private void test_cancelled () {
        var capture = new Capture ();
        capture.input.drag (200, 150, 600, 450);
        capture.input.tap (Gdk.Key.Escape);
        assert_true (capture.closes ());
        assert_false (exists (capture.file));

        capture = new Capture ();
        capture.key (Gdk.Key.q, Gdk.ModifierType.CONTROL_MASK);
        assert_true (capture.closes ());
        assert_false (exists (capture.file));
    }

    private void test_escape_goes_back () {
        var capture = new Capture ();
        capture.input.drag (200, 150, 700, 550);
        capture.key (Gdk.Key.space);
        assert_true (need (capture.window, typeof (Gtk.Revealer), (w) => ((Gtk.Revealer) w).transition_type == Gtk.RevealerTransitionType.SLIDE_RIGHT).visible);
        capture.key (Gdk.Key.Escape);
        assert_true (capture.is_open);
        capture.key (Gdk.Key.r);
        capture.input.drag (300, 250, 400, 350);
        capture.key (Gdk.Key.s);
        capture.input.click (301, 280);
        assert_true (capture.drawing.has_selection);
        capture.key (Gdk.Key.Escape);
        assert_false (capture.drawing.has_selection);
        assert_true (capture.is_open);
        capture.key (Gdk.Key.Escape);
        assert_true (capture.closes ());
        assert_false (exists (capture.file));
    }

    private void test_whole_screen () {
        var capture = new Capture ();
        capture.key (Gdk.Key.Return);
        assert_true (capture.closes ());
        assert_cmpint (clipboard_image ().width, CompareOperator.EQ, (int) (SCREEN_WIDTH * capture.scale));
    }

    private void test_changed_area () {
        var capture = new Capture ();
        capture.input.drag (300, 200, 700, 500);
        // By an edge, by a corner and in the middle
        capture.input.drag (700, 350, 800, 350);
        same_area (capture.selected (), 300, 200, 500, 300, 2);
        capture.input.drag (300, 200, 250, 150);
        same_area (capture.selected (), 250, 150, 550, 350, 2);
        capture.input.drag (500, 300, 550, 340);
        same_area (capture.selected (), 300, 190, 550, 350, 2);
        // With Shift both sides move
        capture.input.hold (Gdk.Key.Shift_L);
        capture.input.drag (850, 365, 880, 365);
        capture.input.let_go (Gdk.Key.Shift_L);
        same_area (capture.selected (), 270, 190, 610, 350, 3);

        capture.area.set_crop_rectangle (0.25, 0.25, 0.5, 0.5);
        settle ();
        var before = capture.selected ();
        for (var i = 0; i < 10; i++) {
            capture.key (Gdk.Key.Right);
            capture.key (Gdk.Key.Down, Gdk.ModifierType.SHIFT_MASK);
            capture.key (Gdk.Key.Left, Gdk.ModifierType.SHIFT_MASK | Gdk.ModifierType.CONTROL_MASK);
        }
        var step = (int) Math.round (10 / capture.scale);
        same_area (capture.selected (), before.x + 2 * step, before.y, before.width - 2 * step, before.height + step, 2);
        capture.key (Gdk.Key.Up);
        capture.key (Gdk.Key.Left);
        capture.key (Gdk.Key.Left, Gdk.ModifierType.CONTROL_MASK);

        capture.key (Gdk.Key.a, Gdk.ModifierType.CONTROL_MASK);
        same_area (capture.selected (), 0, 0, SCREEN_WIDTH, SCREEN_HEIGHT);
        // At the edge of the screen it cannot move any further
        capture.key (Gdk.Key.Left);
        same_area (capture.selected (), 0, 0, SCREEN_WIDTH, SCREEN_HEIGHT);
        capture.key (Gdk.Key.BackSpace, Gdk.ModifierType.CONTROL_MASK);
        assert_false (capture.area.has_crop ());
        capture.key (Gdk.Key.Escape);
        assert_true (capture.closes ());
    }

    private void test_drawing_on_screen () {
        var capture = new Capture ();
        // Chosen before there is an area to draw in
        capture.key (Gdk.Key.d);
        capture.input.drag (200, 150, 1000, 650);
        settle (200);
        assert_true (capture.drawing.options.mode == DrawingMode.ARROW && capture.drawing.options.line_style == LineStyle.LINE);
        string keys = "darcbmpfn";
        for (var i = 0; i < keys.length; i++) {
            capture.input.tap (keys[i]);
            capture.input.drag (250 + i % 4 * 180, 200 + i / 4 * 140, 350 + i % 4 * 180, 290 + i / 4 * 140);
            assert_cmpint (capture.drawing.actions.size, CompareOperator.EQ, i + 1);
        }
        capture.input.tap (Gdk.Key.F5);
        capture.key (Gdk.Key.z, Gdk.ModifierType.CONTROL_MASK);
        assert_cmpint (capture.drawing.actions.size, CompareOperator.EQ, keys.length - 1);
        capture.key (Gdk.Key.z, Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK);
        assert_cmpint (capture.drawing.actions.size, CompareOperator.EQ, keys.length);

        capture.input.tap ('t');
        capture.input.click (400, 600);
        capture.input.type ("sq");
        assert_true (capture.drawing.text_editing);
        capture.input.tap (Gdk.Key.Escape);
        assert_cmpstr (((TextAction) capture.drawing.actions.last ()).text, CompareOperator.EQ, "sq");
        assert_true (capture.is_open);

        // What was drawn is part of the copy
        var shape = capture.drawing.actions[2];
        assert_true (shape is RectAction);
        capture.input.tap (Gdk.Key.c, Gdk.Key.Control_L);
        assert_true (capture.closes ());
        var copied = clipboard_image ();
        var edge = pixel (copied, (int) (411 * capture.scale), (int) (90 * capture.scale));
        assert_false (similar (edge, screen_color ((int) (611 * capture.scale), (int) (240 * capture.scale)), 40));
    }

    private void test_saved_file () {
        var capture = new Capture ();
        capture.input.drag (200, 150, 600, 450);
        Portal.set ("save", home_path ("area.png"));
        capture.key (Gdk.Key.s, Gdk.ModifierType.CONTROL_MASK);
        assert_true (capture.closes ());
        assert_cmpint ((load_image (home_path ("area.png")).width - (int) (400 * capture.scale)).abs (), CompareOperator.LE, 2);
        assert_false (exists (capture.file));

        // Saving over the screenshot must not delete the result
        capture = new Capture ();
        capture.input.drag (200, 150, 600, 450);
        Portal.set ("save", capture.file);
        capture.key (Gdk.Key.s, Gdk.ModifierType.CONTROL_MASK);
        assert_true (capture.closes ());
        assert_true (exists (capture.file));
        assert_cmpint ((load_image (capture.file).width - (int) (400 * capture.scale)).abs (), CompareOperator.LE, 2);

        // After a mistake the overlay stays, with everything in it
        capture = new Capture ();
        capture.input.drag (200, 150, 600, 450);
        foreach (var path in new string[] { home_path ("area.bmp"), "/no/such/folder/area.png" }) {
            Portal.set ("save", path);
            capture.key (Gdk.Key.s, Gdk.ModifierType.CONTROL_MASK);
            settle (300);
            assert_true (capture.is_open);
            assert_true (exists (capture.file));
        }
        expect_warning ("Unsupported image file extension");
        expect_warning ("Export Failed");
        capture.key (Gdk.Key.Escape);
        assert_true (capture.closes ());
    }

    private void test_continued_in_editor () {
        var capture = new Capture ();
        capture.input.drag (200, 150, 600, 450);
        settle (100);
        capture.key (Gdk.Key.r);
        capture.input.drag (300, 250, 400, 350);
        capture.key (Gdk.Key.o, Gdk.ModifierType.CONTROL_MASK);
        assert_true (capture.closes ());
        var editor = editor_window ();
        // The annotation is at the same place, now counted from the corner of the area
        var action = editor.drawing_overlay.actions[0];
        var unit = editor.composition.unit_scale;
        assert_cmpfloat_with_epsilon (action.bounds ().get_x () * unit, 100 * capture.scale, 3 * capture.scale);
        assert_cmpfloat_with_epsilon (action.bounds ().get_y () * unit, 100 * capture.scale, 3 * capture.scale);
        assert_cmpint ((load_image (capture.file).width - (int) (400 * capture.scale)).abs (), CompareOperator.LE, 2);

        // From an editor with an image it opens a new window, and the first one comes back
        capture = new Capture (editor);
        capture.input.drag (100, 100, 400, 300);
        capture.key (Gdk.Key.o, Gdk.ModifierType.CONTROL_MASK);
        assert_true (capture.closes ());
        assert_true (wait_until (() => the_app ().get_windows ().length () == 2));
        assert_true (wait_until (() => editor.visible));
        close_editors ();
    }

    private void test_returns_to_editor () {
        var editor = new Editor (plain (400, 300));
        var capture = new Capture (editor.window);
        capture.key (Gdk.Key.Escape);
        assert_true (capture.closes ());
        assert_true (wait_until (() => editor.window.visible && editor.window.is_active));

        // The button in the editor does the same
        editor.run ("screenshot");
        assert_true (wait_until (() => newest_screenshot () != null && exists (newest_screenshot ())));
        settle (600);
        assert_false (editor.window.visible);
        foreach (var window in the_app ().get_windows ())
            if (window is CaptureWindow)
                ((CaptureWindow) window).on_key (Gdk.Key.Escape, 0, 0);
        assert_true (capture.closes ());
        assert_true (wait_until (() => editor.window.visible && editor.window.is_active));

        // An empty one is used for the capture itself
        editor.close ();
        close_editors ();
        editor = new Editor ();
        capture = new Capture (editor.window);
        capture.input.drag (100, 100, 400, 300);
        // Sharing starts there too, here with a command that needs no connection
        Settings.get_default ().show_export_confirm_dialog = false;
        Settings.get_default ().custom_export_command = "cp \"$1\" '%s'".printf (home_path ("shared.png"));
        capture.key (Gdk.Key.m, Gdk.ModifierType.CONTROL_MASK);
        assert_true (capture.closes ());
        assert_true (wait_until (() => editor.window.image_ready));
        assert_true (wait_until (() => load_image (home_path ("shared.png")) != null));
        assert_true (editor.says ("No output from command"));
        close_editors ();
    }

    private void test_side_panel () {
        var capture = new Capture ();
        capture.input.drag (400, 150, 900, 550);
        settle (100);
        click_button (capture.window, "Open Tool Settings (Space)");
        settle (300);
        var sidebar = (ImageSidebar) need (capture.window, typeof (ImageSidebar));
        assert_true (wait_until (() => sidebar.capture_preview.paintable != null));
        // The preview and the copy have the frame, the overlay itself does not
        Settings.get_default ().image_padding = 20;
        sidebar.background_selector.current_mode = "solid";
        sidebar.background_selector.solid.color = "#00ff00";
        sidebar.background_selector.solid.changed ();
        settle (800);
        capture.key (Gdk.Key.space);
        capture.key (Gdk.Key.c, Gdk.ModifierType.CONTROL_MASK);
        assert_true (capture.closes ());
        var copied = clipboard_image ();
        assert_cmpint (copied.width, CompareOperator.GT, (int) (500 * capture.scale));
        assert_true (similar (pixel (copied, 3, 3), GREEN));
    }

    private void test_delete_in_the_panel () {
        Settings.get_default ().background_mode = "gradient";
        var capture = new Capture ();
        capture.input.drag (500, 150, 1000, 600);
        settle (100);
        capture.key (Gdk.Key.r);
        capture.input.drag (600, 250, 800, 400);
        capture.key (Gdk.Key.s);
        capture.input.click (601, 290);
        assert_true (capture.drawing.has_selection);
        capture.key (Gdk.Key.space);
        settle (400);
        var bar = (GradientEditor) need (capture.window, typeof (GradientEditor));
        bar.set_gradient_data ({ GradientStep () { position = 0, color = "#ff0000" }, GradientStep () { position = 0.5, color = "#00ff00" },
                                 GradientStep () { position = 1, color = "#0000ff" } });
        settle ();
        // Only the color that has the focus, not the selected annotation
        bar.get_first_child ().grab_focus ();
        capture.input.tap (Gdk.Key.Delete);
        assert_cmpint (bar.get_gradient_data ().length, CompareOperator.EQ, 2);
        assert_cmpint (capture.drawing.actions.size, CompareOperator.EQ, 1);
        capture.key (Gdk.Key.Escape);
        capture.input.tap (Gdk.Key.Delete);
        assert_cmpint (capture.drawing.actions.size, CompareOperator.EQ, 0);
        capture.key (Gdk.Key.Escape);
        assert_true (capture.closes ());
    }

    private void test_color_wheel () {
        var capture = new Capture ();
        capture.input.drag (200, 150, 900, 600);
        settle (100);
        capture.key (Gdk.Key.r);
        var wheel = (ColorWheel) need (capture.window, typeof (ColorWheel));
        capture.input.click (500, 400, 0x111);
        settle (300);
        assert_true (wheel.visible);
        click_button (wheel, "Yellow");
        assert_true (capture.drawing.options.primary_color.equal ({ 1, 1, 0, 1 }));
        settle (300);
        capture.input.click (500, 400, 0x111);
        settle (300);
        need (wheel, typeof (Gtk.Button), (w) => ((Gtk.Button) w).icon_name == "color-symbolic").activate ();
        settle (100);
        pick_color ({ 0, 0, 1, 1 });
        assert_true (capture.drawing.options.primary_color.equal ({ 0, 0, 1, 1 }));
        // The wheel of the mouse changes the thickness
        var size = capture.drawing.options.size;
        capture.input.move (500, 400);
        for (var i = 0; i < 9; i++)
            capture.input.scroll (-1);
        assert_cmpint (capture.drawing.options.size, CompareOperator.GT, size);
        capture.key (Gdk.Key.Escape);
        assert_true (capture.closes ());
    }

    private void test_pictures_and_pasting () {
        var capture = new Capture ();
        capture.input.drag (200, 150, 900, 600);
        settle (100);
        Portal.set ("open", save_image ("red.png", plain (80, 80, RED)));
        ((Gtk.Widget) capture.window).activate_action ("win.add-image", null);
        assert_true (wait_until (() => capture.drawing.actions.size == 1));
        capture.key (Gdk.Key.c, 0);
        capture.key (Gdk.Key.s);
        settle (100);
        capture.input.click (640, 400);
        capture.key (Gdk.Key.x, Gdk.ModifierType.CONTROL_MASK);
        assert_cmpint (capture.drawing.actions.size, CompareOperator.EQ, 0);
        capture.key (Gdk.Key.v, Gdk.ModifierType.CONTROL_MASK);
        assert_cmpint (capture.drawing.actions.size, CompareOperator.EQ, 1);
        capture.key (Gdk.Key.Delete);
        assert_cmpint (capture.drawing.actions.size, CompareOperator.EQ, 0);

        Portal.set ("open", home_path ("missing.png"));
        ((Gtk.Widget) capture.window).activate_action ("win.add-image", null);
        settle (300);
        expect_warning ("Failed to add image");
        assert_true (capture.is_open);
        capture.key (Gdk.Key.Escape);
        assert_true (capture.closes ());
    }

    private void test_text_from_screen () {
        if (!OCR.is_available () || !OCR.get_default ().has_models ()) {
            Test.skip ("Tesseract or its models are not installed");
            return;
        }
        var capture = new Capture ();
        capture.input.drag (200, 150, 900, 600);
        ((Gtk.Widget) capture.window).activate_action ("capture.ocr", null);
        need (capture.window, typeof (CaptureButtons)).activate_action ("capture.ocr", null);
        var dialog = dialog_of (capture.window);
        assert_true (dialog is OCRDialog);
        settle (300);
        close_dialog (dialog);
        assert_true (capture.is_open);
        capture.key (Gdk.Key.Escape);
        assert_true (capture.closes ());
    }

    private void test_buttons () {
        var capture = new Capture ();
        capture.input.drag (400, 250, 800, 550);
        settle (300);
        var buttons = need (capture.window, typeof (CaptureButtons));
        assert_true (buttons.visible);
        capture.input.click_widget (button_named (buttons, "Rectangle (R)"));
        assert_true (capture.drawing.options.mode == DrawingMode.SQUARE);
        assert_true (button_named (buttons, "Rectangle (R)").has_css_class ("active"));
        capture.input.click_widget (button_named (buttons, "Line (D)"));
        assert_true (capture.drawing.options.line_style == LineStyle.LINE);
        capture.input.click_widget (button_named (buttons, "Cancel (Esc)"));
        assert_true (capture.closes ());
        assert_false (exists (capture.file));
    }

    private void test_windows_are_freed () {
        var capture = new Capture ();
        var freed = 0;
        var count = capture.windows.length;
        capture.windows.foreach ((window) => window.weak_ref (() => freed++));
        capture.input.drag (200, 150, 600, 450);
        settle (100);
        capture.key (Gdk.Key.r);
        capture.input.drag (300, 250, 400, 350);
        capture.key (Gdk.Key.space);
        settle (300);
        capture.key (Gdk.Key.Escape);
        capture.key (Gdk.Key.Escape);
        assert_true (capture.closes ());
        capture = null;
        assert_true (wait_until (() => freed == count, 5000));
    }

    private void test_cancelled_early () {
        save_image ("screen.png", plain (SCREEN_WIDTH, SCREEN_HEIGHT));
        Portal.set ("screenshot", "wait");
        var before = newest_screenshot ();
        the_app ().take_screenshot (true);
        CaptureWindow? window = null;
        wait_until (() => {
            foreach (var other in the_app ().get_windows ())
                if (other is CaptureWindow)
                    window = (CaptureWindow) other;
            return window != null;
        });
        settle (300);
        // A second request does nothing while the first one is open
        var count = the_app ().get_windows ().length ();
        the_app ().take_screenshot (true);
        settle (100);
        assert_cmpuint (the_app ().get_windows ().length (), CompareOperator.EQ, count);
        window.on_key (Gdk.Key.Escape, 0, 0);
        settle (400);
        // The screenshot arrives after all, and is not left behind
        Portal.set ("screenshot", "ok");
        settle (400);
        assert_cmpuint (the_app ().get_windows ().length (), CompareOperator.EQ, 0);
        assert_cmpstr (newest_screenshot (), CompareOperator.EQ, before);
    }

    private void test_missing_permission () {
        save_image ("screen.png", plain (SCREEN_WIDTH, SCREEN_HEIGHT));
        Portal.set ("screenshot", "refused");
        the_app ().take_screenshot (true);
        CapturePermission? window = null;
        wait_until (() => {
            foreach (var other in the_app ().get_windows ())
                if (other is CapturePermission)
                    window = (CapturePermission) other;
            return window != null;
        });
        assert_nonnull (window);
        settle (400);
        click_button (window, "Continue");
        settle (300);
        assert_true (button_named (window, "Continue").sensitive);
        assert_nonnull (find (window, typeof (Adw.StatusPage), (w) => "not allowed" in ((Adw.StatusPage) w).description));

        // Once it is allowed the overlay opens by itself
        Portal.set ("screenshot", "ok");
        click_button (window, "Continue");
        CaptureWindow? overlay = null;
        assert_true (wait_until (() => {
            foreach (var other in the_app ().get_windows ())
                if (other is CaptureWindow && other.get_width () > 100)
                    overlay = (CaptureWindow) other;
            return overlay != null;
        }));
        settle (300);
        overlay.on_key (Gdk.Key.Escape, 0, 0);
        settle (600);
        assert_cmpuint (the_app ().get_windows ().length (), CompareOperator.EQ, 0);
    }

    private void test_failed_screenshot () {
        var editor = new Editor (plain (400, 300));
        foreach (var answer in new string[] { "cancelled", "broken" }) {
            Portal.set ("screenshot", answer);
            the_app ().take_screenshot (true, editor.window);
            settle (900);
            assert_cmpuint (the_app ().get_windows ().length (), CompareOperator.EQ, 1);
            assert_true (editor.window.visible);
        }
        expect_warning ("Screenshot failed");
        expect_warning ("Failed to load screenshot");
        Portal.set ("screenshot", "ok");
        editor.close ();
        close_editors ();
    }

    private void test_full_screenshot () {
        save_image ("screen.png", plain (SCREEN_WIDTH, SCREEN_HEIGHT));
        Portal.set ("screenshot", "ok");
        the_app ().activate_action ("take-fullscreen-screenshot", null);
        assert_cmpint (editor_window ().image.texture.width, CompareOperator.EQ, SCREEN_WIDTH);
        close_editors ();
    }

    private void test_with_animations () {
        set_animations (true);
        var capture = new Capture ();
        capture.input.drag (200, 150, 600, 450);
        settle (300);
        capture.input.tap (Gdk.Key.Escape);
        assert_true (capture.closes ());
        assert_false (exists (capture.file));
        set_animations (false);
    }

    private void test_two_monitors () {
        var capture = new Capture ();
        assert_cmpint (capture.windows.length, CompareOperator.EQ, 2);
        capture.input.drag (200, 150, 600, 450);
        same_area (capture.selected (), 200, 150, 400, 300);
        assert_nonnull (find (capture.windows[0], typeof (CaptureButtons)));
        // A new area on the other monitor replaces the first one, and the buttons go with it
        capture.key (Gdk.Key.BackSpace, Gdk.ModifierType.CONTROL_MASK);
        capture.input.drag (SCREEN_WIDTH + 100, 100, SCREEN_WIDTH + 500, 400);
        settle (200);
        same_area (capture.selected (), SCREEN_WIDTH + 100, 100, 400, 300);
        assert_nonnull (find (capture.windows[1], typeof (CaptureButtons)));
        // Keys work from either window
        capture.key (Gdk.Key.r);
        assert_true (capture.drawing.options.mode == DrawingMode.SQUARE);
        capture.key (Gdk.Key.c, Gdk.ModifierType.CONTROL_MASK);
        assert_true (capture.closes ());
        assert_true (similar (pixel (clipboard_image (), 5, 5), screen_color (SCREEN_WIDTH + 105, 105), 6));
    }

    private void same_pixels (Gdk.Texture image, int left, int top) {
        for (var x = 5; x < image.width; x += 45)
            assert_true (similar (pixel (image, x, 25), screen_color (left + x, top + 25), 6));
    }

    private void test_across_monitors () {
        var capture = new Capture ();
        capture.input.drag (980, 150, 1680, 450);
        same_area (capture.selected (), 980, 150, 700, 300);
        // The buttons are on the monitor with the larger part
        assert_nonnull (find (capture.windows[1], typeof (CaptureButtons)));
        // An edge on one monitor can be pulled onto the other, and the whole area can move between them
        capture.input.drag (1680, 300, 1200, 300);
        same_area (capture.selected (), 980, 150, 220, 300, 2);
        assert_nonnull (find (capture.windows[0], typeof (CaptureButtons)));
        capture.input.drag (1090, 220, 1890, 220);
        same_area (capture.selected (), 1780, 150, 220, 300, 2);
        assert_nonnull (find (capture.windows[1], typeof (CaptureButtons)));
        capture.key (Gdk.Key.c, Gdk.ModifierType.CONTROL_MASK);
        assert_true (capture.closes ());

        // Started on the other monitor
        capture = new Capture ();
        capture.input.drag (1680, 450, 980, 150);
        same_area (capture.selected (), 980, 150, 700, 300);
        capture.key (Gdk.Key.c, Gdk.ModifierType.CONTROL_MASK);
        assert_true (capture.closes ());
        var copied = clipboard_image ();
        assert_cmpint (copied.width, CompareOperator.EQ, 700);
        assert_cmpint (copied.height, CompareOperator.EQ, 300);
        same_pixels (copied, 980, 150);
    }

    private void test_drawing_across_monitors () {
        var capture = new Capture ();
        capture.input.drag (680, 100, 1880, 600);
        settle (200);
        capture.key (Gdk.Key.r);
        capture.input.drag (1180, 200, 1380, 300);
        assert_cmpint (capture.drawing.actions.size, CompareOperator.EQ, 1);
        var unit = LoadedImage.compute_unit_scale (SCREEN_WIDTH, SCREEN_HEIGHT);
        var box = capture.drawing.actions[0].bounds ();
        assert_cmpfloat_with_epsilon (box.get_x () * unit, 1180, 4);
        assert_cmpfloat_with_epsilon (box.get_width () * unit, 200, 8);

        // Typing works on both monitors, and pointing at the other one does not end it
        var texts = 0;
        foreach (var x in new int[] { 900, 1500 }) {
            capture.input.tap ('t');
            capture.input.click (x, 450);
            capture.input.type ("sq");
            assert_true (capture.drawing.text_editing);
            capture.input.move (x == 900 ? 1500 : 900, 550);
            settle (100);
            capture.input.type ("r");
            assert_true (capture.drawing.text_editing);
            capture.input.tap (Gdk.Key.Escape);
            texts++;
            assert_cmpint (capture.drawing.actions.size, CompareOperator.EQ, 1 + texts);
            assert_cmpstr (((TextAction) capture.drawing.actions.last ()).text, CompareOperator.EQ, "sqr");
        }
        // A click on the other monitor also ends it
        capture.input.tap ('t');
        capture.input.click (900, 520);
        capture.input.type ("sq");
        capture.input.click (1500, 550);
        assert_false (capture.drawing.text_editing);
        assert_cmpint (capture.drawing.actions.size, CompareOperator.EQ, 4);

        // The edges are drawn inside the rectangle, on both monitors
        capture.key (Gdk.Key.c, Gdk.ModifierType.CONTROL_MASK);
        assert_true (capture.closes ());
        var copied = clipboard_image ();
        assert_cmpint (copied.width, CompareOperator.EQ, 1200);
        foreach (var x in new int[] { 1182, 1377 })
            assert_false (similar (pixel (copied, x - 680, 150), screen_color (x, 250), 40));
    }

    private void test_one_of_two_monitors () {
        for (var i = 0; i < 2; i++) {
            var left = i * SCREEN_WIDTH;
            var capture = new Capture ();
            capture.input.move (left + 300, 300);
            settle (100);
            capture.windows[i].on_key (Gdk.Key.Return, 0, 0);
            assert_true (capture.closes ());
            assert_cmpint (clipboard_image ().width, CompareOperator.EQ, SCREEN_WIDTH);
            same_pixels (clipboard_image (), left, 0);

            capture = new Capture ();
            capture.input.move (left + 300, 300);
            settle (100);
            capture.windows[i].on_key (Gdk.Key.a, 0, Gdk.ModifierType.CONTROL_MASK);
            same_area (capture.selected (), left, 0, SCREEN_WIDTH, SCREEN_HEIGHT);
            // An added picture goes to the middle of that monitor
            Portal.set ("open", save_image ("red.png", plain (80, 80, RED)));
            ((Gtk.Widget) capture.windows[i]).activate_action ("win.add-image", null);
            assert_true (wait_until (() => capture.drawing.actions.size == 1));
            var box = capture.drawing.actions[0].bounds ();
            var unit = LoadedImage.compute_unit_scale (SCREEN_WIDTH, SCREEN_HEIGHT);
            assert_cmpfloat_with_epsilon ((box.get_x () + box.get_width () / 2) * unit, left + SCREEN_WIDTH / 2, 3);
            capture.drawing.deselect ();
            capture.key (Gdk.Key.Escape);
            assert_true (capture.closes ());
        }
    }

    private void add_capture_tests () {
        if (Gdk.Display.get_default ().get_monitors ().get_n_items () > 1) {
            add ("/capture/two-monitors", test_two_monitors);
            add ("/capture/across-monitors", test_across_monitors);
            add ("/capture/drawing-across-monitors", test_drawing_across_monitors);
            add ("/capture/one-of-two-monitors", test_one_of_two_monitors);
            add ("/capture/animations", test_with_animations);
            add ("/capture/cancelled", test_cancelled);
            add ("/capture/freed", test_windows_are_freed);
            return;
        }
        add ("/capture/copied-area", test_copied_area);
        add ("/capture/cancelled", test_cancelled);
        add ("/capture/escape", test_escape_goes_back);
        add ("/capture/whole-screen", test_whole_screen);
        add ("/capture/changed-area", test_changed_area);
        add ("/capture/drawing", test_drawing_on_screen);
        add ("/capture/saved-file", test_saved_file);
        add ("/capture/editor", test_continued_in_editor);
        add ("/capture/returns", test_returns_to_editor);
        add ("/capture/side-panel", test_side_panel);
        add ("/capture/delete-in-panel", test_delete_in_the_panel);
        add ("/capture/color-wheel", test_color_wheel);
        add ("/capture/pictures", test_pictures_and_pasting);
        add ("/capture/text", test_text_from_screen);
        add ("/capture/buttons", test_buttons);
        add ("/capture/freed", test_windows_are_freed);
        add ("/capture/cancelled-early", test_cancelled_early);
        add ("/capture/permission", test_missing_permission);
        add ("/capture/failed", test_failed_screenshot);
        add ("/capture/full-screenshot", test_full_screenshot);
        add ("/capture/animations", test_with_animations);
    }
}
