private class Gd.ScreenshotRequest : Object {
    private Xdp.Portal portal = new Xdp.Portal ();
    private AsyncResult? result;
    private SourceFunc? resume;

    construct {
        portal.take_screenshot.begin (null, Xdp.ScreenshotFlags.NONE, null, (obj, res) => {
            result = res;
            if (resume != null)
                resume ();
        });
    }

    public async string? finish () throws Error {
        if (result == null) {
            resume = finish.callback;
            yield;
        }
        return portal.take_screenshot.end (result);
    }
}

public class Gd.CaptureSession : Object {
    private const uint HIDE_DELAY = 100;
    private const uint CAPTURE_MARGIN = 150;

    private static bool active = false;
    private static ScreenshotRequest? early = null;
    private static MainWindow? hidden_origin = null;

    public File? file { get; private set; }
    public Gdk.Texture? screenshot { get; private set; }
    public Gtk.Window anchor { get; private set; }
    public CaptureCanvas canvas { get; private set; }
    public CaptureTools tools { get; private set; }
    // The window with the tools, once there is an area
    public CaptureWindow? selected { get; private set; }
    public bool busy { get; set; default = false; }
    // Hidden while the screenshot is taken, and shown again afterwards
    public MainWindow? origin { get; set; }

    private GenericArray<CaptureWindow> windows = new GenericArray<CaptureWindow> ();
    private Gdk.Rectangle bounds;
    private CaptureWindow? pointed;
    private bool dismissed = false;
    private bool presented = false;

    public signal void ready ();

    public static void request_early () {
        early = new ScreenshotRequest ();
    }

    public static void capture (App app, int delay, MainWindow? origin = null) {
        if (active) {
            if (origin != hidden_origin)
                origin?.reveal ();
            return;
        }
        active = true;
        hidden_origin = origin;
        app.hold ();
        var session = new CaptureSession () { origin = origin };
        Timeout.add (int.max (delay, 0), () => {
            session.request.begin (app);
            return Source.REMOVE;
        });
    }

    private async void request (App app) {
        var pending = early ?? new ScreenshotRequest ();
        early = null;
        create_windows (app);
        Timeout.add (CAPTURE_MARGIN, () => {
            present ();
            return Source.REMOVE;
        });
        string? path = null;
        try {
            var uri = yield pending.finish ();
            path = uri != null ? File.new_for_uri (uri).get_path () : null;
        } catch (IOError.FAILED e) {
            // Cancelling is reported separately, so this is a missing permission
            new CapturePermission (app, true, origin).present ();
            origin = null;
        } catch (Error e) {
            warning ("Screenshot failed: %s", e.message);
        }
        if (path != null)
            present ();
        if (path != null && dismissed)
            delete_file (File.new_for_path (path));
        else if (path == null || !load (File.new_for_path (path)))
            abort ();
        app.release ();
    }

    private bool load (File file) {
        try {
            screenshot = Gdk.Texture.from_file (file);
            canvas.show_screenshot (screenshot);
            this.file = file;
            ready ();
            return true;
        } catch (Error e) {
            warning ("Failed to load screenshot: %s", e.message);
            return false;
        }
    }

    private void abort () {
        dismissed = true;
        hide ();
    }

    private void create_windows (App app) {
        anchor = new Gtk.Window () {
            application = app, decorated = false, title = _("Take a Screenshot"), default_width = 1, default_height = 1
        };
        anchor.add_css_class ("capture");
        anchor.notify["is-active"].connect (() => {
            if (anchor.is_active && !busy)
                (selected ?? windows[0]).present ();
        });

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((key, code, state) => windows.length > 0 && (selected ?? windows[0]).on_key (key, code, state));
        ((Gtk.Widget) anchor).add_controller (keys);

        var monitors = Gdk.Display.get_default ().get_monitors ();
        for (var i = 0; i < monitors.get_n_items (); i++) {
            var monitor = (Gdk.Monitor) monitors.get_item (i);
            if (i == 0)
                bounds = monitor.geometry;
            else
                bounds.union (monitor.geometry, out bounds);
        }
        canvas = new CaptureCanvas (bounds.width, bounds.height);
        tools = new CaptureTools (this);
        for (var i = 0; i < monitors.get_n_items (); i++) {
            var monitor = (Gdk.Monitor) monitors.get_item (i);
            var g = monitor.geometry;
            var window = new CaptureWindow (app, this, monitor, { g.x - bounds.x, g.y - bounds.y, g.width, g.height });
            tools.add_actions_to (window);
            windows.add (window);
        }
        point_at (windows[0]);
    }

    private void present () {
        if (dismissed || presented)
            return;
        presented = true;
        anchor.present ();
        windows.foreach ((window) => window.present ());
    }

    // The pixels of the screenshot that are on the monitor of a window
    public Gdk.Rectangle pixels_of (CaptureWindow window) {
        var p = window.place;
        var sx = (double) screenshot.width / bounds.width;
        var sy = (double) screenshot.height / bounds.height;
        // Rounding can put the end of a monitor just outside the screenshot
        var x = ((int) Math.round (p.x * sx)).clamp (0, screenshot.width - 1);
        var y = ((int) Math.round (p.y * sy)).clamp (0, screenshot.height - 1);
        return { x, y, ((int) Math.round (p.width * sx)).clamp (1, screenshot.width - x),
                 ((int) Math.round (p.height * sy)).clamp (1, screenshot.height - y) };
    }

    // The window with the largest part of an area, or the current one when none has more
    public CaptureWindow window_of (Gdk.Rectangle area) {
        var best = tools.window;
        windows.foreach ((window) => {
            if (shared_size (window.place, area) > shared_size (best.place, area))
                best = window;
        });
        return best;
    }

    private static int64 shared_size (Gdk.Rectangle a, Gdk.Rectangle b) {
        Gdk.Rectangle shared;
        return a.intersect (b, out shared) ? (int64) shared.width * shared.height : 0;
    }

    // Puts the canvas under the pointer, and the tools too until there is an area to put them next to
    public void point_at (CaptureWindow window) {
        pointed = window;
        if (!window.view.has_canvas && !tools.needs_canvas_in_place)
            window.view.take_canvas ();
        if (selected == null)
            tools.move_to (window);
    }

    // Catches up with the pointer when it went to another monitor in the meantime
    public void follow_pointer () {
        Idle.add (() => {
            if (pointed != null)
                point_at (pointed);
            return Source.REMOVE;
        });
    }

    public void select (CaptureWindow window) {
        if (selected == window)
            return;
        selected = window;
        tools.move_to (window);
        windows.foreach ((other) => other.hide_hint ());
    }

    public void cancel () {
        if (busy)
            return;
        busy = true;
        if (file != null)
            delete_file (file);
        dismiss ();
    }

    public static void delete_file (File file) {
        try {
            file.delete ();
        } catch (Error e) {
            warning ("Failed to delete the screenshot: %s", e.message);
        }
    }

    public void dismiss () {
        dismissed = true;
        var fading = windows.length;
        windows.foreach ((window) => window.fade_out.begin (() => {
            if (--fading == 0)
                hide ();
        }));
    }

    private void hide () {
        anchor.minimize ();
        Timeout.add (HIDE_DELAY, () => {
            tools.close ();
            windows.foreach ((window) => {
                window.destroy ();
                // The handlers inside refer back to the window, which would keep its image in memory
                ((Object) window).dispose ();
            });
            windows.length = 0;
            selected = pointed = null;
            if (canvas.get_parent () != null)
                canvas.unparent ();
            ((Object) canvas).dispose ();
            anchor.destroy ();
            active = false;
            hidden_origin = null;
            origin?.reveal ();
            return Source.REMOVE;
        });
    }
}
