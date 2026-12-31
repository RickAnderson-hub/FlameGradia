// What every overlay needs. The interface on top of the screenshot is up to the subclass.
public abstract class Gd.CaptureWindow : Adw.ApplicationWindow {
    private const uint FADE_TIME = 200;

    protected CaptureSession session;
    protected Gdk.Monitor monitor;
    protected Gdk.Texture? texture;
    protected Composition composition = new Composition () { frame_enabled = false, frame_progress = 0 };

    protected Gtk.Overlay overlay = new Gtk.Overlay () { opacity = 0 };
    private Adw.TimedAnimation? dim_fade;
    private bool mapped = false;
    private Gtk.Picture picture = new Gtk.Picture () { content_fit = Gtk.ContentFit.FILL };
    protected DrawingOverlay drawing = new DrawingOverlay () { can_target = false, lock_screenshot = true };
    protected CropOverlay area;
    protected Gtk.Revealer hint_revealer = new Gtk.Revealer () {
        transition_type = Gtk.RevealerTransitionType.CROSSFADE, transition_duration = 200, can_target = false,
        halign = Gtk.Align.CENTER, valign = Gtk.Align.CENTER
    };

    private bool canvas_requested = false;

    protected CaptureWindow (App app, CaptureSession session, Gdk.Monitor monitor) {
        Object (application: app, decorated: false, title: _("Take a Screenshot"), transient_for: session.anchor,
                default_width: 1, default_height: 1, width_request: 1, height_request: 1);
        this.session = session;
        this.monitor = monitor;
        add_css_class ("capture");

        area = create_area ();
        area.set_picture_reference (picture);
        drawing.set_picture_reference (picture);
        area.changed.connect (update_toolbar);
        overlay.child = picture;
        overlay.add_overlay (drawing);
        overlay.add_overlay (area);
        overlay.add_overlay (hint_revealer);
        content = overlay;
        build_toolbar ();

        var keys = new Gtk.EventControllerKey () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        keys.key_pressed.connect (on_key);
        ((Gtk.Widget) this).add_controller (keys);

        var reselect = new Gtk.GestureDrag () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        reselect.drag_begin.connect ((gesture, x, y) => {
            if (drawing.can_reselect (gesture, x, y))
                area.begin_drawing (gesture, x, y);
        });
        reselect.drag_update.connect (area.on_drag_update);
        reselect.drag_end.connect (area.on_drag_end);
        drawing.add_controller (reselect);

        ((Gtk.Widget) this).realize.connect (on_realize);
        session.ready.connect (try_reveal);
    }

    protected abstract void build_toolbar ();
    protected abstract void show_bars (bool shown);
    protected abstract void place_bars ();
    protected abstract void on_canvas_loaded ();
    protected abstract CropOverlay create_area ();
    // How many image pixels a drawing unit takes, or 0 for the same as in the editor
    protected abstract double unit_scale ();
    public abstract bool on_key (uint key, uint code, Gdk.ModifierType state);

    public async void load_canvas () {
        if (canvas_requested)
            return;
        canvas_requested = true;
        try {
            composition.load (yield LoadedImage.from_texture (texture, ImageOrigin.SCREENSHOT, "", unit_scale ()));
            picture.paintable = composition;
        } catch (Error e) {
            warning ("Failed to prepare the drawing tools: %s", e.message);
        }
        on_canvas_loaded ();
    }

    private void on_realize () {
        get_surface ().layout.connect ((width, height) => {
            if (width > 1 && texture != null && overlay.opacity == 0)
                show_content ();
        });
        ulong handler = 0;
        var clock = get_surface ().get_frame_clock ();
        handler = clock.after_paint.connect (() => {
            clock.disconnect (handler);
            prewarm_renderer ();
            mapped = true;
            try_reveal ();
        });
    }

    private void prewarm_renderer () {
        Gsk.RoundedRect shape = {};
        shape.init_from_rect (Graphene.Rect ().init (0, 0, 64, 32), 16);
        Gdk.RGBA edge = { 1, 1, 1, 0.1f };
        var snapshot = new Gtk.Snapshot ();
        snapshot.push_rounded_clip (shape);
        snapshot.append_color ({ 0, 0, 0, 0.9f }, shape.bounds);
        snapshot.pop ();
        snapshot.append_border (shape, { 1, 1, 1, 1 }, { edge, edge, edge, edge });
        get_renderer ().render_texture (snapshot.free_to_node (), null);
    }

    private void try_reveal () {
        if (!mapped || session.screenshot == null || texture != null || get_surface () == null)
            return;
        texture = session.picture_of (monitor);
        area.pixel_width = texture.width;
        area.pixel_height = texture.height;
        picture.paintable = texture;
        fullscreen_on_monitor (monitor);
    }

    private void show_content () {
        overlay.opacity = 1;
        dim_fade = fade_in (area);
        dim_fade.play ();
        update_toolbar ();
    }

    private static Adw.TimedAnimation fade_in (Gtk.Widget widget) {
        return new Adw.TimedAnimation (widget, 0, 1, FADE_TIME, new Adw.PropertyAnimationTarget (widget, "opacity")) {
            easing = Adw.Easing.EASE_OUT_QUAD
        };
    }

    protected void selected_pixels (out int x, out int y, out int width, out int height) {
        double rx, ry, rw, rh;
        area.get_crop_rectangle (out rx, out ry, out rw, out rh);
        x = (int) Math.round (rx * texture.width);
        y = (int) Math.round (ry * texture.height);
        width = ((int) Math.round (rw * texture.width)).clamp (1, texture.width - x);
        height = ((int) Math.round (rh * texture.height)).clamp (1, texture.height - y);
    }

    protected async Gdk.Texture result () throws Error {
        int x, y, width, height;
        selected_pixels (out x, out y, out width, out height);
        if (composition.image == null)
            return ImageIO.crop (texture, x, y, width, height);
        drawing.finish_editing ();
        var scene = drawing.export_scene ();
        if (scene == null)
            throw new IOError.FAILED ("Nothing to export");
        return yield Renderer.get_default ().render_pixels (scene.document, 1, Graphene.Rect ().init (x, y, width, height));
    }

    private void update_toolbar () {
        if (texture == null)
            return;
        if (area.has_crop ())
            session.select (this);
        show_bars (area.has_crop () && !area.dragging);
        hint_revealer.reveal_child = session.selected == null;
        if (area.has_crop ())
            place_bars ();
    }

    protected Gdk.Rectangle selection_rect () {
        double x, y, w, h;
        area.get_crop_rectangle (out x, out y, out w, out h);
        var left = (int) (x * overlay.get_width ());
        var top = (int) (y * overlay.get_height ());
        return { left, top, (int) ((x + w) * overlay.get_width ()) - left, (int) ((y + h) * overlay.get_height ()) - top };
    }

    public async void fade_out () {
        if (overlay.opacity == 0)
            return;
        var screen = new Gtk.Picture.for_paintable (texture) { content_fit = Gtk.ContentFit.FILL, opacity = 0 };
        overlay.add_overlay (screen);
        var fade = fade_in (screen);
        Idle.add (fade_out.callback);
        yield;
        // Without animations this is emitted inside play (), before the function has paused
        fade.done.connect (() => Idle.add (fade_out.callback));
        fade.play ();
        yield;
    }

    public void clear_selection () {
        area.clear ();
    }

    public override bool close_request () {
        session.cancel ();
        return true;
    }
}
