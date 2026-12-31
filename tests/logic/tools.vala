namespace Gd.Tests {
    private void test_drawing_modes () {
        var keys = new GenericSet<string> (str_hash, str_equal);
        foreach (var mode in DrawingMode.ALL) {
            assert_true (DrawingMode.from_name (mode.to_name ()) == mode);
            assert_true (mode.label () != "");
            // Two tools on one key would make one of them unreachable
            foreach (var key in mode.shortcuts ())
                assert_true (keys.add (key));
            assert_true (ToolLayout.for_mode (mode).mode == mode);
        }
        assert_true (DrawingMode.from_name ("UNKNOWN") == DrawingMode.PEN);
        assert_true (DrawingMode.from_name ("UNKNOWN", DrawingMode.SELECT) == DrawingMode.SELECT);
    }

    private void test_pen_styles () {
        var style = PenStyle.NORMAL;
        foreach (var expected in PenStyle.ALL) {
            assert_true (style == expected);
            assert_true (style.label () != "");
            assert_cmpfloat (style.width (10), CompareOperator.GE, 10);
            style = style.next ();
        }
        assert_true (style == PenStyle.NORMAL);
        assert_true (PenStyle.HEARTS.emojis ().length > 0 && PenStyle.SPARKLES.emojis ().length > 0 && PenStyle.PARTY.emojis ().length > 0);
        assert_cmpint (PenStyle.NEON.emojis ().length, CompareOperator.EQ, 0);
        assert_true (PenStyle.NEON.follows_pressure ());
        assert_false (PenStyle.PEPPER.follows_pressure ());
    }

    private void test_line_styles () {
        assert_false (LineStyle.LINE.has_end_head () || LineStyle.LINE.has_start_head ());
        assert_true (LineStyle.ARROW.has_end_head () && !LineStyle.ARROW.has_start_head ());
        assert_true (LineStyle.DOUBLE_ARROW.has_end_head () && LineStyle.DOUBLE_ARROW.has_start_head ());
        assert_true (LineStyle.LINE.icon_name () != LineStyle.ARROW.icon_name ()
                     && LineStyle.ARROW.icon_name () != LineStyle.DOUBLE_ARROW.icon_name ());
    }

    private ToolOption custom_option () {
        return new ToolOption (DrawingMode.ARROW) {
            size = 9, primary_color = { 0.25f, 0.5f, 0.75f, 1 }, fill_color = { 1, 0, 0, 0.5f }, border_color = { 0, 1, 0, 1 },
            font = "Caveat", line_style = LineStyle.DOUBLE_ARROW, corner_radius = 7, shadow_strength = 3, auto_balance = true
        };
    }

    private void test_tool_option () {
        var option = custom_option ();
        assert_cmpstr (option.copy ().key (), CompareOperator.EQ, option.key ());
        assert_true (option.copy ().mode == DrawingMode.ARROW);

        var other = new ToolOption (DrawingMode.PEN);
        assert_cmpstr (other.key (), CompareOperator.NE, option.key ());
        other.assign_from (option);
        assert_cmpstr (other.key (), CompareOperator.EQ, option.key ());
        // Assigning copies the look, not the tool
        assert_true (other.mode == DrawingMode.PEN);
    }

    private void test_tool_option_json () {
        var option = custom_option ();
        var read = ToolOption.deserialize (option.serialize ());
        assert_true (read.mode == DrawingMode.ARROW && read.line_style == LineStyle.DOUBLE_ARROW);
        assert_cmpint (read.size, CompareOperator.EQ, 9);
        assert_cmpstr (read.font, CompareOperator.EQ, "Caveat");
        assert_true (read.primary_color.equal (option.primary_color));
        assert_true (read.fill_color.equal (option.fill_color));
        assert_true (read.border_color.equal (option.border_color));

        assert_true (ToolOption.deserialize ("not json") == null);
        var defaults = ToolOption.deserialize ("{\"line_style\": 99, \"fill_color\": [1, 2]}");
        assert_true (defaults.mode == DrawingMode.PEN && defaults.line_style == LineStyle.DOUBLE_ARROW);
        assert_true (defaults.fill_color.equal ({ 0, 0, 0, 1 }));
    }

    private void test_tool_options_are_saved () {
        var manager = new ToolOptionsManager ();
        assert_cmpint (manager.get_tool (DrawingMode.SQUARE).size, CompareOperator.EQ, 5);
        manager.get_tool (DrawingMode.SQUARE).size = 21;
        assert_cmpint (new ToolOptionsManager ().get_tool (DrawingMode.SQUARE).size, CompareOperator.EQ, 21);
        // The others keep their own settings
        assert_cmpint (new ToolOptionsManager ().get_tool (DrawingMode.CIRCLE).size, CompareOperator.EQ, 5);
        // A tool without saved settings gets the defaults
        assert_true (new ToolOptionsManager ().get_tool (DrawingMode.CENSOR).mode == DrawingMode.CENSOR);
    }

    private void test_settings () {
        var settings = Settings.get_default ();
        assert_true (settings.get_tool_config_item ("missing") == null);
        settings.set_tool_config_item ("a", "1");
        settings.set_tool_config_item ("a", "2");
        assert_cmpstr (settings.get_tool_config_item ("a"), CompareOperator.EQ, "2");
        assert_true (settings.get_tool_config_item ("tool_pen") != null);

        var option = new ToolOption (DrawingMode.PEN);
        settings.bind ("image-padding", option, "size");
        settings.image_padding = 12;
        assert_cmpint (option.size, CompareOperator.EQ, 12);
        settings.bind ("no-such-key", option, "size");
        expect_warning ("no-such-key");
    }

    private void test_primary_color_pairs () {
        var number = ToolLayout.for_mode (DrawingMode.NUMBER);
        var option = new ToolOption (DrawingMode.NUMBER);
        number.set_primary_color (option, number.primary_color_list[1].color, 1);
        assert_true (option.fill_color.equal (number.secondary_color_list[1].color));
        // A color from outside the list leaves the fill alone
        number.set_primary_color (option, { 0.3f, 0.3f, 0.3f, 1 }, -1);
        assert_true (option.fill_color.equal (number.secondary_color_list[1].color));
        assert_true (option.primary_color.equal ({ 0.3f, 0.3f, 0.3f, 1 }));

        var pen = new ToolOption (DrawingMode.PEN);
        ToolLayout.for_mode (DrawingMode.PEN).set_primary_color (pen, { 1, 0, 0, 1 }, 2);
        assert_true (pen.fill_color.equal ({ 1, 1, 1, 1 }));
    }

    private void test_document () {
        var document = new Document ();
        document.set_size (0.2f, 10.6f);
        assert_cmpfloat (document.width, CompareOperator.EQ, 1);
        assert_cmpfloat (document.height, CompareOperator.EQ, 11);
        var serial = document.background_serial;
        var solid = new SolidBackground ();
        document.background = solid;
        assert_cmpuint (document.background_serial, CompareOperator.GT, serial);
        document.fade_background (solid, 0.5);
        assert_true (document.previous_background == solid);
        document.fade_background (solid, 2);
        assert_true (document.previous_background == null && document.background_mix == 1);
    }

    private void test_solid_background () {
        var solid = SolidBackground.from_json (new SolidBackground ("#102030", 0.5).to_json ());
        assert_cmpstr (solid.color, CompareOperator.EQ, "#102030");
        assert_cmpfloat (solid.alpha, CompareOperator.EQ, 0.5);
        assert_cmpstr (solid.copy ().to_json (), CompareOperator.EQ, solid.to_json ());
        assert_cmpstr (SolidBackground.from_json ("broken").color, CompareOperator.EQ, "#4A90E2");
    }

    private void test_gradient () {
        var mesh = Gradient.mesh ({ { 0.1, 0.2, "#ff0000" }, { 0.8, 0.9, "#0000ff" } }, "Test", 0.25);
        var read = Gradient.from_json (mesh.to_json ());
        assert_true (read.is_mesh);
        assert_cmpint (read.points.length, CompareOperator.EQ, 2);
        assert_cmpfloat (read.points[1].y, CompareOperator.EQ, 0.9);
        assert_cmpstr (read.points[1].color, CompareOperator.EQ, "#0000ff");
        assert_cmpfloat (read.grain, CompareOperator.EQ, 0.25);
        assert_cmpint (read.steps.length, CompareOperator.EQ, 2);
        assert_cmpstr (read.copy ().to_json (), CompareOperator.EQ, read.to_json ());

        // A gradient made from steps gets points around the middle
        assert_cmpint (Gradient.create_default ().mesh_points ().length, CompareOperator.EQ, 2);
        assert_cmpstr (Gradient.from_json ("?").to_json (), CompareOperator.EQ, Gradient.create_default ().to_json ());
        assert_cmpint (Gradient.from_json ("{\"steps\": [], \"points\": [[1]]}").steps.length, CompareOperator.EQ, 2);
    }

    private void test_gradient_stops () {
        var linear = new Gradient ("linear", { { 1, "#0000ff" }, { 0, "#ff0000" }, { 0.5, "#00ff00" } }, 0).resolved_stops ();
        assert_cmpint (linear.length, CompareOperator.EQ, 3);
        for (var i = 0; i < 3; i++)
            assert_cmpfloat (linear[i].position, CompareOperator.EQ, i / 2.0);
        assert_true (linear[0].color.red == 1 && linear[2].color.blue == 1);

        // A conic gradient ends where it starts, so that there is no seam
        var conic = new Gradient ("conic", { { 0, "#ff0000" }, { 1, "#0000ff" } }, 90).resolved_stops ();
        assert_cmpint (conic.length, CompareOperator.EQ, 3);
        assert_true (conic[0].color.equal (conic[2].color));
        assert_true (conic[0].position <= conic[1].position);
    }

    private void add_tool_tests () {
        add ("/logic/tools/modes", test_drawing_modes);
        add ("/logic/tools/pen-styles", test_pen_styles);
        add ("/logic/tools/line-styles", test_line_styles);
        add ("/logic/tools/option", test_tool_option);
        add ("/logic/tools/option-json", test_tool_option_json);
        add ("/logic/tools/saved", test_tool_options_are_saved);
        add ("/logic/tools/color-pairs", test_primary_color_pairs);
        add ("/logic/settings", test_settings);
        add ("/logic/document", test_document);
        add ("/logic/background/solid", test_solid_background);
        add ("/logic/background/gradient", test_gradient);
        add ("/logic/background/gradient-stops", test_gradient_stops);
    }
}
