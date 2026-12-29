public class Gd.CaptureSelection : Gtk.Widget {
    public const Gdk.RGBA UI_COLOR = { 0.455f, 0, 0.588f, 1 };
    private const Gdk.RGBA DIM = { 0, 0, 0, 0.745f };
    private const float HANDLE_RADIUS = 6;
    private const float GRAB = 12;
    private const float BORDER = 2;
    private const float LABEL_PAD = 6;
    private const float LABEL_GAP = 10;
    private const int CLICK_SLOP = 4;

    private const uint LEFT = 1;
    private const uint TOP = 2;
    private const uint RIGHT = 4;
    private const uint BOTTOM = 8;
    private const uint MOVE = 16;
    private const uint CREATE = 32;

    public bool dragging { get; private set; }
    public bool empty { get; private set; default = true; }
    public bool label_inside { get; set; }

    // The selection in image pixels
    private int left;
    private int top;
    private int right;
    private int bottom;

    private int start[4];
    private uint grabbed;
    private int anchor_x;
    private int anchor_y;
    private weak MainWindow window;

    public signal void changed ();

    public CaptureSelection (MainWindow window) {
        this.window = window;
    }

    construct {
        hexpand = vexpand = true;

        var drag = new Gtk.GestureDrag () { button = Gdk.BUTTON_PRIMARY };
        drag.drag_begin.connect (on_drag_begin);
        drag.drag_update.connect ((dx, dy) => {
            var modifiers = drag.get_current_event_state ();
            on_drag_update (dx, dy, Gdk.ModifierType.SHIFT_MASK in modifiers);
        });
        drag.drag_end.connect (on_drag_end);
        add_controller (drag);

        var motion = new Gtk.EventControllerMotion ();
        motion.motion.connect ((x, y) => {
            if (grabbed == 0)
                set_cursor_from_name (cursor_for (parts_at (x, y)));
        });
        add_controller (motion);
    }

    private int image_width {
        get { return window.composition.output_width; }
    }

    private int image_height {
        get { return window.composition.output_height; }
    }

    private bool selecting {
        get { return window.drawing_overlay.options.mode == DrawingMode.SELECT; }
    }

    private Graphene.Rect image () {
        return PictureGeometry.picture_display_bounds (window.image_bin.picture, this);
    }

    // The whole image counts as selected until the user picks an area
    public Graphene.Rect region () {
        if (empty)
            return Graphene.Rect ().init (0, 0, image_width, image_height);
        return Graphene.Rect ().init (left, top, right - left, bottom - top);
    }

    public Graphene.Rect widget_bounds () {
        var img = image ();
        var sx = img.get_width () / image_width;
        var sy = img.get_height () / image_height;
        return Graphene.Rect ().init (img.get_x () + left * sx, img.get_y () + top * sy, (right - left) * sx, (bottom - top) * sy);
    }

    public void clear () {
        empty = true;
        update ();
    }

    public void select_all () {
        assign (0, 0, image_width, image_height);
    }

    public void move_by (int dx, int dy) {
        if (empty)
            return;
        dx = dx.clamp (-left, image_width - right);
        dy = dy.clamp (-top, image_height - bottom);
        assign (left + dx, top + dy, right + dx, bottom + dy);
    }

    // Moves the right and bottom edges, and the opposite ones the other way when symmetric
    public void grow_by (int dx, int dy, bool symmetric) {
        if (empty)
            return;
        var l = symmetric ? left - dx : left;
        var t = symmetric ? top - dy : top;
        if (right + dx - l < 1 || bottom + dy - t < 1)
            return;
        assign (l, t, right + dx, bottom + dy);
    }

    private void assign (int x0, int y0, int x1, int y1) {
        left = int.min (x0, x1).clamp (0, image_width - 1);
        top = int.min (y0, y1).clamp (0, image_height - 1);
        right = int.max (x0, x1).clamp (left + 1, image_width);
        bottom = int.max (y0, y1).clamp (top + 1, image_height);
        empty = false;
        update ();
    }

    private void update () {
        queue_draw ();
        changed ();
    }

    private void to_image (double x, double y, out int px, out int py) {
        var img = image ();
        px = ((int) Math.round ((x - img.get_x ()) / img.get_width () * image_width)).clamp (0, image_width);
        py = ((int) Math.round ((y - img.get_y ()) / img.get_height () * image_height)).clamp (0, image_height);
    }

    // Clicks that this returns false for reach the drawing below
    public override bool contains (double x, double y) {
        if (window == null || x < 0 || y < 0 || x >= get_width () || y >= get_height ())
            return false;
        if (empty)
            return true;
        if (window.drawing_overlay.text_editing)
            return false;
        Graphene.Point p;
        if (selecting) {
            if (compute_point (window.drawing_overlay, { (float) x, (float) y }, out p)
                && window.drawing_overlay.hits_annotation (p.x, p.y))
                return false;
            return true;
        }
        return handle_at (x, y) != 0;
    }

    private uint handle_at (double x, double y) {
        foreach (var handle in handles ()) {
            var p = handle_point (handle);
            if (Math.hypot (p.x - x, p.y - y) <= GRAB)
                return handle;
        }
        return 0;
    }

    private static uint[] handles () {
        return { LEFT | TOP, RIGHT | TOP, RIGHT | BOTTOM, LEFT | BOTTOM, LEFT, TOP, RIGHT, BOTTOM };
    }

    private Graphene.Point handle_point (uint handle) {
        var b = widget_bounds ();
        return {
            (handle & LEFT) != 0 ? b.get_x () : (handle & RIGHT) != 0 ? b.get_x () + b.get_width () : b.get_x () + b.get_width () / 2,
            (handle & TOP) != 0 ? b.get_y () : (handle & BOTTOM) != 0 ? b.get_y () + b.get_height () : b.get_y () + b.get_height () / 2
        };
    }

    private uint parts_at (double x, double y) {
        if (empty)
            return CREATE;
        var handle = handle_at (x, y);
        if (handle != 0)
            return handle;
        return widget_bounds ().contains_point ({ (float) x, (float) y }) ? MOVE : CREATE;
    }

    private void on_drag_begin (Gtk.GestureDrag gesture, double x, double y) {
        window.drawing_overlay.deselect ();
        grabbed = parts_at (x, y);
        start = { left, top, right, bottom };
        to_image (x, y, out anchor_x, out anchor_y);
        gesture.set_state (Gtk.EventSequenceState.CLAIMED);
    }

    private void on_drag_update (double dx, double dy, bool symmetric) {
        if (grabbed == 0 || (!dragging && Math.hypot (dx, dy) < CLICK_SLOP))
            return;
        dragging = true;

        var img = image ();
        var ox = (int) Math.round (dx / img.get_width () * image_width);
        var oy = (int) Math.round (dy / img.get_height () * image_height);
        if (grabbed == CREATE) {
            assign (anchor_x, anchor_y, (anchor_x + ox).clamp (0, image_width), (anchor_y + oy).clamp (0, image_height));
        } else if (grabbed == MOVE) {
            ox = ox.clamp (-start[0], image_width - start[2]);
            oy = oy.clamp (-start[1], image_height - start[3]);
            assign (start[0] + ox, start[1] + oy, start[2] + ox, start[3] + oy);
        } else {
            int l = start[0], t = start[1], r = start[2], b = start[3];
            if ((grabbed & LEFT) != 0) {
                l += ox;
                r -= symmetric ? ox : 0;
            } else if ((grabbed & RIGHT) != 0) {
                r += ox;
                l -= symmetric ? ox : 0;
            }
            if ((grabbed & TOP) != 0) {
                t += oy;
                b -= symmetric ? oy : 0;
            } else if ((grabbed & BOTTOM) != 0) {
                b += oy;
                t -= symmetric ? oy : 0;
            }
            assign (l, t, r, b);
        }
    }

    private void on_drag_end () {
        grabbed = 0;
        if (!dragging)
            return;
        dragging = false;
        update ();
    }

    private static unowned string cursor_for (uint part) {
        switch (part) {
        case LEFT | TOP: return "nw-resize";
        case RIGHT | TOP: return "ne-resize";
        case RIGHT | BOTTOM: return "se-resize";
        case LEFT | BOTTOM: return "sw-resize";
        case LEFT: case RIGHT: return "ew-resize";
        case TOP: case BOTTOM: return "ns-resize";
        case MOVE: return "move";
        default: return "crosshair";
        }
    }

    public override void snapshot (Gtk.Snapshot snapshot) {
        float width = get_width (), height = get_height ();
        if (empty) {
            snapshot.append_color (DIM, Graphene.Rect ().init (0, 0, width, height));
            return;
        }

        var b = widget_bounds ();
        float l = b.get_x (), t = b.get_y (), r = l + b.get_width (), bot = t + b.get_height ();
        fill (snapshot, DIM, 0, 0, width, t);
        fill (snapshot, DIM, 0, bot, width, height - bot);
        fill (snapshot, DIM, 0, t, l, bot - t);
        fill (snapshot, DIM, r, t, width - r, bot - t);

        fill (snapshot, UI_COLOR, l - BORDER, t - BORDER, r - l + 2 * BORDER, BORDER);
        fill (snapshot, UI_COLOR, l - BORDER, bot, r - l + 2 * BORDER, BORDER);
        fill (snapshot, UI_COLOR, l - BORDER, t, BORDER, bot - t);
        fill (snapshot, UI_COLOR, r, t, BORDER, bot - t);

        foreach (var handle in handles ()) {
            var p = handle_point (handle);
            disc (snapshot, { 1, 1, 1, 1 }, p, HANDLE_RADIUS + 1);
            disc (snapshot, UI_COLOR, p, HANDLE_RADIUS);
        }
        snapshot_size (snapshot);
    }

    private Graphene.Rect label_box (Pango.Layout layout, bool inside) {
        int w, h;
        layout.get_pixel_size (out w, out h);
        var b = widget_bounds ();
        var width = w + 2 * LABEL_PAD;
        var height = h + LABEL_PAD;
        return Graphene.Rect ().init ((b.get_x () + LABEL_GAP).clamp (0, float.max (0, get_width () - width)),
                                      inside ? b.get_y () + LABEL_GAP : b.get_y () - height - LABEL_GAP, width, height);
    }

    private Pango.Layout size_layout () {
        return create_pango_layout ("%d × %d".printf (right - left, bottom - top));
    }

    // Where the size is shown unless something is in the way
    public Graphene.Rect outer_label_box () {
        return label_box (size_layout (), false);
    }

    private void snapshot_size (Gtk.Snapshot snapshot) {
        var layout = size_layout ();
        var box = label_box (layout, label_inside);
        if (box.get_y () < 0)
            box = label_box (layout, true);
        var rounded = Gsk.RoundedRect ();
        rounded.init_from_rect (box, 6);
        snapshot.push_rounded_clip (rounded);
        snapshot.append_color (UI_COLOR, rounded.bounds);
        snapshot.pop ();
        snapshot.save ();
        snapshot.translate ({ box.get_x () + LABEL_PAD, box.get_y () + LABEL_PAD / 2 });
        snapshot.append_layout (layout, { 1, 1, 1, 1 });
        snapshot.restore ();
    }

    private static void disc (Gtk.Snapshot snapshot, Gdk.RGBA color, Graphene.Point c, float radius) {
        var circle = Gsk.RoundedRect ();
        circle.init_from_rect (Graphene.Rect ().init (c.x - radius, c.y - radius, 2 * radius, 2 * radius), radius);
        snapshot.push_rounded_clip (circle);
        snapshot.append_color (color, circle.bounds);
        snapshot.pop ();
    }

    private static void fill (Gtk.Snapshot snapshot, Gdk.RGBA color, float x, float y, float w, float h) {
        if (w > 0 && h > 0)
            snapshot.append_color (color, Graphene.Rect ().init (x, y, w, h));
    }
}
