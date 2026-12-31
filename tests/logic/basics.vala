namespace Gd.Tests {
    private const double NEAR = 0.01;

    private Graphene.Point at (float x, float y) {
        return { x, y };
    }

    private Graphene.Rect box (float x, float y, float width, float height) {
        return Graphene.Rect ().init (x, y, width, height);
    }

    private void same_point (Graphene.Point actual, float x, float y, double epsilon = NEAR) {
        assert_cmpfloat_with_epsilon (actual.x, x, epsilon);
        assert_cmpfloat_with_epsilon (actual.y, y, epsilon);
    }

    private void same_rect (Graphene.Rect actual, float x, float y, float width, float height, double epsilon = NEAR) {
        assert_cmpfloat_with_epsilon (actual.get_x (), x, epsilon);
        assert_cmpfloat_with_epsilon (actual.get_y (), y, epsilon);
        assert_cmpfloat_with_epsilon (actual.get_width (), width, epsilon);
        assert_cmpfloat_with_epsilon (actual.get_height (), height, epsilon);
    }

    private void test_geometry () {
        same_rect (Geometry.rect_of_points ({}), 0, 0, 0, 0);
        same_rect (Geometry.rect_of_points ({ at (5, -2), at (-1, 8), at (3, 3) }), -1, -2, 6, 10);
        same_rect (Geometry.rect_of_points ({ at (1, 1) }, 2), -1, -1, 4, 4);
        same_point (Geometry.center (box (10, 20, 30, 40)), 25, 40);
        same_point (Geometry.midpoint (at (0, 0), at (4, -6)), 2, -3);
        same_point (Geometry.rotate (at (2, 1), at (1, 1), Math.PI / 2), 1, 2);
        assert_cmpfloat_with_epsilon (Geometry.segment_distance (at (5, 3), at (0, 0), at (10, 0)), 3, NEAR);
        // Past the end, the distance is to the end itself
        assert_cmpfloat_with_epsilon (Geometry.segment_distance (at (13, 4), at (0, 0), at (10, 0)), 5, NEAR);
        assert_cmpfloat_with_epsilon (Geometry.segment_distance (at (3, 4), at (0, 0), at (0, 0)), 5, NEAR);
    }

    private void test_affine () {
        var turn = Affine.rotate_scale (at (10, 10), Math.PI / 2, 2);
        same_point (turn.apply (at (10, 10)), 10, 10);
        same_point (turn.apply (at (11, 10)), 10, 12);
        same_point (turn.invert ().apply (turn.apply (at (3, 7))), 3, 7);
        // A transform without an inverse must not divide by zero
        same_point (Affine () { a = 0, b = 0, c = 0, d = 0, tx = 5, ty = 5 }.invert ().apply (at (3, 7)), 3, 7);
        assert_true (GradientKind.parse ("radial") == GradientKind.RADIAL);
        assert_true (GradientKind.parse ("conic") == GradientKind.CONIC);
        assert_true (GradientKind.parse ("mesh") == GradientKind.MESH);
        assert_true (GradientKind.parse ("anything") == GradientKind.LINEAR);
    }

    private void test_aspect_ratio () {
        assert_cmpfloat (AspectRatio.parse (""), CompareOperator.EQ, 0);
        assert_cmpfloat_with_epsilon (AspectRatio.parse (" 16:9 "), 16.0 / 9, NEAR);
        assert_cmpfloat_with_epsilon (AspectRatio.parse ("1920x1080"), 16.0 / 9, NEAR);
        assert_cmpfloat_with_epsilon (AspectRatio.parse ("1.5"), 1.5, NEAR);
        foreach (var wrong in new string[] { "4:0", "a:b", "4:", "wide" })
            assert_cmpfloat (AspectRatio.parse (wrong), CompareOperator.EQ, -1);

        int width, height;
        assert_true (AspectRatio.parse_resolution ("800x600", out width, out height));
        assert_cmpint (width, CompareOperator.EQ, 800);
        assert_cmpint (height, CompareOperator.EQ, 600);
        foreach (var wrong in new string[] { "800", "800x0", "x600", "1x2x3", "" })
            assert_false (AspectRatio.parse_resolution (wrong, out width, out height));

        assert_true (AspectRatio.check_bounds (0.2));
        assert_true (AspectRatio.check_bounds (5));
        assert_false (AspectRatio.check_bounds (0.19));
        assert_false (AspectRatio.check_bounds (5.1));
    }

    private void test_colors () {
        var color = Colors.hex_to_rgba ("#ff8000");
        assert_cmpstr (Colors.rgba_to_hex (color), CompareOperator.EQ, "#ff8000ff");
        assert_cmpstr (Colors.rgba_to_rgb_string (color), CompareOperator.EQ, "rgb(255,128,0)");
        assert_cmpfloat_with_epsilon (Colors.hex_to_rgba ("#ff8000", 0.5).alpha, 0.5, NEAR);
        assert_true (Colors.is_light_color_rgba ({ 1, 1, 0, 1 }));
        assert_false (Colors.is_light_color_rgba ({ 0, 0, 1, 1 }));
        // Transparent areas show a light checkerboard
        assert_true (Colors.is_light_color_rgba ({ 0, 0, 0, 0 }));
        assert_true (ColorPicker.colors_match ({ 0.5f, 0, 0, 1 }, { 0.505f, 0, 0, 1 }));
        assert_false (ColorPicker.colors_match ({ 0.5f, 0, 0, 1 }, { 0.52f, 0, 0, 1 }));
        assert_cmpint (ColorPicker.base_colors (true).length, CompareOperator.EQ, ColorPicker.base_colors ().length + 1);
    }

    private void test_misc () {
        assert_cmpint ((int) Misc.parse_json_object ("{\"a\": 3}").get_int_member ("a"), CompareOperator.EQ, 3);
        foreach (var wrong in new string[] { "", "  ", "[1]", "{broken", "3" })
            assert_true (Misc.parse_json_object (wrong) == null);
        assert_cmpint (Misc.timestamped_name ("%Y").length, CompareOperator.EQ, 4);
    }

    private void test_export_formats () {
        assert_cmpstr (AppConstants.find_export_format ("webp").mime_type, CompareOperator.EQ, "image/webp");
        assert_true (AppConstants.find_export_format ("bmp") == null);
        assert_cmpstr (AppConstants.find_export_format_for ("Photo.JPEG").id, CompareOperator.EQ, "jpeg");
        assert_cmpstr (AppConstants.find_export_format_for ("a.b.png").id, CompareOperator.EQ, "png");
        assert_true (AppConstants.find_export_format_for ("png") == null);
        assert_true (AppConstants.find_export_format (AppConstants.DEFAULT_EXPORT_FORMAT) != null);
        foreach (var gradient in AppConstants.predefined_gradients ())
            assert_true (gradient.name != "" && gradient.steps.length >= 2);
    }

    private void test_command_line_modes () {
        assert_cmpstr (App.screenshot_mode ("--screenshot"), CompareOperator.EQ, "INTERACTIVE");
        assert_cmpstr (App.screenshot_mode ("--screenshot= full "), CompareOperator.EQ, "FULL");
        assert_true (App.opens_overlay ("INTERACTIVE"));
        assert_true (App.opens_overlay ("OVERLAY"));
        assert_false (App.opens_overlay ("FULL"));
        assert_false (App.opens_overlay (null));

        var settings = Settings.get_default ();
        assert_cmpint (App.daemon_command ().length, CompareOperator.EQ, 1);
        settings.run_in_background = true;
        settings.overlay_shortcut = true;
        assert_cmpstr (string.joinv (" ", App.daemon_command ()), CompareOperator.EQ, "flamegradia-daemon --screenshot --overlay");
    }

    private void test_alignment_snap () {
        Graphene.Rect[] targets = { box (0, 0, 100, 100) };
        // Close enough, so the left edge jumps onto the right edge of the target
        assert_cmpfloat_with_epsilon (AlignmentGuides.snap (box (103, 300, 40, 40), targets, 6, false), -3, NEAR);
        // The centers line up as well
        assert_cmpfloat_with_epsilon (AlignmentGuides.snap (box (300, 28, 40, 40), targets, 6, true), 2, NEAR);
        // The pull fades out between one and two times the reach
        assert_cmpfloat_with_epsilon (AlignmentGuides.snap (box (110, 300, 40, 40), targets, 6, false), -2, NEAR);
        assert_cmpfloat_with_epsilon (AlignmentGuides.snap (box (130, 300, 40, 40), targets, 6, false), 0, NEAR);
        assert_cmpfloat_with_epsilon (AlignmentGuides.snap (box (103, 300, 40, 40), {}, 6, false), 0, NEAR);
    }

    private void test_alignment_lines () {
        var lines = 0;
        AlignmentGuides.foreach_line (box (100, 200, 40, 40), { box (0, 0, 100, 100) }, (from, to) => {
            lines++;
            // The guide runs along the shared edge, over both boxes
            same_point (from, 100, 0);
            same_point (to, 100, 240);
        });
        assert_cmpint (lines, CompareOperator.EQ, 1);
        AlignmentGuides.foreach_line (box (300, 40, 20, 20), { box (0, 0, 100, 100) }, (from, to) => {
            lines++;
            same_point (from, 0, 50);
            same_point (to, 320, 50);
        });
        assert_cmpint (lines, CompareOperator.EQ, 2);
        AlignmentGuides.foreach_line (box (333, 333, 20, 20), { box (0, 0, 100, 100) }, (from, to) => lines++);
        assert_cmpint (lines, CompareOperator.EQ, 2);
    }

    private void test_stroke_smoothing () {
        var straight = StrokePath.smooth (StrokePoint.even ({ at (0, 5), at (50, 5), at (100, 5) }), 1);
        same_point (straight[0].at, 0, 5);
        same_point (straight[straight.length - 1].at, 100, 5);
        foreach (var p in straight)
            assert_cmpfloat_with_epsilon (p.at.y, 5, NEAR);

        // A curve becomes many short pieces, and keeps its ends
        StrokePoint[] bent = { { at (0, 0), 0.2f }, { at (50, 40), 0.6f }, { at (100, 0), 1 } };
        var smooth = StrokePath.smooth (bent, 1);
        assert_cmpint (smooth.length, CompareOperator.GT, 10);
        same_point (smooth[0].at, 0, 0);
        same_point (smooth[smooth.length - 1].at, 100, 0);
        for (var i = 1; i < smooth.length; i++) {
            assert_true (smooth[i].distance (smooth[i - 1]) < 30);
            assert_true (smooth[i].width >= 0.2f - NEAR && smooth[i].width <= 1 + NEAR);
        }

        // Small wobbles are evened out
        var wobbly = StrokePath.smooth (StrokePoint.even ({ at (0, 0), at (2, 1), at (4, -1), at (6, 1), at (8, 0) }), 1);
        foreach (var p in wobbly)
            assert_true (p.at.y.abs () < 0.8f);
        // A dot has no length to divide by
        assert_cmpint (StrokePath.smooth (StrokePoint.even ({ at (3, 3), at (3, 3) }), 1).length, CompareOperator.EQ, 2);
    }

    private bool overlap (CaptureLayout.Spot a, CaptureLayout.Spot b, int size) {
        return (a.x - b.x).abs () < size && (a.y - b.y).abs () < size;
    }

    private void check_buttons (CaptureLayout.Box selection, CaptureLayout.Box area, int count) {
        const int SIZE = 40, GAP = 10;
        var spots = CaptureLayout.place (selection, area, count, SIZE, GAP);
        assert_cmpint (spots.length, CompareOperator.EQ, count);
        for (var i = 0; i < count; i++) {
            var inside = spots[i].x >= area.x && spots[i].y >= area.y
                && spots[i].x + SIZE <= area.x + area.w && spots[i].y + SIZE <= area.y + area.h;
            var free = true;
            for (var j = 0; j < i; j++)
                free = free && !overlap (spots[i], spots[j], SIZE);
            if (!inside || !free) {
                stderr.printf ("# Button %d of %d is %s for %d,%d %dx%d in %dx%d\n", i, count, inside ? "covered" : "outside",
                               selection.x, selection.y, selection.w, selection.h, area.w, area.h);
                Test.fail ();
                return;
            }
        }
    }

    // Every button has to stay reachable, wherever the selection is
    private void test_button_places () {
        foreach (var x in new int[] { 0, 5, 45, 600, 1500, 1919 })
            foreach (var y in new int[] { 0, 5, 45, 500, 1000, 1079 })
                foreach (var w in new int[] { 1, 30, 200, 900, 1920 })
                    foreach (var h in new int[] { 1, 30, 200, 700, 1080 })
                        check_buttons ({ x, y, int.min (w, 1920 - x), int.min (h, 1080 - y) }, { 0, 0, 1920, 1080 }, 19);
        check_buttons ({ 0, 0, 640, 480 }, { 0, 0, 640, 480 }, 18);
        check_buttons ({ 100, 100, 50, 50 }, { 0, 0, 640, 480 }, 18);
    }

    private void test_button_sides () {
        CaptureLayout.Box area = { 0, 0, 1000, 800 };
        // With room on all sides the first row goes below, centered on the selection
        var spots = CaptureLayout.place ({ 300, 200, 400, 300 }, area, 3, 40, 10);
        foreach (var spot in spots)
            assert_cmpint (spot.y, CompareOperator.EQ, 510);
        assert_cmpint (spots[1].x + 20, CompareOperator.EQ, 500);
        // Four buttons with three gaps are exactly as wide as this selection, so a side takes four
        spots = CaptureLayout.place ({ 400, 300, 190, 190 }, area, 16, 40, 10);
        for (var i = 0; i < 4; i++) {
            assert_true (spots[i].x == 400 + i * 50 && spots[i].y == 500);
            assert_true (spots[i + 4].x == 600 && spots[i + 4].y == 300 + i * 50);
            assert_cmpint (spots[i + 8].y, CompareOperator.EQ, 250);
            assert_cmpint (spots[i + 12].x, CompareOperator.EQ, 350);
        }
        // At the bottom of the screen that side is skipped
        foreach (var spot in CaptureLayout.place ({ 300, 500, 400, 300 }, area, 3, 40, 10))
            assert_true (spot.x >= 700);
        // Without room on any side they go inside, starting at the bottom
        foreach (var spot in CaptureLayout.place (area, area, 3, 40, 10))
            assert_cmpint (spot.y, CompareOperator.EQ, 750);
    }

    // Runs the command with a curl that repeats GoFile's documented reply instead of uploading
    private string gofile_link (string reply) throws Error {
        var folder = DirUtils.make_tmp ("curl-XXXXXX");
        var curl = Path.build_filename (folder, "curl");
        var sent = Path.build_filename (folder, "sent");
        FileUtils.set_contents (curl, "#!/bin/sh\nprintf '%s\\n' \"$@\" > '" + sent + "'\ncat <<'END'\n" + reply + "\nEND\n");
        FileUtils.chmod (curl, 0755);
        var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE);
        launcher.setenv ("PATH", folder + ":" + Environment.get_variable ("PATH"), true);
        string output, arguments;
        launcher.spawn ("bash", "-c", UploadProvider.gofile ().command, "flamegradia", "/tmp/my image.png")
            .communicate_utf8 (null, null, out output, null);
        FileUtils.get_contents (sent, out arguments);
        assert_true ("file=@/tmp/my image.png\n" in arguments);
        assert_true ("https://upload.gofile.io/uploadfile\n" in arguments);
        FileUtils.remove (curl);
        FileUtils.remove (sent);
        DirUtils.remove (folder);
        return output.strip ();
    }

    private void test_gofile_command () {
        try {
            var link = "https://gofile.io/d/x7k2p9Qm";
            assert_cmpstr (gofile_link ("""{ "status": "ok", "data": {
                "name": "a.png",
                "downloadPage": "https://gofile.io/d/x7k2p9Qm",
                "code": "Qp9w8eR7" } }"""), CompareOperator.EQ, link);
            assert_cmpstr (gofile_link ("""{"data":{"code":"x","downloadPage":"https://gofile.io/d/x7k2p9Qm","size":2},"status":"ok"}"""),
                           CompareOperator.EQ, link);
            assert_cmpstr (gofile_link ("error-file"), CompareOperator.EQ, "");
        } catch (Error e) {
            error ("Could not run the upload command: %s", e.message);
        }
    }

    private void add_basic_tests () {
        add ("/logic/geometry", test_geometry);
        add ("/logic/affine", test_affine);
        add ("/logic/aspect-ratio", test_aspect_ratio);
        add ("/logic/colors", test_colors);
        add ("/logic/misc", test_misc);
        add ("/logic/export-formats", test_export_formats);
        add ("/logic/command-line-modes", test_command_line_modes);
        add ("/logic/alignment/snap", test_alignment_snap);
        add ("/logic/alignment/lines", test_alignment_lines);
        add ("/logic/gofile-command", test_gofile_command);
        add ("/logic/stroke-smoothing", test_stroke_smoothing);
        add ("/logic/capture-buttons/places", test_button_places);
        add ("/logic/capture-buttons/sides", test_button_sides);
    }

    public void add_logic_tests () {
        add_basic_tests ();
        add_tool_tests ();
        add_annotation_tests ();
        add_image_tests ();
        add_shortcut_tests ();
    }
}
