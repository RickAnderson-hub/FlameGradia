// The editor's area selection with the looks and controls of Flameshot
public class Gd.CaptureArea : CropOverlay {
    public const Gdk.RGBA UI_COLOR = { 0.455f, 0, 0.588f, 1 };
    private const Gdk.RGBA OUTSIDE = { 0, 0, 0, 0.745f };
    private const float HANDLE_RADIUS = 6;
    private const float BORDER = 2;
    private const float LABEL_PAD = 6;
    private const float LABEL_GAP = 10;
    private const int CLICK_SLOP = 4;

    public bool label_inside { get; set; }
    // The selection in image pixels, as shown next to it
    public string size_text { get; set; default = ""; }

    // The monitor that shows the size
    public Graphene.Rect label_bounds { get; set; default = Graphene.Rect.zero (); }

    private weak DrawingOverlay drawing;

    public CaptureArea (DrawingOverlay drawing) {
        Object (freehand: true, interactive: true);
        this.drawing = drawing;
    }

    construct {
        var press = new Gtk.GestureClick () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        press.pressed.connect (() => drawing.deselect ());
        add_controller (press);
        notify["label-inside"].connect (queue_draw);
        notify["size-text"].connect (queue_draw);
        notify["label-bounds"].connect (queue_draw);
    }

    // Clicks that this returns false for reach the drawing below
    public override bool contains (double x, double y) {
        if (!has_crop ())
            return x >= 0 && y >= 0 && x < get_width () && y < get_height ();
        if (drawing.text_editing)
            return false;
        // Both cover the whole window, so they share their coordinates
        if (!handles_only && drawing.hits_annotation (x, y))
            return false;
        return base.contains (x, y);
    }

    public override void on_drag_update (double ox, double oy) {
        if (!dragging && Math.hypot (ox, oy) < CLICK_SLOP)
            return;
        base.on_drag_update (ox, oy);

        // Shift moves the opposite edges too
        if (grabbed == 0 || grabbed == MOVE || !shift_held ())
            return;
        var dx = (grabbed & RIGHT) != 0 ? ox : (grabbed & LEFT) != 0 ? -ox : 0;
        var dy = (grabbed & BOTTOM) != 0 ? oy : (grabbed & TOP) != 0 ? -oy : 0;
        grow (dx / get_width (), dy / get_height ());
    }

    private bool shift_held () {
        var keyboard = get_display ().get_default_seat ()?.get_keyboard ();
        return keyboard != null && Gdk.ModifierType.SHIFT_MASK in keyboard.modifier_state;
    }

    // Grows the area from the start of the drag by the same amount on both sides
    private void grow (double dx, double dy) {
        dx = dx.clamp (-sw / 2, double.max (0, double.min (sx, 1 - sx - sw)));
        dy = dy.clamp (-sh / 2, double.max (0, double.min (sy, 1 - sy - sh)));
        set_crop_rectangle (sx - dx, sy - dy, sw + 2 * dx, sh + 2 * dy);
    }

    private Graphene.Rect bounds () {
        double x, y, w, h;
        get_crop_rectangle (out x, out y, out w, out h);
        return Graphene.Rect ().init ((float) (x * get_width ()), (float) (y * get_height ()),
                                      (float) (w * get_width ()), (float) (h * get_height ()));
    }

    public override void snapshot (Gtk.Snapshot snapshot) {
        float width = get_width (), height = get_height ();
        if (!has_crop ()) {
            fill (snapshot, OUTSIDE, 0, 0, width, height);
            return;
        }

        var c = bounds ();
        float l = c.get_x (), t = c.get_y (), r = l + c.get_width (), b = t + c.get_height ();
        fill (snapshot, OUTSIDE, 0, 0, width, t);
        fill (snapshot, OUTSIDE, 0, b, width, height - b);
        fill (snapshot, OUTSIDE, 0, t, l, b - t);
        fill (snapshot, OUTSIDE, r, t, width - r, b - t);

        fill (snapshot, UI_COLOR, l - BORDER, t - BORDER, r - l + 2 * BORDER, BORDER);
        fill (snapshot, UI_COLOR, l - BORDER, b, r - l + 2 * BORDER, BORDER);
        fill (snapshot, UI_COLOR, l - BORDER, t, BORDER, b - t);
        fill (snapshot, UI_COLOR, r, t, BORDER, b - t);

        for (var i = 0; i < 9; i++) {
            if (i == 4)
                continue;
            Graphene.Point p = { l + (r - l) * (i % 3) / 2, t + (b - t) * (i / 3) / 2 };
            disc (snapshot, { 1, 1, 1, 1 }, p, HANDLE_RADIUS + 1);
            disc (snapshot, UI_COLOR, p, HANDLE_RADIUS);
        }
        snapshot_size (snapshot);
    }

    private Graphene.Rect label_box (Pango.Layout layout, bool inside) {
        int w, h;
        layout.get_pixel_size (out w, out h);
        var view = label_bounds;
        var c = bounds ();
        c.intersection (view, out c);
        var width = w + 2 * LABEL_PAD;
        var height = h + LABEL_PAD;
        return Graphene.Rect ().init ((c.get_x () + LABEL_GAP).clamp (view.get_x (), view.get_x () + float.max (0, view.get_width () - width)),
                                      inside ? c.get_y () + LABEL_GAP : c.get_y () - height - LABEL_GAP, width, height);
    }

    // Where the size is shown unless something is in the way
    public Graphene.Rect outer_label_box () {
        return label_box (create_pango_layout (size_text), false);
    }

    private void snapshot_size (Gtk.Snapshot snapshot) {
        var layout = create_pango_layout (size_text);
        var box = label_box (layout, label_inside);
        if (box.get_y () < label_bounds.get_y ())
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
