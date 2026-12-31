// The screenshot of all monitors, with the area and the annotations on it. A window cannot cover more than
// one monitor, so this is shared: it is inside the window under the pointer, and the others paint a copy.
public class Gd.CaptureCanvas : Gtk.Widget {
    public int desktop_width { get; construct; }
    public int desktop_height { get; construct; }

    public Gdk.Texture? screenshot { get; private set; }
    public Composition composition { get; default = new Composition () { frame_enabled = false, frame_progress = 0 }; }
    public DrawingOverlay drawing { get; default = new DrawingOverlay () { can_target = false, lock_screenshot = true }; }
    public CaptureArea area { get; private set; }
    private Gtk.Picture picture = new Gtk.Picture () { content_fit = Gtk.ContentFit.FILL };

    public signal void drawn ();

    public CaptureCanvas (int desktop_width, int desktop_height) {
        Object (desktop_width: desktop_width, desktop_height: desktop_height);
    }

    construct {
        area = new CaptureArea (drawing);
        area.set_picture_reference (picture);
        drawing.set_picture_reference (picture);
        picture.set_parent (this);
        drawing.set_parent (this);
        area.set_parent (this);

        var reselect = new Gtk.GestureDrag () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        reselect.drag_begin.connect ((gesture, x, y) => {
            if (drawing.can_reselect (gesture, x, y))
                area.begin_drawing (gesture, x, y);
        });
        reselect.drag_update.connect (area.on_drag_update);
        reselect.drag_end.connect (area.on_drag_end);
        drawing.add_controller (reselect);
    }

    public override void dispose () {
        while (get_first_child () != null)
            get_first_child ().unparent ();
        base.dispose ();
    }

    public void show_screenshot (Gdk.Texture texture) {
        screenshot = texture;
        area.pixel_width = texture.width;
        area.pixel_height = texture.height;
        picture.paintable = texture;
    }

    public void show_composition () {
        picture.paintable = composition;
    }

    public override void measure (Gtk.Orientation orientation, int for_size, out int minimum, out int natural,
                                  out int minimum_baseline, out int natural_baseline) {
        minimum = natural = 0;
        minimum_baseline = natural_baseline = -1;
        for (var child = get_first_child (); child != null; child = child.get_next_sibling ())
            child.measure (orientation, -1, null, null, null, null);
    }

    public override void size_allocate (int width, int height, int baseline) {
        for (var child = get_first_child (); child != null; child = child.get_next_sibling ())
            child.allocate (width, height, -1, null);
    }

    public override void snapshot (Gtk.Snapshot snapshot) {
        base.snapshot (snapshot);
        drawn ();
    }

    // For the windows that this is not inside of
    public void paint (Gtk.Snapshot snapshot) {
        picture.snapshot (snapshot);
        drawing.snapshot (snapshot);
        area.snapshot (snapshot);
    }

    public void paint_screenshot (Gtk.Snapshot snapshot) {
        if (screenshot != null)
            snapshot.append_texture (screenshot, Graphene.Rect ().init (0, 0, desktop_width, desktop_height));
    }
}

// The part of the canvas that is on one monitor
public class Gd.CaptureView : Gtk.Widget {
    private CaptureCanvas canvas;
    private Gdk.Rectangle place;

    public CaptureView (CaptureCanvas canvas, Gdk.Rectangle place) {
        Object (overflow: Gtk.Overflow.HIDDEN);
        this.canvas = canvas;
        this.place = place;
        canvas.drawn.connect (on_drawn);

        // Only for presses that the canvas did not get: with a finger there is no motion before them
        var press = new Gtk.GestureDrag () { propagation_phase = Gtk.PropagationPhase.TARGET };
        press.drag_begin.connect (on_press);
        press.drag_update.connect (on_drag_update);
        press.drag_end.connect (on_drag_end);
        add_controller (press);
    }

    public override void dispose () {
        if (has_canvas)
            canvas.unparent ();
        base.dispose ();
    }

    public bool has_canvas {
        get { return canvas.get_parent () == this; }
    }

    public void take_canvas () {
        if (has_canvas)
            return;
        if (canvas.get_parent () != null)
            canvas.unparent ();
        canvas.set_parent (this);
        // The other windows can paint their copy before the next layout of this one
        place_canvas ();
    }

    private void on_drawn () {
        if (!has_canvas)
            queue_draw ();
    }

    private void on_press (Gtk.GestureDrag gesture, double x, double y) {
        if (!canvas.area.has_crop ()) {
            canvas.area.begin_drawing (gesture, x + place.x, y + place.y);
            return;
        }
        canvas.drawing.finish_editing ();
        take_canvas ();
    }

    private void on_drag_update (double dx, double dy) {
        canvas.area.on_drag_update (dx, dy);
    }

    private void on_drag_end (double dx, double dy) {
        canvas.area.on_drag_end ();
    }

    private void place_canvas () {
        canvas.measure (Gtk.Orientation.HORIZONTAL, -1, null, null, null, null);
        canvas.allocate (canvas.desktop_width, canvas.desktop_height, -1, new Gsk.Transform ().translate ({ -place.x, -place.y }));
    }

    public override void size_allocate (int width, int height, int baseline) {
        if (has_canvas)
            place_canvas ();
    }

    public override void snapshot (Gtk.Snapshot snapshot) {
        if (has_canvas) {
            snapshot_child (canvas, snapshot);
            return;
        }
        snapshot.translate ({ -place.x, -place.y });
        canvas.paint (snapshot);
    }
}

// The plain screenshot, for fading the overlay in and out
public class Gd.CaptureCover : Gtk.Widget {
    private CaptureCanvas canvas;
    private Gdk.Rectangle place;

    public CaptureCover (CaptureCanvas canvas, Gdk.Rectangle place) {
        Object (can_target: false, overflow: Gtk.Overflow.HIDDEN);
        this.canvas = canvas;
        this.place = place;
    }

    public override void snapshot (Gtk.Snapshot snapshot) {
        snapshot.translate ({ -place.x, -place.y });
        canvas.paint_screenshot (snapshot);
    }
}
