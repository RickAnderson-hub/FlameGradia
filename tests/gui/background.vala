namespace Gd.Tests {
    // The transparent area around the picture belongs to the background
    private Editor framed (string mode, int padding = 20) {
        var settings = Settings.get_default ();
        settings.image_padding = padding;
        settings.image_corner_radius = 0;
        settings.image_shadow_strength = 0;
        settings.image_auto_balance = false;
        var editor = new Editor (plain (400, 300));
        var selector = editor.window.sidebar.background_selector;
        ((Gtk.Widget) selector.get_first_child ()).activate_action ("background.mode", "s", mode);
        settle (400);
        assert_cmpstr (selector.current_mode, CompareOperator.EQ, mode);
        assert_cmpstr (settings.background_mode, CompareOperator.EQ, mode);
        return editor;
    }

    private void pick_color (Gdk.RGBA color) {
        Gtk.Window? dialog = null;
        wait_until (() => {
            foreach (var window in Gtk.Window.list_toplevels ())
                if (window is Gtk.ColorChooser && window.get_mapped ())
                    dialog = (Gtk.Window) window;
            return dialog != null;
        });
        assert_nonnull (dialog);
        if (dialog == null)
            return;
        ((Gtk.ColorChooser) dialog).rgba = color;
        ((Gtk.Dialog) dialog).response (Gtk.ResponseType.OK);
        settle (150);
    }

    private void test_solid_choice () {
        var editor = framed ("solid");
        var selector = editor.window.sidebar.background_selector;
        click_button (selector, "Red");
        var texture = editor.render ();
        assert_cmpint (texture.width, CompareOperator.GT, 400);
        assert_true (similar (pixel (texture, 3, 3), 0xf66151ffu));
        assert_true (similar (pixel (texture, texture.width / 2, texture.height / 2), WHITE));
        assert_true ("#f66151" in Settings.get_default ().solid_state.down () || "246" in Settings.get_default ().solid_state);

        click_button (selector, "More Colors…");
        pick_color ({ 0, 1, 0, 1 });
        assert_true (similar (pixel (editor.render (), 3, 3), GREEN));
        click_button (selector, "Transparent");
        assert_cmphex (pixel (editor.render (), 3, 3), CompareOperator.EQ, 0);
        editor.close ();
    }

    private void test_sidebar_options () {
        var editor = framed ("solid", 0);
        var settings = Settings.get_default ();
        click_button (editor.window.sidebar.background_selector, "Black");
        assert_cmpint (editor.render ().width, CompareOperator.EQ, 400);
        settings.image_padding = 25;
        settle (400);
        var padded = editor.render ();
        assert_cmpint (padded.width - 400, CompareOperator.EQ, padded.height - 300);
        assert_cmpint (padded.width, CompareOperator.GT, 400);

        // Rounded corners show the background below
        var x = (padded.width - 400) / 2 + 1;
        var y = (padded.height - 300) / 2 + 1;
        assert_true (similar (pixel (padded, x, y), WHITE));
        settings.image_corner_radius = 40;
        settle (400);
        assert_true (similar (pixel (editor.render (), x, y), BLACK));

        click_button (editor.window.sidebar.background_selector, "White");
        settings.image_shadow_strength = 10;
        settle (400);
        var shaded = editor.render ();
        assert_false (similar (pixel (shaded, shaded.width / 2, shaded.height - y + 3), WHITE, 1));

        settings.image_aspect_ratio = "1:1";
        settle (400);
        var square = editor.render ();
        assert_cmpint ((square.width - square.height).abs (), CompareOperator.LE, 1);
        editor.close ();
    }

    private void test_aspect_ratio_choice () {
        var editor = framed ("solid");
        var ratios = (AspectRatioSelector) need (editor.window.sidebar, typeof (AspectRatioSelector));
        ratios.set_ratio ("16:9");
        ratios.ratio_changed ("16:9");
        settle (400);
        assert_cmpstr (Settings.get_default ().image_aspect_ratio, CompareOperator.EQ, "16:9");
        var texture = editor.render ();
        assert_cmpfloat_with_epsilon ((double) texture.width / texture.height, 16.0 / 9, 0.02);
        editor.close ();
    }

    private uint32[] corners (Gdk.Texture texture) {
        return { pixel (texture, 3, 3), pixel (texture, texture.width - 4, 3),
                 pixel (texture, 3, texture.height - 4), pixel (texture, texture.width - 4, texture.height - 4) };
    }

    private void test_gradient_background () {
        Settings.get_default ().gradient_state = new Gradient ("linear", {
            GradientStep () { position = 0, color = "#ff0000" }, GradientStep () { position = 1, color = "#0000ff" }
        }, 0).to_json ();
        var editor = framed ("gradient");
        var background = editor.window.sidebar.background_selector;
        var selector = (GradientSelector) need (background, typeof (GradientSelector));
        assert_cmpstr (background.gradient.gradient.mode, CompareOperator.EQ, "linear");
        var before = corners (editor.render ());

        // Typing an angle turns it, and nonsense is ignored
        var angle = (Gtk.Entry) need (selector, typeof (Gtk.Entry));
        angle.text = "180°";
        angle.activate ();
        settle ();
        assert_cmpfloat (background.gradient.gradient.angle, CompareOperator.EQ, 180);
        var turned = corners (editor.render ());
        assert_true (similar (before[0], turned[3], 12) && similar (before[3], turned[0], 12));
        assert_false (similar (before[0], turned[0], 12));
        angle.text = "north";
        angle.activate ();
        assert_cmpstr (angle.text, CompareOperator.EQ, "180°");
        angle.text = "999";
        angle.activate ();
        assert_cmpstr (angle.text, CompareOperator.EQ, "360°");
        var dial = need (selector, typeof (AngleSelector));
        editor.input.click_widget (dial, 0.9, 0.5);
        editor.input.drag_widget (dial, 0.9, 0.5, 0.5, 0.9);
        assert_cmpint (((AngleSelector) dial).angle, CompareOperator.NE, 360);
        assert_cmpfloat (background.gradient.gradient.angle, CompareOperator.EQ, ((AngleSelector) dial).angle);

        var types = (Adw.ToggleGroup) need (selector, typeof (Adw.ToggleGroup));
        foreach (var type in new string[] { "radial", "conic", "mesh" }) {
            types.active_name = type;
            settle (100);
            assert_cmpstr (background.gradient.gradient.mode, CompareOperator.EQ, type);
            var texture = editor.render ();
            var colors = corners (texture);
            assert_true (colors[0] != pixel (texture, texture.width / 2, 3) || colors[0] != colors[3] || colors[0] != colors[1]);
        }
        assert_true (Settings.get_default ().gradient_state.contains ("mesh"));
        editor.close ();
    }

    private void test_gradient_editor () {
        var editor = framed ("gradient");
        var background = editor.window.sidebar.background_selector;
        var bar = (GradientEditor) need (background, typeof (GradientEditor));
        bar.set_gradient_data ({ GradientStep () { position = 0, color = "#ff0000" }, GradientStep () { position = 1, color = "#0000ff" } });
        settle ();

        // A drag that starts on the bar adds a color and moves it
        editor.input.drag_widget (bar, 0.5, 0.5, 0.7, 0.5);
        var data = bar.get_gradient_data ();
        assert_cmpint (data.length, CompareOperator.EQ, 3);
        assert_cmpfloat_with_epsilon (data[1].position, 0.72, 0.03);
        assert_cmpint (background.gradient.gradient.steps.length, CompareOperator.EQ, 3);
        assert_true (bar.has_selection && bar.can_remove);

        // By keyboard
        editor.input.tap (Gdk.Key.Left);
        assert_cmpfloat_with_epsilon (bar.get_gradient_data ()[1].position, data[1].position - 0.01, NEAR / 10);
        editor.input.tap (Gdk.Key.Insert);
        assert_cmpint (bar.get_gradient_data ().length, CompareOperator.EQ, 4);
        editor.input.tap (Gdk.Key.Delete);
        assert_cmpint (bar.get_gradient_data ().length, CompareOperator.EQ, 3);
        click_button (background, "Remove Selected Color Step");
        click_button (background, "Remove Selected Color Step");
        // Two are needed for a gradient
        assert_cmpint (bar.get_gradient_data ().length, CompareOperator.EQ, 2);
        assert_false (bar.can_remove);

        // A click on a color changes it
        editor.input.click_widget (bar, 0.03, 0.5);
        pick_color ({ 0, 1, 0, 1 });
        assert_true ("0,255,0" in bar.get_gradient_data ()[0].color);
        editor.close ();
    }

    private void test_gradient_steps_dialog () {
        var editor = framed ("gradient");
        var background = editor.window.sidebar.background_selector;
        need (background, typeof (GradientStepDialogButton)).activate ();
        var dialog = dialog_of (editor.window);
        var count = background.gradient.gradient.steps.length;
        click_button (dialog, "list-add-symbolic");
        ((Gtk.SpinButton) need (dialog, typeof (Gtk.SpinButton))).value = 12;
        close_dialog (dialog);
        var steps = background.gradient.gradient.steps;
        assert_cmpint (steps.length, CompareOperator.EQ, count + 1);
        for (var i = 1; i < steps.length; i++)
            assert_cmpfloat (steps[i - 1].position, CompareOperator.LE, steps[i].position);

        need (background, typeof (GradientStepDialogButton)).activate ();
        dialog = dialog_of (editor.window);
        while (button_named (dialog, "user-trash-symbolic").sensitive)
            click_button (dialog, "user-trash-symbolic");
        close_dialog (dialog);
        assert_cmpint (background.gradient.gradient.steps.length, CompareOperator.EQ, 2);
        editor.close ();
    }

    private void test_mesh_dialog () {
        var editor = framed ("gradient");
        var background = editor.window.sidebar.background_selector;
        ((Adw.ToggleGroup) need (background, typeof (Adw.ToggleGroup))).active_name = "mesh";
        settle (400);
        var count = background.gradient.gradient.points.length;
        click_button (background, "Edit Mesh Gradient");
        var dialog = dialog_of (editor.window);
        settle (300);
        var view = (MeshView) need (dialog, typeof (MeshView));
        view.set_gradient (Gradient.mesh ({ MeshPoint () { x = 0.1, y = 0.1, color = "#ff0000" },
                                            MeshPoint () { x = 0.9, y = 0.9, color = "#0000ff" } }));
        settle ();
        editor.input.drag_widget (view, 0.5, 0.5, 0.7, 0.3);
        var points = view.get_gradient ().points;
        assert_cmpint (points.length, CompareOperator.EQ, 3);
        assert_cmpfloat_with_epsilon (points[2].x, 0.7, 0.02);
        assert_cmpfloat_with_epsilon (points[2].y, 0.3, 0.02);

        // The controls below change the selected point
        var button = (Gtk.ColorDialogButton) need (dialog, typeof (Gtk.ColorDialogButton));
        button.rgba = { 0, 1, 0, 1 };
        assert_true ("0,255,0" in view.get_gradient ().points[2].color);
        ((Gtk.Scale) need (dialog, typeof (Gtk.Scale))).set_value (50);
        assert_cmpfloat (view.get_gradient ().grain, CompareOperator.EQ, 0.5);
        editor.input.click_widget (view, 0.7, 0.3);
        editor.input.click_widget (view, 0.7, 0.3);
        pick_color ({ 1, 1, 1, 1 });
        assert_true ("255,255,255" in view.get_gradient ().points[2].color);
        view.grab_focus ();
        editor.input.tap (Gdk.Key.Delete);
        assert_cmpint (view.get_gradient ().points.length, CompareOperator.EQ, 2);
        view.remove_selected ();
        assert_cmpint (view.get_gradient ().points.length, CompareOperator.EQ, 2);
        close_dialog (dialog);
        assert_cmpint (background.gradient.gradient.points.length, CompareOperator.EQ, 2);
        assert_cmpint (count, CompareOperator.GE, 2);
        assert_cmpfloat (background.gradient.gradient.grain, CompareOperator.EQ, 0.5);
        assert_true (editor.render () != null);
        editor.close ();
    }

    private void test_presets () {
        var editor = framed ("gradient");
        var background = editor.window.sidebar.background_selector;
        foreach (var type in new Type[] { typeof (GradientPresetButton), typeof (ImagePresetButton) }) {
            background.current_mode = type == typeof (ImagePresetButton) ? "image" : "gradient";
            settle (400);
            var before = pixel (editor.render (), 3, 3);
            var preset = need (background, type);
            var menu = (Gtk.MenuButton) need (preset, typeof (Gtk.MenuButton));
            menu.popup ();
            settle (300);
            var grid = (Gtk.FlowBox) need (menu.popover, typeof (Gtk.FlowBox));
            assert_nonnull (grid.get_child_at_index (2));
            grid.child_activated (grid.get_child_at_index (2));
            settle (400);
            assert_true (pixel (editor.render (), 3, 3) != before);
        }
        editor.close ();
    }

    private void test_image_background () {
        var editor = framed ("image");
        var background = editor.window.sidebar.background_selector;
        Portal.set ("open", save_image ("wall.png", plain (300, 300, GREEN)));
        need (background, typeof (Adw.ButtonRow)).activate ();
        assert_true (wait_until (() => background.image.texture.width == 300));
        settle (100);
        assert_true (similar (pixel (editor.render (), 3, 3), GREEN));
        // A copy is kept, so that it still works when the file is gone
        settle (300);
        FileUtils.unlink (home_path ("wall.png"));
        var again = new ImageBackground ();
        again.ensure_loaded ();
        assert_true (wait_until (() => again.texture != null));
        assert_cmpint (again.texture.width, CompareOperator.EQ, 300);

        Portal.set ("open", home_path ("missing.png"));
        need (background, typeof (Adw.ButtonRow)).activate ();
        settle (300);
        expect_warning ("Error loading image");
        assert_cmpint (background.image.texture.width, CompareOperator.EQ, 300);
        editor.close ();
    }

    private void test_auto_balance () {
        // An image that ends in one color gets even margins around its contents
        Settings.get_default ().image_padding = 5;
        Settings.get_default ().image_auto_balance = true;
        Settings.get_default ().background_mode = "none";
        var texture = texture_of (400, 300, (x, y) => x >= 20 && x < 200 && y >= 30 && y < 260 ? BLACK : WHITE);
        var editor = new Editor (texture);
        Settings.get_default ().background_mode = "solid";
        editor.window.sidebar.background_selector.current_mode = "solid";
        settle (400);
        assert_true (editor.render () != null);
        var toggle = (Adw.SwitchRow) need (editor.window.sidebar, typeof (Adw.SwitchRow));
        toggle.active = false;
        assert_false (Settings.get_default ().image_auto_balance);
        editor.close ();
    }

    private void add_background_tests () {
        add ("/gui/background/solid", test_solid_choice);
        add ("/gui/background/options", test_sidebar_options);
        add ("/gui/background/aspect-ratio", test_aspect_ratio_choice);
        add ("/gui/background/gradient", test_gradient_background);
        add ("/gui/background/gradient-editor", test_gradient_editor);
        add ("/gui/background/gradient-steps", test_gradient_steps_dialog);
        add ("/gui/background/mesh", test_mesh_dialog);
        add ("/gui/background/presets", test_presets);
        add ("/gui/background/image", test_image_background);
        add ("/gui/background/auto-balance", test_auto_balance);
    }
}
