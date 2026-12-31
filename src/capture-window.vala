// Shows the part of the capture that is on one monitor
public class Gd.CaptureWindow : Adw.ApplicationWindow {
    private const uint FADE_TIME = 200;

    private CaptureSession session;
    private Gdk.Monitor monitor;
    // The monitor inside the area of all monitors
    public Gdk.Rectangle place { get; private set; }
    public CaptureView view { get; private set; }
    public Gtk.Overlay overlay { get; default = new Gtk.Overlay () { opacity = 0 }; }

    private CaptureCover cover;
    private Adw.TimedAnimation? fade;
    private bool mapped = false;
    private bool revealed = false;
    private Gtk.Revealer hint = new Gtk.Revealer () {
        transition_type = Gtk.RevealerTransitionType.CROSSFADE, transition_duration = 200, can_target = false,
        halign = Gtk.Align.CENTER, valign = Gtk.Align.CENTER
    };

    public CaptureWindow (App app, CaptureSession session, Gdk.Monitor monitor, Gdk.Rectangle place) {
        Object (application: app, decorated: false, title: _("Take a Screenshot"), transient_for: session.anchor,
                default_width: 1, default_height: 1, width_request: 1, height_request: 1);
        this.session = session;
        this.monitor = monitor;
        this.place = place;
        add_css_class ("capture");

        view = new CaptureView (session.canvas, place);
        cover = new CaptureCover (session.canvas, place);
        hint.child = new Gtk.Label (_("Drag to select an area\nEnter copies the whole screen, Esc cancels")) {
            justify = Gtk.Justification.CENTER, css_classes = { "capture-hint", "title-2" }
        };
        overlay.child = view;
        overlay.add_overlay (hint);
        overlay.add_overlay (cover);
        content = overlay;

        var keys = new Gtk.EventControllerKey () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        keys.key_pressed.connect (on_key);
        ((Gtk.Widget) this).add_controller (keys);

        var motion = new Gtk.EventControllerMotion () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        motion.enter.connect (on_pointer);
        motion.motion.connect (on_pointer);
        overlay.add_controller (motion);

        ((Gtk.Widget) this).realize.connect (on_realize);
        session.ready.connect (try_reveal);
    }

    public bool on_key (uint key, uint code, Gdk.ModifierType state) {
        return session.tools.on_key (this, key, code, state);
    }

    private void on_pointer (Gtk.EventControllerMotion controller, double x, double y) {
        // A drag stays with the window that it started in
        if (!(Gdk.ModifierType.BUTTON1_MASK in controller.get_current_event_state ()))
            session.point_at (this);
    }

    private void on_realize () {
        get_surface ().layout.connect ((width, height) => {
            if (width > 1 && revealed && overlay.opacity == 0)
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
        if (!mapped || session.screenshot == null || revealed || get_surface () == null)
            return;
        revealed = true;
        fullscreen_on_monitor (monitor);
    }

    private void show_content () {
        overlay.opacity = 1;
        hint.reveal_child = session.selected == null;
        fade = fade_cover (0);
        fade.play ();
    }

    public void hide_hint () {
        hint.reveal_child = false;
    }

    private Adw.TimedAnimation fade_cover (double opacity) {
        return new Adw.TimedAnimation (cover, cover.opacity, opacity, FADE_TIME, new Adw.PropertyAnimationTarget (cover, "opacity")) {
            easing = Adw.Easing.EASE_OUT_QUAD
        };
    }

    public async void fade_out () {
        if (overlay.opacity == 0)
            return;
        // The tools were added later, and have to be covered too
        overlay.remove_overlay (cover);
        overlay.add_overlay (cover);
        Idle.add (fade_out.callback);
        yield;
        fade?.pause ();
        fade = fade_cover (1);
        // Without animations this is emitted inside play (), before the function has paused
        fade.done.connect (() => Idle.add (fade_out.callback));
        fade.play ();
        yield;
    }

    public override bool close_request () {
        session.cancel ();
        return true;
    }
}
