namespace Gd.Tests {
    // The size of the monitor in tests/meson.build
    private const int SCREEN_WIDTH = 1280;
    private const int SCREEN_HEIGHT = 800;

    private void set_animations (bool enabled) {
        Gtk.Settings.get_default ().gtk_enable_animations = enabled;
    }

    // An editor that fills the screen, so that its coordinates are those of the pointer
    private class Editor {
        public MainWindow window;
        public Input input = Input.get_default ();

        public DrawingOverlay drawing {
            get { return window.drawing_overlay; }
        }

        public Editor (Gdk.Texture? texture = null, string name = "picture.png") {
            if (texture != null)
                Settings.get_default ().background_mode = "none";
            window = new MainWindow (the_app (), texture != null ? save_image (name, texture) : null);
            window.fullscreen ();
            window.present ();
            assert_true (wait_until (() => window.is_active && window.get_width () == SCREEN_WIDTH));
            if (texture != null)
                assert_true (wait_until (() => window.image_ready));
            input.wait_for_window (window);
            settle (150);
        }

        public void close () {
            Settings.get_default ().exit_method = "none";
            window.close ();
            settle (20);
        }

        public void run (string action, Variant? param = null) {
            var found = (SimpleAction?) window.lookup_action (action);
            if (found == null)
                error ("No action %s", action);
            assert_true (found.enabled);
            found.activate (param);
            settle ();
        }

        public bool enabled (string action) {
            return window.lookup_action (action).enabled;
        }

        // From pixels of the picture to the screen, for pictures without a background
        public Graphene.Point place (double x, double y) {
            var picture = window.image_bin.picture;
            var b = PictureGeometry.picture_display_bounds (picture, window);
            var inside = Graphene.Point () {
                x = (float) (b.get_x () + x * b.get_width () / window.composition.output_width),
                y = (float) (b.get_y () + y * b.get_height () / window.composition.output_height)
            };
            Graphene.Point p;
            assert_true (picture.compute_point (window, inside, out p));
            return p;
        }

        public void click (double x, double y) {
            var p = place (x, y);
            input.click (p.x, p.y);
        }

        public void move (double x, double y) {
            var p = place (x, y);
            input.move (p.x, p.y);
        }

        public void drag (double x0, double y0, double x1, double y1) {
            var from = place (x0, y0);
            var to = place (x1, y1);
            input.drag (from.x, from.y, to.x, to.y);
        }

        public Gdk.Texture? render (bool annotations = true) {
            Gdk.Texture? texture = null;
            var done = false;
            window.export_manager.render.begin (annotations, (obj, res) => {
                try {
                    texture = window.export_manager.render.end (res);
                } catch (Error e) {
                    Test.fail ();
                }
                done = true;
            });
            wait_until (() => done);
            return texture;
        }

        public bool says (string message) {
            return wait_until (() => find (window, typeof (Gtk.Label), (w) => message in ((Gtk.Label) w).label) != null, 3000);
        }

        // Messages are shown one after another, so an old one would hold back the next
        public void dismiss_messages () {
            ((Adw.ToastOverlay) need (window, typeof (Adw.ToastOverlay))).dismiss_all ();
            settle (300);
        }
    }

    private Adw.Dialog dialog_of (Gtk.Window window) {
        Adw.Dialog? dialog = null;
        wait_until (() => (dialog = ((Adw.ApplicationWindow) window).visible_dialog) != null);
        if (dialog == null)
            error ("No dialog was opened");
        settle ();
        return dialog;
    }

    private void close_dialog (Adw.Dialog dialog) {
        dialog.close ();
        settle (400);
    }

    private void answer (Gtk.Window window, string label) {
        click_button (dialog_of (window), label);
        settle (300);
    }

    public void add_gui_tests () {
        set_animations (false);
        // Cancelling only works with GTK's own dialogs, everything else needs those of the portal
        if (Environment.get_variable ("GDK_DEBUG") == null) {
            add_cancel_tests ();
            return;
        }
        add_editor_tests ();
        add_export_tests ();
        add_background_tests ();
        add_dialog_tests ();
        add_capture_tests ();
    }
}
