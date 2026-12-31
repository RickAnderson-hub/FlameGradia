namespace Gd.Tests {
    private void test_drawing_tools () {
        var editor = new Editor (plain (800, 600));
        var actions = editor.drawing.actions;
        // Every tool by its key, drawn next to each other
        Type[] types = { typeof (StrokeAction), typeof (ArrowAction), typeof (ArrowAction), typeof (RectAction), typeof (CircleAction),
                         typeof (CensorAction), typeof (HighlighterAction), typeof (SpotlightAction), typeof (NumberStampAction) };
        string keys = "pdarcbmfn";
        for (var i = 0; i < types.length; i++) {
            editor.input.tap (keys[i]);
            editor.drag (60 + i % 5 * 140, 60 + i / 5 * 150, 150 + i % 5 * 140, 130 + i / 5 * 150);
            assert_cmpint (actions.size, CompareOperator.EQ, i + 1);
            assert_true (actions[i].get_type () == types[i]);
        }
        assert_true (actions[1].options.line_style == LineStyle.LINE && actions[2].options.line_style == LineStyle.ARROW);
        same_rect (actions[3].bounds (), 480, 60, 90, 70, 2);

        editor.input.tap (Gdk.Key.z, Gdk.Key.Control_L);
        assert_cmpint (actions.size, CompareOperator.EQ, 8);
        editor.run ("redo");
        assert_cmpint (actions.size, CompareOperator.EQ, 9);
        editor.run ("clear");
        assert_cmpint (actions.size, CompareOperator.EQ, 0);
        assert_false (editor.enabled ("clear"));
        editor.run ("undo");
        assert_cmpint (actions.size, CompareOperator.EQ, 9);
        editor.close ();
    }

    private void test_drawn_pixels () {
        var editor = new Editor (plain (400, 300));
        Settings.get_default ().background_mode = "none";
        editor.input.tap ('r');
        editor.window.sidebar.drawing_tools_group.pick_color ({ 0, 0, 1, 1 });
        editor.drag (100, 50, 200, 150);
        var texture = editor.render ();
        assert_cmpint (texture.width, CompareOperator.EQ, 400);
        assert_true (similar (pixel (texture, 102, 100), BLUE));
        assert_true (similar (pixel (texture, 150, 100), WHITE));
        assert_true (similar (pixel (texture, 300, 100), WHITE));
        assert_true (similar (pixel (editor.render (false), 102, 100), WHITE));
        editor.close ();
    }

    private void test_censor_hides () {
        var editor = new Editor (texture_of (400, 300, (x, y) => (x / 4 + y / 4) % 2 == 0 ? BLACK : WHITE));
        editor.input.tap ('b');
        editor.drag (100, 50, 300, 200);
        var texture = editor.render ();
        // Neighbours in the pattern can no longer be told apart
        var different = 0;
        for (var x = 130; x < 270; x += 4)
            if (!similar (pixel (texture, x, 121), pixel (texture, x + 4, 121), 90))
                different++;
        assert_cmpint (different, CompareOperator.LT, 10);
        assert_true (similar (pixel (texture, 40, 41), pixel (texture, 48, 41)));
        editor.close ();
    }

    private void test_constrained_drawing () {
        var editor = new Editor (plain (800, 600));
        editor.input.tap ('r');
        editor.input.hold (Gdk.Key.Shift_L);
        editor.drag (100, 100, 300, 180);
        editor.input.let_go (Gdk.Key.Shift_L);
        var bounds = editor.drawing.actions[0].bounds ();
        assert_cmpfloat_with_epsilon (bounds.get_width (), bounds.get_height (), 1);
        // A spotlight that is too small to see is not kept
        editor.input.tap ('f');
        editor.drag (400, 100, 410, 105);
        assert_cmpint (editor.drawing.actions.size, CompareOperator.EQ, 1);
        // Outside of the picture nothing is drawn
        editor.input.drag_widget (editor.window.image_bin, 0.5, 0.005, 0.6, 0.006);
        assert_cmpint (editor.drawing.actions.size, CompareOperator.EQ, 1);
        editor.close ();
    }

    private void test_highlighted_text () {
        // Highlighting follows the line of text below it, not the pointer
        var editor = new Editor (texture_of (600, 400, (x, y) => x > 50 && x < 550 && y >= 150 && y < 164 && x % 8 < 3 ? BLACK : WHITE));
        editor.input.tap ('m');
        editor.move (200, 160);
        editor.drag (200, 160, 400, 154);
        var action = (HighlighterAction) editor.drawing.actions[0];
        assert_cmpint (action.points.length, CompareOperator.EQ, 2);
        assert_cmpfloat_with_epsilon (action.points[0].at.y, 157, 2);
        assert_cmpfloat (action.points[0].at.y, CompareOperator.EQ, action.points[1].at.y);
        editor.close ();
    }

    private RectAction drawn_square (Editor editor, double x = 200, double y = 200) {
        editor.input.tap ('r');
        editor.drag (x, y, x + 200, y + 150);
        editor.input.tap ('s');
        return (RectAction) editor.drawing.actions.last ();
    }

    private void test_selecting () {
        var editor = new Editor (plain (800, 600));
        var drawing = editor.drawing;
        var rect = drawn_square (editor);
        editor.click (202, 275);
        assert_true (drawing.selected_action == rect);
        // Away from the handles in the middle and at the corners
        editor.drag (201, 238, 251, 258);
        same_rect (rect.bounds (), 250, 220, 200, 150, 2);

        // By its corner, then with the round button above it
        editor.move (450, 370);
        editor.drag (450, 370, 500, 400);
        same_rect (rect.bounds (), 250, 220, 250, 180, 2);
        var knob = editor.place (375, 220);
        editor.input.move (knob.x, knob.y - 30);
        editor.input.drag (knob.x, knob.y - 30, knob.x + 300, knob.y + 30 + (editor.place (0, 180).y - editor.place (0, 0).y) / 2);
        assert_cmpfloat (rect.angle.abs (), CompareOperator.GT, 1);
        drawing.undo ();
        assert_cmpfloat (rect.angle, CompareOperator.EQ, 0);

        // One undo for each drag
        drawing.undo ();
        drawing.undo ();
        same_rect (rect.bounds (), 200, 200, 200, 150, 2);

        editor.click (202, 275);
        editor.input.tap (Gdk.Key.Escape);
        assert_false (drawing.has_selection);
        editor.click (202, 275);
        editor.input.tap (Gdk.Key.Delete);
        assert_cmpint (drawing.actions.size, CompareOperator.EQ, 0);
        editor.close ();
    }

    private void test_selecting_several () {
        var editor = new Editor (plain (800, 600));
        var drawing = editor.drawing;
        drawing.lock_screenshot = true;
        var a = drawn_square (editor, 100, 100);
        var b = drawn_square (editor, 400, 250);
        editor.drag (50, 50, 650, 450);
        assert_true (drawing.has_selection && drawing.selected_action == null);
        editor.input.hold (Gdk.Key.Shift_L);
        editor.click (102, 175);
        editor.input.let_go (Gdk.Key.Shift_L);
        assert_true (drawing.selected_action == b);
        // Control adds everything in the area to the selection
        editor.input.hold (Gdk.Key.Control_L);
        editor.drag (50, 60, 250, 180);
        editor.input.let_go (Gdk.Key.Control_L);
        assert_true (drawing.selected_action == null);

        editor.input.tap (Gdk.Key.c, Gdk.Key.Control_L);
        editor.input.tap (Gdk.Key.v, Gdk.Key.Control_L);
        assert_cmpint (drawing.actions.size, CompareOperator.EQ, 4);
        assert_true (drawing.actions[2].bounds ().get_x () > a.bounds ().get_x ());
        editor.input.tap (Gdk.Key.x, Gdk.Key.Control_L);
        assert_cmpint (drawing.actions.size, CompareOperator.EQ, 2);
        editor.click (700, 80);
        assert_false (drawing.has_selection);
        editor.close ();
    }

    private void test_moving_the_screenshot () {
        var editor = new Editor (plain (800, 600));
        editor.input.tap ('s');
        editor.drag (400, 300, 450, 340);
        assert_true (editor.drawing.screenshot.transformed);
        assert_true (editor.enabled ("clear"));
        // It can be moved, but not deleted
        editor.input.tap (Gdk.Key.Delete);
        assert_cmpint (editor.drawing.screenshot.width > 0 ? 1 : 0, CompareOperator.EQ, 1);
        editor.run ("clear");
        assert_false (editor.drawing.screenshot.transformed);
        editor.close ();
    }

    private void test_bending_an_arrow () {
        var editor = new Editor (plain (800, 600));
        editor.input.tap ('a');
        editor.drag (200, 300, 600, 300);
        editor.input.tap ('s');
        editor.click (300, 300);
        editor.move (400, 300);
        editor.drag (400, 300, 400, 200);
        assert_true (editor.drawing.actions[0].hit ({ 400, 200 }));
        editor.close ();
    }

    private void test_typing () {
        var editor = new Editor (plain (800, 600));
        var drawing = editor.drawing;
        editor.input.tap ('t');
        editor.click (400, 250);
        assert_true (drawing.text_editing);
        // Letters are text now, not the keys of tools
        editor.input.type ("pabc");
        editor.input.tap (Gdk.Key.Return);
        editor.input.type ("xy");
        editor.input.tap (Gdk.Key.Home);
        editor.input.tap (Gdk.Key.Delete);
        editor.input.tap (Gdk.Key.End);
        editor.input.type ("z");
        editor.input.tap (Gdk.Key.Left);
        editor.input.tap (Gdk.Key.Left);
        editor.input.tap (Gdk.Key.Left);
        editor.input.tap (Gdk.Key.BackSpace);
        editor.input.tap (Gdk.Key.Right);
        settle (600);
        editor.input.tap (Gdk.Key.Return, Gdk.Key.Control_L);
        assert_false (drawing.text_editing);
        assert_cmpint (drawing.actions.size, CompareOperator.EQ, 1);
        var text = (TextAction) drawing.actions[0];
        assert_cmpstr (text.text, CompareOperator.EQ, "pab\nyz");

        // A double click with the selection tool edits it again
        editor.input.tap ('s');
        var center = text.pivot ();
        editor.click (center.x, center.y);
        settle (500);
        editor.click (center.x, center.y);
        editor.click (center.x, center.y);
        assert_true (drawing.text_editing);
        editor.click (center.x + 4, center.y);
        assert_true (drawing.text_editing);
        editor.input.tap (Gdk.Key.End);
        editor.input.type ("!");
        editor.click (100, 100);
        assert_false (drawing.text_editing);
        assert_cmpstr (text.text, CompareOperator.EQ, "pab\nyz!");

        // Nothing typed leaves nothing behind
        editor.input.tap ('t');
        editor.click (150, 150);
        editor.input.type (" ");
        editor.input.tap (Gdk.Key.Escape);
        assert_cmpint (drawing.actions.size, CompareOperator.EQ, 1);
        editor.close ();
    }

    private void test_numbers_stay_in_order () {
        var editor = new Editor (plain (800, 600));
        editor.input.tap ('n');
        for (var i = 0; i < 3; i++)
            editor.click (200 + i * 100, 300);
        editor.input.tap ('s');
        editor.click (200, 300);
        editor.input.tap (Gdk.Key.Delete);
        assert_cmpint (((NumberStampAction) editor.drawing.actions[0]).number, CompareOperator.EQ, 1);
        assert_cmpint (((NumberStampAction) editor.drawing.actions[1]).number, CompareOperator.EQ, 2);
        editor.run ("undo");
        assert_cmpint (((NumberStampAction) editor.drawing.actions[2]).number, CompareOperator.EQ, 3);
        editor.close ();
    }

    private void test_added_picture () {
        Settings.get_default ().image_shadow_strength = 0;
        Settings.get_default ().image_corner_radius = 0;
        var editor = new Editor (plain (800, 600));
        var drawing = editor.drawing;
        Portal.set ("open", save_image ("red.png", plain (100, 100, RED)));
        editor.input.tap ('s');
        editor.run ("add-image");
        assert_true (wait_until (() => drawing.actions.size == 1));
        var picture = (PictureAction) drawing.actions[0];
        same_point (picture.pivot (), 400, 300, 2);
        assert_true (drawing.selected_action == picture);
        assert_true (similar (pixel (editor.render (), 400, 300), RED));

        // The side panel now changes this picture
        var scale = (Gtk.Scale) need (editor.window.sidebar, typeof (Gtk.Scale), (w) => ((Gtk.Scale) w).adjustment.upper == 50);
        scale.adjustment.value = 20;
        assert_cmpint (picture.options.corner_radius, CompareOperator.EQ, 20);
        assert_cmpint (Settings.get_default ().image_corner_radius, CompareOperator.EQ, 0);
        assert_true (similar (pixel (editor.render (), 351, 251), WHITE));

        // It snaps to the middle of the screenshot when dropped close to it
        editor.drag (370, 270, 470, 270);
        editor.drag (470, 270, 372, 271);
        assert_cmpfloat_with_epsilon (picture.pivot ().x, 400, 4);
        // The knob in the middle tilts it, and a double click there undoes that
        editor.drag (picture.pivot ().x, picture.pivot ().y, picture.pivot ().x + 30, picture.pivot ().y);
        assert_true (picture.tilted);
        assert_true (editor.render () != null);
        settle (500);
        editor.click (picture.pivot ().x, picture.pivot ().y);
        editor.click (picture.pivot ().x, picture.pivot ().y);
        assert_false (picture.tilted);

        Portal.set ("open", home_path ("missing.png"));
        editor.run ("add-image");
        assert_true (editor.says ("Failed to add image"));
        editor.close ();
    }

    private void test_pasting_images () {
        var editor = new Editor ();
        Misc.copy_texture_to_clipboard (plain (640, 480, GREEN));
        editor.run ("paste");
        assert_true (wait_until (() => editor.window.image_ready));
        assert_cmpint (editor.window.image.texture.width, CompareOperator.EQ, 640);
        assert_true (editor.window.image.origin == ImageOrigin.CLIPBOARD);
        // With an image open, the next one is added to it
        editor.run ("paste");
        assert_true (wait_until (() => editor.drawing.actions.size == 1));
        Misc.copy_text_to_clipboard ("just text");
        editor.run ("paste");
        settle (200);
        assert_cmpint (editor.drawing.actions.size, CompareOperator.EQ, 1);
        editor.close ();
    }

    // On a slow machine an image can be pasted before the open one has its place on the screen
    private void test_pasting_early () {
        var window = new MainWindow (the_app (), save_image ("early.png", plain (800, 600)));
        assert_true (wait_until (() => window.image_ready));
        window.drawing_overlay.add_picture.begin (plain (100, 100, RED));
        assert_true (wait_until (() => window.drawing_overlay.actions.size == 1));
        var bounds = window.drawing_overlay.actions[0].bounds ();
        same_rect (bounds, 350, 250, 100, 100, 2);
        Settings.get_default ().exit_method = "none";
        window.close ();
    }

    private void test_cropping () {
        var editor = new Editor (texture_of (800, 600, (x, y) => x < 400 ? RED : BLUE));
        var crop = editor.window.image_bin.crop_overlay;
        editor.run ("crop");
        double x, y, w, h;
        crop.get_crop_rectangle (out x, out y, out w, out h);
        assert_cmpfloat_with_epsilon (w, 0.8, NEAR);
        // From the left edge to the middle, then the whole area a little to the right
        editor.move (80, 300);
        editor.drag (80, 300, 480, 300);
        editor.drag (600, 300, 640, 300);
        crop.get_crop_rectangle (out x, out y, out w, out h);
        assert_cmpfloat_with_epsilon (x, 0.65, 0.02);
        assert_cmpfloat_with_epsilon (w, 0.3, 0.02);
        editor.run ("crop");
        var texture = editor.render ();
        assert_cmpint ((texture.width - 240).abs (), CompareOperator.LE, 10);
        assert_true (similar (pixel (texture, 2, 100), BLUE));

        // Going back restores the area from before
        editor.run ("crop");
        editor.run ("aspect-ratio-crop", new Variant.double (1));
        crop.get_crop_rectangle (out x, out y, out w, out h);
        assert_cmpfloat_with_epsilon (w * 800, h * 600, 5);
        editor.drag ((x + w) * 800, (y + h) * 600, (x + w) * 800 - 40, (y + h) * 600);
        double after_w, after_h;
        crop.get_crop_rectangle (out x, out y, out after_w, out after_h);
        assert_cmpfloat (after_w, CompareOperator.LT, w);
        assert_cmpfloat_with_epsilon (after_w * 800, after_h * 600, 5);
        editor.input.tap (Gdk.Key.Escape);
        assert_false (editor.window.image_bin.crop_enabled);
        assert_cmpint (editor.render ().width, CompareOperator.EQ, texture.width);

        editor.run ("crop");
        editor.run ("reset-crop");
        assert_cmpint (editor.render ().width, CompareOperator.EQ, 800);
        editor.close ();
    }

    private void test_drawing_a_crop_area () {
        var editor = new Editor (plain (800, 600));
        var crop = editor.window.image_bin.crop_overlay;
        editor.run ("crop");
        // Outside of the area a new one starts, also towards the top left
        editor.drag (790, 590, 300, 300);
        double x, y, w, h;
        crop.get_crop_rectangle (out x, out y, out w, out h);
        assert_cmpfloat_with_epsilon (x * 800, 300, 3);
        assert_cmpfloat_with_epsilon (y * 600, 300, 3);
        assert_cmpfloat_with_epsilon (w * 800, 490, 3);

        // It keeps the chosen shape
        editor.run ("aspect-ratio-crop", new Variant.double (1));
        editor.drag (60, 300, 240, 340);
        crop.get_crop_rectangle (out x, out y, out w, out h);
        assert_cmpfloat_with_epsilon (x * 800, 60, 3);
        assert_cmpfloat_with_epsilon (w * 800, h * 600, 3);
        editor.close ();
    }

    private void test_zooming () {
        var editor = new Editor (plain (800, 600));
        var view = editor.window.image_bin.zoomable_widget;
        editor.run ("zoom-in");
        assert_cmpfloat_with_epsilon (view.zoom_level, 1.2, NEAR);
        editor.run ("zoom-out");
        assert_cmpfloat_with_epsilon (view.zoom_level, 0.96, NEAR);
        for (var i = 0; i < 12; i++)
            editor.run ("zoom-out");
        assert_cmpfloat (view.zoom_level, CompareOperator.EQ, ZoomController.MIN_ZOOM);
        editor.run ("reset-zoom");
        assert_cmpfloat (view.zoom_level, CompareOperator.EQ, 1);

        // Zooming with the wheel keeps the point under the pointer in place
        var p = editor.place (300, 200);
        editor.input.move (p.x, p.y);
        editor.input.hold (Gdk.Key.Control_L);
        for (var i = 0; i < 5; i++)
            editor.input.scroll (-1);
        editor.input.let_go (Gdk.Key.Control_L);
        assert_cmpfloat (view.zoom_level, CompareOperator.GT, 1.4);
        settle (100);
        same_point (editor.place (300, 200), p.x, p.y, 2);

        editor.run ("pan-left");
        editor.run ("pan-up");
        settle (50);
        assert_cmpfloat (editor.place (300, 200).x, CompareOperator.GT, p.x + 20);
        editor.run ("pan-right");
        editor.run ("pan-down");
        editor.input.scroll (1);
        editor.input.hold (Gdk.Key.Shift_L);
        editor.input.scroll (1);
        editor.input.let_go (Gdk.Key.Shift_L);
        p = editor.place (300, 200);
        editor.input.drag (500, 300, 540, 330, 0x112);
        settle (50);
        same_point (editor.place (300, 200), p.x + 40, p.y + 30, 3);
        // Drawing while zoomed still lands under the pointer
        editor.input.tap ('r');
        editor.drag (250, 200, 350, 300);
        same_rect (editor.drawing.actions[0].bounds (), 250, 200, 100, 100, 2);
        // Cropping shows everything again, and then goes back
        var zoom = view.zoom_level;
        editor.run ("crop");
        assert_cmpfloat (view.zoom_level, CompareOperator.EQ, 1);
        editor.input.scroll (1);
        editor.run ("crop");
        assert_cmpfloat (view.zoom_level, CompareOperator.EQ, zoom);
        editor.close ();
    }

    private void test_tool_controls () {
        var editor = new Editor (plain (800, 600));
        var group = editor.window.sidebar.drawing_tools_group;
        editor.input.tap ('r');
        var size = group.get_current_tool ().size;
        editor.move (400, 300);
        for (var i = 0; i < 6; i++)
            editor.input.scroll (-1);
        assert_cmpint (group.get_current_tool ().size, CompareOperator.EQ, size + 2);
        var scale = (Gtk.Scale) need (group, typeof (Gtk.Scale));
        scale.adjustment.value = 17;
        assert_cmpint (editor.drawing.options.size, CompareOperator.EQ, 17);
        click_button (need (group, typeof (QuickColorPicker)), "Green");
        assert_true (editor.drawing.options.primary_color.green > 0.7);

        // Choices for a selected annotation do not change the tool
        var rect = drawn_square (editor);
        editor.click (202, 275);
        assert_true (editor.drawing.selected_action == rect);
        scale.adjustment.value = 9;
        assert_cmpint (rect.options.size, CompareOperator.EQ, 9);
        group.pick_color ({ 1, 0, 0, 1 });
        assert_true (rect.options.primary_color.equal ({ 1, 0, 0, 1 }));
        var fill = (SimpleColorPicker) need (group, typeof (SimpleColorPicker), (w) => w.get_mapped ());
        fill.color_changed ({ 0, 0, 1, 1 });
        assert_true (rect.options.fill_color.equal ({ 0, 0, 1, 1 }));
        editor.input.tap (Gdk.Key.Escape);
        editor.input.tap ('r');
        assert_cmpint (group.get_current_tool ().size, CompareOperator.EQ, 17);

        editor.input.tap ('a');
        var styles = (Gtk.DropDown) need (group, typeof (Gtk.DropDown), (w) => w.get_mapped () && w.get_ancestor (typeof (FontDropdown)) == null);
        styles.selected = LineStyle.DOUBLE_ARROW;
        assert_true (editor.drawing.options.line_style == LineStyle.DOUBLE_ARROW);

        editor.input.tap ('t');
        settle (100);
        var fonts = (FontDropdown) need (group, typeof (FontDropdown));
        var dropdown = (Gtk.DropDown) need (fonts, typeof (Gtk.DropDown));
        dropdown.selected = dropdown.model.get_n_items () - 1;
        assert_cmpstr (editor.drawing.options.font, CompareOperator.EQ, fonts.font);
        // The highlighter has to stay see-through
        group.pick_color ({ 1, 0, 0, 1 });
        editor.input.tap ('m');
        assert_cmpfloat (group.get_current_tool ().primary_color.alpha, CompareOperator.LT, 0.5);
        assert_cmpstr (Settings.get_default ().draw_mode, CompareOperator.EQ, "HIGHLIGHTER");
        editor.close ();
    }

    private void test_pen_style_key () {
        var editor = new Editor (plain (400, 300));
        editor.input.tap ('p');
        foreach (var style in PenStyle.ALL) {
            assert_true (editor.drawing.options.pen_style == style);
            editor.drag (50, 150, 350, 160);
            assert_true (editor.drawing.actions.last ().options.pen_style == style);
            assert_true (editor.render () != null);
            editor.input.tap (Gdk.Key.F5);
        }
        editor.input.tap ('r');
        editor.input.tap (Gdk.Key.F5);
        assert_true (editor.drawing.options.pen_style == PenStyle.NORMAL);
        editor.close ();
    }

    private void test_spotlight () {
        var editor = new Editor (plain (400, 300));
        editor.input.tap ('f');
        editor.drag (100, 100, 200, 200);
        var texture = editor.render ();
        assert_true (similar (pixel (texture, 150, 150), WHITE));
        assert_cmpuint (pixel (texture, 300, 50) >> 24, CompareOperator.LT, 200);
        editor.close ();
    }

    private void test_window_is_freed () {
        var editor = new Editor (plain (400, 300));
        editor.input.tap ('r');
        editor.drag (100, 100, 200, 200);
        weak MainWindow window = editor.window;
        var freed = false;
        window.weak_ref (() => freed = true);
        editor.close ();
        editor = null;
        assert_true (wait_until (() => freed, 5000));
    }

    private void test_sidebar () {
        set_animations (true);
        var editor = new Editor (plain (400, 300));
        var split = (Adw.OverlaySplitView) need (editor.window, typeof (Adw.OverlaySplitView));
        editor.run ("toggle-sidebar");
        assert_false (split.show_sidebar);
        editor.run ("sidebar-shown", new Variant.boolean (true));
        assert_true (split.show_sidebar);
        editor.window.image_bin.compact = true;
        editor.run ("zoom-in");
        settle (300);
        assert_cmpfloat_with_epsilon (editor.window.image_bin.get_zoom_level (), 1.2, NEAR);
        editor.close ();
        set_animations (false);
    }

    private void add_editor_tests () {
        add ("/gui/editor/tools", test_drawing_tools);
        add ("/gui/editor/pixels", test_drawn_pixels);
        add ("/gui/editor/censor", test_censor_hides);
        add ("/gui/editor/spotlight", test_spotlight);
        add ("/gui/editor/constrained", test_constrained_drawing);
        add ("/gui/editor/highlighted-text", test_highlighted_text);
        add ("/gui/editor/selecting", test_selecting);
        add ("/gui/editor/selecting-several", test_selecting_several);
        add ("/gui/editor/screenshot", test_moving_the_screenshot);
        add ("/gui/editor/bending", test_bending_an_arrow);
        add ("/gui/editor/typing", test_typing);
        add ("/gui/editor/numbers", test_numbers_stay_in_order);
        add ("/gui/editor/added-picture", test_added_picture);
        add ("/gui/editor/pasting", test_pasting_images);
        add ("/gui/editor/pasting-early", test_pasting_early);
        add ("/gui/editor/cropping", test_cropping);
        add ("/gui/editor/drawing-a-crop-area", test_drawing_a_crop_area);
        add ("/gui/editor/zooming", test_zooming);
        add ("/gui/editor/tool-controls", test_tool_controls);
        add ("/gui/editor/pen-styles", test_pen_style_key);
        add ("/gui/editor/sidebar", test_sidebar);
        add ("/gui/editor/freed", test_window_is_freed);
    }
}
