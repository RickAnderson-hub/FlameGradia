namespace Gd.Tests {
    // Notes what an annotation draws, so that this can be checked without a graphics card
    private class RecordingPainter : Object, Painter {
        public string[] calls = {};
        public Graphene.Rect last_rect;
        public Affine last_transform = Affine.identity ();
        public bool projected;

        private void note (string name, Graphene.Rect rect) {
            calls += name;
            last_rect = rect;
        }

        public int count (string name) {
            var n = 0;
            foreach (var call in calls)
                n += call == name ? 1 : 0;
            return n;
        }

        public void set_transform (Affine transform, Projection? projection = null) {
            // Every annotation resets the transform when it is done
            if (transform.a == 1 && transform.b == 0 && transform.tx == 0 && transform.ty == 0)
                return;
            last_transform = transform;
            projected = projected || projection != null;
        }

        public void shape (ShapeKind kind, Graphene.Rect rect, Gdk.RGBA fill, Gdk.RGBA stroke, float stroke_width, float radius = 0) {
            note (kind == ShapeKind.ELLIPSE ? "ellipse" : "rectangle", rect);
        }

        public void polyline (StrokePoint[] points, Gdk.RGBA color, float width, bool butt_caps = false, bool rainbow = false) {
            note (rainbow ? "rainbow" : "line", box (points[0].at.x, points[0].at.y, 0, 0));
        }

        public void gradient (Graphene.Rect rect, GradientKind kind, double angle, ColorStop[] stops) {
            note ("gradient", rect);
        }

        public void mesh_gradient (Graphene.Rect rect, MeshPoint[] points, double grain) {
            note ("mesh", rect);
        }

        public void texture (Gdk.Texture texture, Graphene.Rect dest, bool cover) {
            note ("texture", dest);
        }

        public void surface (Cairo.ImageSurface surface, Graphene.Rect dest, string cache_key) {
            note ("surface", dest);
        }

        public void pixelate (Graphene.Rect rect, double block_size, uint seed) {
            note ("pixelate", rect);
        }

        public void image (Gdk.Texture texture, Graphene.Rect dest, Graphene.Rect crop, Graphene.Rect frame, Gdk.RGBA matte, float radius) {
            note ("image", frame);
        }

        public void shadow (Graphene.Rect box, float radius, float sigma, float alpha) {
            note ("shadow", box);
        }

        public void spotlight (Graphene.Rect hole, float radius, Gdk.RGBA dim) {
            note ("spotlight", hole);
        }

        public void begin_highlight () {
            calls += "begin-highlight";
        }

        public void end_highlight () {
            calls += "end-highlight";
        }
    }

    private RecordingPainter painted (DrawingAction action) {
        var painter = new RecordingPainter ();
        action.render (painter, at (0, 0), 1);
        return painter;
    }

    private ToolOption option_of (DrawingMode mode, int size = 10) {
        return new ToolOption (mode) { size = size };
    }

    private DrawingAction[] one_of_each () {
        return {
            new StrokeAction (StrokePoint.even ({ at (10, 10), at (60, 40), at (110, 70) }), option_of (DrawingMode.PEN)),
            new HighlighterAction (StrokePoint.even ({ at (10, 10), at (110, 70) }), option_of (DrawingMode.HIGHLIGHTER)),
            new ArrowAction (at (10, 10), at (110, 70), false, option_of (DrawingMode.ARROW)),
            new RectAction (at (10, 10), at (110, 70), false, option_of (DrawingMode.SQUARE)),
            new CircleAction (at (10, 10), at (110, 70), false, option_of (DrawingMode.CIRCLE)),
            new CensorAction (at (10, 10), at (110, 70), 1, option_of (DrawingMode.CENSOR)),
            new SpotlightAction (at (10, 10), at (110, 70), false, option_of (DrawingMode.SPOTLIGHT)),
            new PictureAction (plain (50, 30), at (10, 10), at (110, 70), option_of (DrawingMode.SELECT)),
            new TextAction (at (60, 60), "Hello\nworld", option_of (DrawingMode.TEXT), 22),
            new NumberStampAction (at (60, 40), 1, option_of (DrawingMode.NUMBER))
        };
    }

    // What has to hold for every kind of annotation, because the selection tool relies on it
    private void test_all_annotations () {
        foreach (var action in one_of_each ()) {
            var before = action.bounds ();
            var center = action.pivot ();
            var serial = action.serial;

            action.translate (0, 0);
            assert_cmpuint (action.serial, CompareOperator.EQ, serial);
            action.translate (15, -5);
            assert_cmpuint (action.serial, CompareOperator.GT, serial);
            same_point (action.pivot (), center.x + 15, center.y - 5, 1);
            assert_cmpfloat_with_epsilon (action.bounds ().get_width (), before.get_width (), 1);
            action.move_pivot_to (center);
            same_point (action.pivot (), center.x, center.y, 1);

            // Turning goes around the center
            action.rotate_to (Math.PI / 2);
            assert_cmpfloat (action.angle, CompareOperator.EQ, Math.PI / 2);
            same_point (action.to_local (action.to_world (at (3, 4))), 3, 4, 0.1);
            var turned = Geometry.rect_of_points (action.corners ());
            assert_cmpfloat_with_epsilon (turned.get_width (), before.get_height (), 1);
            action.rotate_to (0);

            var copy = action.duplicate ();
            assert_true (copy != action && copy.get_type () == action.get_type ());
            assert_true (copy.options != action.options);
            action.resize (2, 2);
            assert_cmpfloat (action.bounds ().get_width (), CompareOperator.GT, before.get_width () * 1.4);
            // The copy does not change along, and brings the old state back
            assert_cmpfloat_with_epsilon (copy.bounds ().get_width (), before.get_width (), 1);
            action.tilt_to (5, -5);
            assert_cmpfloat (action.tilt_x, CompareOperator.EQ, DrawingAction.MAX_TILT);
            assert_true (action.tilted);
            action.restore (copy);
            assert_false (action.tilted);
            assert_cmpfloat_with_epsilon (action.bounds ().get_width (), before.get_width (), 1);

            assert_false (action.hit (at (500, 500)));
            assert_true (painted (action).calls.length > 0);
        }
    }

    private void test_strokes () {
        var option = option_of (DrawingMode.PEN);
        option.primary_color = { 1, 0, 0, 1 };
        var stroke = new StrokeAction (StrokePoint.even ({ at (0, 0), at (100, 0) }), option);
        same_rect (stroke.bounds (), -5, -5, 110, 10);
        assert_true (stroke.hit (at (50, 8)));
        assert_false (stroke.hit (at (50, 12)));

        assert_cmpint (painted (stroke).count ("line"), CompareOperator.EQ, 1);
        option.pen_style = PenStyle.RAINBOW;
        assert_cmpint (painted (stroke).count ("rainbow"), CompareOperator.EQ, 1);
        option.pen_style = PenStyle.NEON;
        assert_cmpint (painted (stroke).count ("line"), CompareOperator.EQ, 3);
        assert_cmpfloat (stroke.bounds ().get_height (), CompareOperator.EQ, 30);
        // Stamps are four times as wide as the pen, so three of them fit
        option.pen_style = PenStyle.HEARTS;
        assert_cmpint (painted (stroke).count ("surface"), CompareOperator.EQ, 3);
        stroke.points = {};
        assert_cmpint (painted (stroke).calls.length, CompareOperator.EQ, 0);
    }

    private void test_highlighter () {
        var points = StrokePoint.even ({ at (0, 10), at (50, 14), at (100, 20) });
        var straight = new HighlighterAction (points, option_of (DrawingMode.HIGHLIGHTER), true);
        assert_cmpint (straight.points.length, CompareOperator.EQ, 2);
        same_point (straight.points[1].at, 100, 10);
        assert_cmpstr (string.joinv (" ", painted (straight).calls), CompareOperator.EQ, "begin-highlight line end-highlight");
        var dot = new HighlighterAction (StrokePoint.even ({ at (0, 0) }), option_of (DrawingMode.HIGHLIGHTER));
        assert_cmpint (painted (dot).calls.length, CompareOperator.EQ, 0);
    }

    private void test_arrows () {
        var option = option_of (DrawingMode.ARROW);
        same_point (new ArrowAction (at (0, 0), at (100, 20), true, option).end, 100, 0);
        same_point (new ArrowAction (at (0, 0), at (20, 100), true, option).end, 0, 100);

        var arrow = new ArrowAction (at (0, 0), at (200, 0), false, option);
        assert_cmpint (painted (arrow).count ("line"), CompareOperator.EQ, 2);
        option.line_style = LineStyle.DOUBLE_ARROW;
        assert_cmpint (painted (arrow).count ("line"), CompareOperator.EQ, 3);
        option.line_style = LineStyle.LINE;
        assert_cmpint (painted (arrow).count ("line"), CompareOperator.EQ, 1);
        assert_cmpfloat (arrow.bounds ().get_height (), CompareOperator.EQ, 10);

        // Bending keeps the start in place, and the curve can be clicked
        arrow.bend_to (at (100, 80));
        same_point (arrow.to_world (arrow.start), 0, 0);
        assert_true (arrow.hit (at (100, 80)));
        assert_false (arrow.hit (at (100, 0)));
        assert_cmpfloat (arrow.length, CompareOperator.GT, 250);
        // Close to the line it becomes straight again
        arrow.bend_to (at (100, 4));
        assert_cmpfloat_with_epsilon (arrow.length, 200, 0.1);

        assert_cmpint (painted (new ArrowAction (at (0, 0), at (1, 0), false, option)).calls.length, CompareOperator.EQ, 0);
    }

    private void test_shapes () {
        same_point (new RectAction (at (0, 0), at (-30, 10), true, option_of (DrawingMode.SQUARE)).end, -30, 30);

        var option = option_of (DrawingMode.SQUARE);
        var rect = new RectAction (at (0, 0), at (100, 100), false, option);
        assert_true (rect.hit (at (50, 50)));
        // An empty shape is only held by its border
        option.fill_color = { 0, 0, 0, 0 };
        assert_false (rect.hit (at (50, 50)));
        assert_true (rect.hit (at (2, 50)));

        var circle = new CircleAction (at (0, 0), at (100, 100), false, option_of (DrawingMode.CIRCLE));
        assert_true (circle.hit (at (50, 50)));
        assert_false (circle.hit (at (3, 3)));
        assert_cmpint (painted (circle).count ("ellipse"), CompareOperator.EQ, 1);
        // The border is drawn inside the box
        same_rect (painted (rect).last_rect, 5, 5, 90, 90);
        assert_cmpint (painted (new RectAction (at (0, 0), at (4, 4), false, option)).calls.length, CompareOperator.EQ, 0);
    }

    private void test_censor () {
        // Blocks keep the size that was seen on the screen, whatever the zoom was
        var censor = new CensorAction (at (0, 0), at (50, 50), 0.5, option_of (DrawingMode.CENSOR));
        assert_cmpfloat (censor.block_size, CompareOperator.EQ, 20);
        var copy = (CensorAction) censor.duplicate ();
        // A different seed would show different blocks after an undo
        assert_cmpuint (copy.seed, CompareOperator.EQ, censor.seed);
        assert_cmpfloat (copy.block_size, CompareOperator.EQ, 20);
    }

    private void test_text () {
        var option = option_of (DrawingMode.TEXT);
        var text = new TextAction (at (100, 100), "Hello", option, 20);
        var before = text.bounds ();
        assert_true (text.hit (text.pivot ()));
        option.border_color = { 1, 0, 0, 1 };
        assert_cmpfloat (text.bounds ().get_width (), CompareOperator.GT, before.get_width ());
        text.text = "Hello\nthere";
        assert_cmpfloat (text.bounds ().get_height (), CompareOperator.GT, before.get_height () * 1.5);

        Graphene.Point top, bottom, end_top, end_bottom;
        text.caret (0, out top, out bottom);
        assert_true (bottom.y > top.y);
        text.caret (5, out end_top, out end_bottom);
        assert_true (end_top.x > top.x);
        assert_cmpint (text.index_at (Geometry.midpoint (end_top, end_bottom)), CompareOperator.EQ, 5);
        // Clicking behind an accented letter lands behind all of its bytes
        text.text = "é";
        text.caret (2, out top, out bottom);
        assert_cmpint (text.index_at (at (top.x + 20, (top.y + bottom.y) / 2)), CompareOperator.EQ, 2);

        text.resize (1000, 1000);
        assert_cmpfloat (text.font_size, CompareOperator.EQ, 2000);
        text.resize (0.00001, 0.00001);
        assert_cmpfloat (text.font_size, CompareOperator.EQ, 4);
        text.text = "";
        assert_cmpint (painted (text).calls.length, CompareOperator.EQ, 0);
    }

    private void test_numbers () {
        var stamp = new NumberStampAction (at (100, 100), 3, option_of (DrawingMode.NUMBER));
        assert_cmpstr (string.joinv (" ", painted (stamp).calls), CompareOperator.EQ, "ellipse surface");
        var small = stamp.bounds ();
        // Too short to be a tail
        stamp.point_to (at (110, 100));
        same_rect (stamp.bounds (), small.get_x (), small.get_y (), small.get_width (), small.get_height ());
        stamp.point_to (at (200, 100));
        assert_true (stamp.hit (at (190, 100)));
        assert_false (stamp.hit (at (190, 120)));
        assert_cmpint (painted (stamp).count ("surface"), CompareOperator.EQ, 2);
        stamp.resize (100, 100);
        assert_cmpfloat (stamp.scale, CompareOperator.EQ, 20);
        var serial = stamp.serial;
        stamp.number = 3;
        assert_cmpuint (stamp.serial, CompareOperator.EQ, serial);
        stamp.number = 4;
        assert_cmpint (((NumberStampAction) stamp.duplicate ()).number, CompareOperator.EQ, 4);
    }

    private void test_pictures () {
        var option = option_of (DrawingMode.SELECT);
        // White with a black box, 10 pixels closer to the left than to the right
        var texture = texture_of (100, 50, (x, y) => x >= 10 && x < 80 && y >= 10 && y < 40 ? BLACK : WHITE);
        var picture = new PictureAction (texture, at (0, 0), at (200, 100), option);
        assert_true (picture.keeps_aspect && picture.can_tilt);
        assert_cmpstr (string.joinv (" ", painted (picture).calls), CompareOperator.EQ, "image");
        same_rect (painted (picture).last_rect, 0, 0, 200, 100);
        option.shadow_strength = 5;
        assert_cmpint (painted (picture).count ("shadow"), CompareOperator.EQ, 3);
        // Balancing makes room on the left, twice as large because the picture is
        option.auto_balance = true;
        same_rect (painted (picture).last_rect, -20, -20, 220, 140);

        // The shadow of a window screenshot follows the window, not its transparent edge
        var window = texture_of (100, 100, (x, y) => x >= 20 && x < 80 && y >= 20 && y < 80 ? BLUE : 0);
        var shaped = option_of (DrawingMode.SELECT);
        shaped.shadow_strength = 5;
        var painter = new RecordingPainter ();
        new PictureAction (window, at (0, 0), at (100, 100), shaped).render (painter, at (0, 0), 1);
        assert_cmpint (painter.count ("shadow"), CompareOperator.EQ, 3);

        picture.tilt_to (0.2, 0.1);
        assert_true (painted (picture).projected);
        assert_cmpint (painted (new PictureAction (null, at (0, 0), at (9, 9), option)).calls.length, CompareOperator.EQ, 0);
    }

    private void test_screenshot_action () {
        var screenshot = new ScreenshotAction ();
        screenshot.reset ("key", 640, 480);
        assert_false (screenshot.transformed);
        screenshot.translate (5, 0);
        assert_true (screenshot.transformed);
        var copy = (ScreenshotAction) screenshot.duplicate ();
        assert_true (copy.transformed && copy.key == "key" && copy.width == 640);
        screenshot.reset ("key", 640, 480);
        assert_false (screenshot.transformed);
        screenshot.rotate_to (1);
        assert_true (screenshot.transformed);
    }

    private Gee.ArrayList<DrawingAction> list_of (DrawingAction[] actions) {
        var list = new Gee.ArrayList<DrawingAction> ();
        foreach (var action in actions)
            list.add (action);
        return list;
    }

    private RectAction square (float x, float y, float size = 100) {
        return new RectAction (at (x, y), at (x + size, y + size), false, option_of (DrawingMode.SQUARE));
    }

    private void test_history () {
        var actions = new Gee.ArrayList<DrawingAction> ();
        var pinned = new ScreenshotAction ();
        var history = new History (actions, pinned);
        assert_false (history.can_undo || history.can_redo);
        history.undo ();
        history.redo ();
        history.flush ();
        assert_false (history.can_undo);

        var first = square (0, 0);
        actions.add (first);
        history.flush ();
        first.translate (50, 0);
        first.options.size = 20;
        history.flush ();
        assert_true (history.can_undo);

        history.undo ();
        assert_cmpfloat (first.start.x, CompareOperator.EQ, 0);
        assert_cmpint (first.options.size, CompareOperator.EQ, 10);
        history.undo ();
        assert_cmpint (actions.size, CompareOperator.EQ, 0);
        assert_false (history.can_undo);
        history.redo ();
        history.redo ();
        assert_cmpint (actions.size, CompareOperator.EQ, 1);
        assert_cmpfloat (first.start.x, CompareOperator.EQ, 50);
        assert_false (history.can_redo);

        // A new change after an undo drops what could be redone
        history.undo ();
        actions.add (square (10, 10));
        history.flush ();
        assert_false (history.can_redo);
        history.clear ();
        assert_false (history.can_undo);
        assert_cmpint (actions.size, CompareOperator.EQ, 2);
    }

    private void test_history_options () {
        var actions = new Gee.ArrayList<DrawingAction> ();
        var history = new History (actions, new ScreenshotAction ());
        var item = square (0, 0);
        actions.add (item);
        history.flush ();
        var before = item.options.key ();
        var o = item.options;
        o.size = 21;
        o.primary_color = o.fill_color = o.border_color = { 0, 1, 0, 1 };
        o.font = "Some Font";
        o.pen_style = o.pen_style.next ();
        o.line_style = LineStyle.DOUBLE_ARROW;
        o.corner_radius = 3;
        o.shadow_strength = 4;
        o.auto_balance = !o.auto_balance;
        var after = o.key ();
        history.flush ();
        history.undo ();
        assert_cmpstr (item.options.key (), CompareOperator.EQ, before);
        history.redo ();
        assert_cmpstr (item.options.key (), CompareOperator.EQ, after);
    }

    // Changes that were not flushed yet are part of the first undo
    private void test_history_pending () {
        var actions = new Gee.ArrayList<DrawingAction> ();
        var pinned = new ScreenshotAction ();
        var history = new History (actions, pinned);
        pinned.rotate_to (1);
        history.undo ();
        assert_cmpfloat (pinned.angle, CompareOperator.EQ, 0);
        history.redo ();
        assert_cmpfloat (pinned.angle, CompareOperator.EQ, 1);
        // Rebasing accepts the current state without a step to undo
        pinned.rotate_to (2);
        history.rebase ();
        history.flush ();
        history.undo ();
        assert_cmpfloat (pinned.angle, CompareOperator.EQ, 0);
    }

    private void test_selection () {
        var selection = new Selection ();
        var changes = 0;
        selection.changed.connect (() => changes++);
        var a = square (0, 0);
        var b = square (200, 100);
        selection.clear ();
        assert_cmpint (changes, CompareOperator.EQ, 0);
        selection.toggle (a);
        assert_true (selection.single == a && !selection.locks_aspect);
        selection.toggle (b);
        assert_true (selection.single == null && selection.contains (b));
        same_point (selection.box ().center, 150, 100);
        assert_cmpfloat (selection.box ().width, CompareOperator.EQ, 300);
        selection.retain (list_of ({ b }));
        assert_true (selection.single == b);
        selection.toggle (b);
        assert_true (selection.is_empty);
        selection.set_single (new TextAction (at (0, 0), "x", option_of (DrawingMode.TEXT), 20));
        assert_true (selection.locks_aspect);
        selection.set_single (null);
        assert_true (selection.is_empty);
    }

    private void test_handles () {
        var box = SelectionBox.around (list_of ({ square (0, 0) }));
        foreach (var handle in Handle.resize_handles ()) {
            assert_true (handle.is_resize ());
            same_point (box.handle_point (handle), 50 + 50 * handle.dx (), 50 + 50 * handle.dy ());
        }
        assert_true (Handle.NORTH_WEST.is_corner () && !Handle.NORTH.is_corner ());
        assert_false (Handle.MOVE.is_resize () || Handle.ROTATE.is_resize ());
        box.angle = Math.PI / 2;
        same_point (box.handle_point (Handle.EAST), 50, 100);
        assert_true (box.contains (at (105, 50), 6));
        assert_false (box.contains (at (105, 50), 4));
    }

    private SelectionTransform grab (DrawingAction[] actions, Handle handle, Graphene.Point start) {
        var list = list_of (actions);
        return new SelectionTransform (list, SelectionBox.around (list), handle, start);
    }

    private void test_transform_move () {
        var a = square (0, 0);
        var move = grab ({ a }, Handle.MOVE, at (50, 50));
        assert_false (move.modified);
        move.update (at (80, 60), false, false);
        same_point (a.start, 30, 10);
        // Constrained moves follow the longer direction
        move.update (at (80, 60), true, false);
        same_point (a.start, 30, 0);
        move.update (at (55, 90), true, false);
        same_point (a.start, 0, 40);
        // Back at the start nothing has changed
        move.update (at (50, 50), false, false);
        assert_false (move.modified);
        same_point (a.start, 0, 0);
    }

    private void test_transform_resize () {
        var a = square (0, 0);
        var resize = grab ({ a }, Handle.SOUTH_EAST, at (100, 100));
        resize.update (at (200, 150), false, false);
        same_rect (a.bounds (), 0, 0, 200, 150);
        resize.update (at (200, 200), true, false);
        same_rect (a.bounds (), 0, 0, 200, 200);
        // Past the opposite corner it stays at least a pixel large
        resize.update (at (-50, -50), false, false);
        assert_true (a.bounds ().get_width () >= 0.9f);
        resize.cancel ();
        same_rect (a.bounds (), 0, 0, 100, 100);

        grab ({ a }, Handle.WEST, at (0, 50)).update (at (-50, 70), false, false);
        same_rect (a.bounds (), -50, 0, 150, 100);

        // Several annotations keep their places relative to each other
        var b = square (0, 0, 50);
        var c = square (50, 50, 50);
        grab ({ b, c }, Handle.SOUTH_EAST, at (100, 100)).update (at (200, 200), false, false);
        same_rect (b.bounds (), 0, 0, 100, 100);
        same_rect (c.bounds (), 100, 100, 100, 100);
        // One that lies on its side is scaled along its own directions
        var turned = square (0, 0, 50);
        turned.rotate_to (Math.PI / 2);
        grab ({ turned, square (50, 0, 50) }, Handle.EAST, at (100, 25)).update (at (200, 25), false, false);
        assert_cmpfloat_with_epsilon (turned.bounds ().get_height (), 100, 1);
        var diagonal = square (0, 0, 50);
        diagonal.rotate_to (Math.PI / 4);
        grab ({ diagonal, square (100, 0, 50) }, Handle.EAST, at (150, 25)).update (at (310, 25), false, false);
        assert_cmpfloat (diagonal.bounds ().get_width (), CompareOperator.GT, 55);
    }

    private void test_transform_rotate () {
        var a = square (0, 0);
        var rotate = grab ({ a }, Handle.ROTATE, at (50, -30));
        rotate.update (at (130, 50), false, false);
        assert_cmpfloat_with_epsilon (a.angle, Math.PI / 2, NEAR);
        same_point (a.pivot (), 50, 50);
        // Constrained turns go in steps of 15 degrees
        rotate.update (at (128, 60), true, false);
        assert_cmpfloat_with_epsilon (Math.remainder (a.angle, Math.PI / 12), 0, NEAR);
        var b = square (0, 0, 50);
        var c = square (100, 0, 50);
        grab ({ b, c }, Handle.ROTATE, at (75, -30)).update (at (75 + 55, 25), false, false);
        same_point (b.pivot (), 75, -25);
    }

    private void test_transform_tilt_and_bend () {
        var picture = new PictureAction (plain (10, 10), at (0, 0), at (100, 100), option_of (DrawingMode.SELECT));
        var tilt = grab ({ picture }, Handle.TILT, at (50, 50));
        tilt.update (at (75, 60), true, false);
        assert_cmpfloat_with_epsilon (picture.tilt_y, DrawingAction.MAX_TILT / 2, NEAR);
        assert_cmpfloat (picture.tilt_x, CompareOperator.EQ, 0);
        tilt.update (at (55, 90), true, false);
        assert_cmpfloat (picture.tilt_y, CompareOperator.EQ, 0);
        assert_true (tilt.modified);
        var pair = grab ({ square (0, 0), square (9, 9) }, Handle.TILT, at (0, 0));
        pair.update (at (9, 0), false, false);
        assert_false (pair.modified);

        var arrow = new ArrowAction (at (0, 0), at (200, 0), false, option_of (DrawingMode.ARROW));
        grab ({ arrow }, Handle.BEND, at (100, 0)).update (at (100, 60), false, false);
        assert_true (arrow.hit (at (100, 60)));
    }

    private void add_annotation_tests () {
        add ("/logic/annotations/all", test_all_annotations);
        add ("/logic/annotations/strokes", test_strokes);
        add ("/logic/annotations/highlighter", test_highlighter);
        add ("/logic/annotations/arrows", test_arrows);
        add ("/logic/annotations/shapes", test_shapes);
        add ("/logic/annotations/censor", test_censor);
        add ("/logic/annotations/text", test_text);
        add ("/logic/annotations/numbers", test_numbers);
        add ("/logic/annotations/pictures", test_pictures);
        add ("/logic/annotations/screenshot", test_screenshot_action);
        add ("/logic/history/steps", test_history);
        add ("/logic/history/steps-options", test_history_options);
        add ("/logic/history/pending", test_history_pending);
        add ("/logic/selection/items", test_selection);
        add ("/logic/selection/handles", test_handles);
        add ("/logic/selection/move", test_transform_move);
        add ("/logic/selection/resize", test_transform_resize);
        add ("/logic/selection/rotate", test_transform_rotate);
        add ("/logic/selection/tilt-and-bend", test_transform_tilt_and_bend);
    }
}
