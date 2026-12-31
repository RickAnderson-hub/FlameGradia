// GNOME only shows its permission prompt for the focused app, and a keyboard shortcut has no window.
// This window asks once, and then takes the screenshot that was requested.
public class Gd.CapturePermission : Adw.ApplicationWindow {
    private const uint HIDE_DELAY = 300;

    private bool capture;
    private MainWindow? origin;
    private Gtk.Button button;
    private Adw.StatusPage page;
    private bool done;
    private bool closed;

    public CapturePermission (App app, bool capture, MainWindow? origin = null) {
        Object (application: app, title: _("Allow Screenshots"), default_width: 440, default_height: 460, resizable: false);
        this.capture = capture;
        this.origin = origin;
    }

    construct {
        button = new Gtk.Button.with_label (_("Continue")) {
            halign = Gtk.Align.CENTER, css_classes = { "suggested-action", "pill" }
        };
        button.clicked.connect (() => ask.begin ());
        page = new Adw.StatusPage () {
            icon_name = "screenshooter-symbolic",
            title = _("Allow Screenshots"),
            description = _("FlameGradia needs your permission to capture the screen. You only have to allow this once."),
            child = button
        };
        var view = new Adw.ToolbarView () { content = page };
        view.add_top_bar (new Adw.HeaderBar () { show_title = false });
        content = view;
        default_widget = button;
        focus_widget = button;
        close_request.connect (() => {
            closed = true;
            if (!done)
                origin?.reveal ();
            return false;
        });
    }

    private async void ask () {
        button.sensitive = false;
        // Closing the window clears its application, also while the request is still open
        var app = (App) application;
        app.hold ();
        string trial;
        try {
            trial = yield new Xdp.Portal ().take_screenshot (null, Xdp.ScreenshotFlags.NONE, null);
        } catch (Error e) {
            info ("No permission to take screenshots: %s", e.message);
            app.release ();
            if (closed)
                return;
            page.description = _("The screenshot was not allowed. You can try again, or allow it for FlameGradia in the system settings.");
            button.sensitive = true;
            return;
        }

        // This image still shows this window, so it was only good for getting the permission
        var file = File.new_for_uri (trial);
        try {
            file.trash ();
        } catch (Error e) {
            // Not every folder has a trash
            try {
                file.delete ();
            } catch (Error e) {
                warning ("Could not remove the trial screenshot: %s", e.message);
            }
        }

        if (closed) {
            app.release ();
            return;
        }
        done = true;
        hide ();
        Timeout.add (HIDE_DELAY, () => {
            app.take_screenshot (capture, origin);
            app.release ();
            destroy ();
            return Source.REMOVE;
        });
    }
}
