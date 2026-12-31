// Belongs to main.vala, which has its own main () and is tested by running the real program
DBusConnection? register_with_portal () {
    return null;
}

namespace Gd.Tests {
    public delegate void TestFunc ();
    public delegate bool Condition ();
    public delegate bool WidgetFilter (Gtk.Widget widget);

    private string[] problems;
    private Gd.App? app;

    // Warnings of the app itself make a test fail, unless the test says that it expects them
    private void on_log (string? domain, LogLevelFlags level, string message) {
        var severity = level & LogLevelFlags.LEVEL_MASK;
        if (severity <= LogLevelFlags.LEVEL_CRITICAL || (domain == null && severity == LogLevelFlags.LEVEL_WARNING))
            problems += message;
        else if (severity <= LogLevelFlags.LEVEL_WARNING)
            stderr.printf ("# %s: %s\n", domain ?? "app", message);
    }

    private class Case {
        public TestFunc func;

        public void run () {
            problems = {};
            reset_settings ();
            func ();
            foreach (var problem in problems) {
                stderr.printf ("# Unexpected: %s\n", problem);
                Test.fail ();
            }
        }
    }

    private Case[] cases;

    public void add (string path, owned TestFunc func) {
        var item = new Case () { func = (owned) func };
        cases += item;
        Test.add_data_func (path, item.run);
    }

    public void expect_warning (string part) {
        string[] others = {};
        var found = false;
        foreach (var problem in problems) {
            if (!found && part in problem)
                found = true;
            else
                others += problem;
        }
        problems = others;
        if (!found) {
            stderr.printf ("# Missing warning: %s\n", part);
            Test.fail ();
        }
    }

    public void reset_settings () {
        var gsettings = Settings.get_default ().gsettings;
        foreach (var key in gsettings.settings_schema.list_keys ())
            gsettings.reset (key);
    }

    public void settle (uint ms = 50) {
        var done = false;
        Timeout.add (ms, () => {
            done = true;
            return Source.REMOVE;
        });
        while (!done)
            MainContext.default ().iteration (true);
    }

    public bool wait_until (Condition condition, uint timeout = 8000) {
        var end = get_monotonic_time () + timeout * 1000;
        while (!condition ()) {
            if (get_monotonic_time () > end)
                return false;
            settle (10);
        }
        return true;
    }

    public Gd.App the_app () {
        if (app == null) {
            app = new Gd.App ();
            try {
                app.register ();
            } catch (Error e) {
                error ("Could not register the app: %s", e.message);
            }
            Application.set_default (app);
            app.hold ();
        }
        return app;
    }

    // Test images

    public Gdk.Texture texture_of (int width, int height, owned PixelFunc color) {
        var data = new uint8[width * height * 4];
        for (var y = 0; y < height; y++) {
            for (var x = 0; x < width; x++) {
                var c = color (x, y);
                var i = (y * width + x) * 4;
                data[i] = (uint8) (c >> 24);
                data[i + 1] = (uint8) (c >> 16);
                data[i + 2] = (uint8) (c >> 8);
                data[i + 3] = (uint8) c;
            }
        }
        return new Gdk.MemoryTexture (width, height, Gdk.MemoryFormat.R8G8B8A8, new Bytes (data), width * 4);
    }

    // The color as 0xRRGGBBAA
    public delegate uint32 PixelFunc (int x, int y);

    public const uint32 WHITE = 0xffffffffu;
    public const uint32 BLACK = 0x000000ffu;
    public const uint32 RED = 0xff0000ffu;
    public const uint32 GREEN = 0x00ff00ffu;
    public const uint32 BLUE = 0x0000ffffu;

    public Gdk.Texture plain (int width, int height, uint32 color = WHITE) {
        return texture_of (width, height, (x, y) => color);
    }

    public uint32 pixel (Gdk.Texture texture, int x, int y) {
        var pixels = new PixelBuffer (texture);
        unowned uint8[] data = pixels.bytes.get_data ();
        var i = y * pixels.stride + x * 4;
        return (uint32) data[i] << 24 | (uint32) data[i + 1] << 16 | (uint32) data[i + 2] << 8 | data[i + 3];
    }

    // Allows for rounding in the graphics driver
    public bool similar (uint32 a, uint32 b, int tolerance = 4) {
        for (var shift = 0; shift < 32; shift += 8)
            if (((int) (a >> shift & 0xff) - (int) (b >> shift & 0xff)).abs () > tolerance)
                return false;
        return true;
    }

    public string home_path (string name) {
        return Path.build_filename (Environment.get_home_dir (), name);
    }

    public string save_image (string name, Gdk.Texture texture) {
        var path = home_path (name);
        try {
            ImageIO.save_png (texture, path);
        } catch (Error e) {
            error ("Could not save a test image: %s", e.message);
        }
        return path;
    }

    public Gdk.Texture? load_image (string path) {
        try {
            return ImageIO.load (File.new_for_path (path));
        } catch (Error e) {
            return null;
        }
    }

    public bool exists (string path) {
        return FileUtils.test (path, FileTest.EXISTS);
    }

    // Widgets

    public Gtk.Widget? find (Gtk.Widget root, Type type, WidgetFilter? filter = null) {
        if (root.get_type ().is_a (type) && (filter == null || filter (root)))
            return root;
        for (var child = root.get_first_child (); child != null; child = child.get_next_sibling ()) {
            var found = find (child, type, filter);
            if (found != null)
                return found;
        }
        return null;
    }

    public Gtk.Widget need (Gtk.Widget root, Type type, WidgetFilter? filter = null) {
        var found = find (root, type, filter);
        if (found == null)
            error ("No matching %s", type.name ());
        return found;
    }

    public Gtk.Button button_named (Gtk.Widget root, string text) {
        return (Gtk.Button) need (root, typeof (Gtk.Button), (w) => {
            var button = (Gtk.Button) w;
            return button.label == text || button.icon_name == text || button.tooltip_text == text;
        });
    }

    public void click_button (Gtk.Widget root, string text) {
        button_named (root, text).clicked ();
        settle ();
    }

    public void answer_alert (Gtk.Window window, string response) {
        Adw.AlertDialog? dialog = null;
        wait_until (() => (dialog = (window as Adw.ApplicationWindow)?.visible_dialog as Adw.AlertDialog) != null);
        assert_nonnull (dialog);
        if (dialog != null) {
            dialog.response (response);
            dialog.force_close ();
        }
        settle ();
    }

    // Chooses what the fake portal answers next
    namespace Portal {
        private Variant? call (string method, Variant? args) {
            try {
                return Bus.get_sync (BusType.SESSION).call_sync ("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
                                                                 "org.flamegradia.Test", method, args, null, DBusCallFlags.NONE, 5000);
            } catch (Error e) {
                error ("The fake portal does not answer: %s", e.message);
            }
        }

        public void set (string key, string value) {
            call ("Set", new Variant ("(ss)", key, value));
        }

        // Everything that was asked since the last time
        public string calls () {
            return string.joinv ("\n", call ("Calls", null).get_child_value (0).get_strv ());
        }

        public void activate (string shortcut) {
            call ("Activate", new Variant ("(s)", shortcut));
        }
    }

    // Moves the pointer and presses keys through the compositor, so that widgets get real events
    public class Input {
        private const string NAME = "org.gnome.Mutter.RemoteDesktop";
        private const uint STEP = 25;
        private static Input? instance;

        private DBusConnection bus;
        private string session;
        private double x;
        private double y;

        public static Input get_default () {
            if (instance == null)
                instance = new Input ();
            return instance;
        }

        private Input () {
            try {
                bus = Bus.get_sync (BusType.SESSION);
                bus.call_sync (NAME, "/org/gnome/Mutter/RemoteDesktop", NAME, "CreateSession", null, null, DBusCallFlags.NONE, 5000)
                    .get ("(o)", out session);
            } catch (Error e) {
                error ("Could not control the compositor: %s", e.message);
            }
            send ("Start", null);
            send ("NotifyPointerMotionRelative", new Variant ("(dd)", -100000.0, -100000.0));
            // The compositor only has a keyboard to focus after its first key
            tap (Gdk.Key.Shift_L);
        }

        private void send (string method, Variant? args) {
            try {
                bus.call_sync (NAME, session, NAME + ".Session", method, args, null, DBusCallFlags.NONE, 5000);
            } catch (Error e) {
                error ("%s failed: %s", method, e.message);
            }
        }

        public void move (double to_x, double to_y) {
            send ("NotifyPointerMotionRelative", new Variant ("(dd)", to_x - x, to_y - y));
            x = to_x;
            y = to_y;
            settle (STEP);
        }

        // Mutter zooms a new window in, and until that is done the pointer is not where the window thinks it is
        public void wait_for_window (Gtk.Window window) {
            // Not the middle, because that stays in place while the window grows
            var motion = new Gtk.EventControllerMotion () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
            double seen_x = -1, seen_y = -1;
            motion.motion.connect ((at_x, at_y) => {
                seen_x = at_x;
                seen_y = at_y;
            });
            ((Gtk.Widget) window).add_controller (motion);
            var step = 0;
            assert_true (wait_until (() => {
                step = 1 - step;
                move (100 + step, 100);
                return (seen_x - x).abs () < 0.05 && (seen_y - y).abs () < 0.05;
            }));
            ((Gtk.Widget) window).remove_controller (motion);
        }

        public void press (int button = 0x110) {
            send ("NotifyPointerButton", new Variant ("(ib)", button, true));
            settle (STEP);
        }

        public void release (int button = 0x110) {
            send ("NotifyPointerButton", new Variant ("(ib)", button, false));
            settle (STEP);
        }

        public void click (double at_x, double at_y, int button = 0x110) {
            move (at_x, at_y);
            press (button);
            release (button);
        }

        public void drag (double x0, double y0, double x1, double y1, int button = 0x110) {
            move (x0, y0);
            press (button);
            for (var i = 1; i <= 4; i++)
                move (x0 + (x1 - x0) * i / 4, y0 + (y1 - y0) * i / 4);
            // Snapping to other pictures only happens while the pointer is slow
            settle (STEP);
            release (button);
        }

        public void scroll (int steps, bool horizontal = false) {
            send ("NotifyPointerAxisDiscrete", new Variant ("(ui)", horizontal ? 1 : 0, steps));
            settle (STEP);
        }

        public void hold (uint key) {
            send ("NotifyKeyboardKeysym", new Variant ("(ub)", key, true));
            settle (STEP);
        }

        public void let_go (uint key) {
            send ("NotifyKeyboardKeysym", new Variant ("(ub)", key, false));
            settle (STEP);
        }

        public void tap (uint key, uint modifier = 0) {
            if (modifier != 0)
                hold (modifier);
            hold (key);
            let_go (key);
            if (modifier != 0)
                let_go (modifier);
        }

        public void type (string text) {
            for (var i = 0; i < text.length; i++)
                tap (text[i]);
        }

        // Only for windows that fill the first monitor
        public static Graphene.Point place_of (Gtk.Widget widget, double fx = 0.5, double fy = 0.5) {
            Graphene.Point p;
            var inside = Graphene.Point () { x = (float) (widget.get_width () * fx), y = (float) (widget.get_height () * fy) };
            if (!widget.compute_point ((Gtk.Widget) widget.get_native (), inside, out p))
                error ("The widget is not on the screen");
            return p;
        }

        public void click_widget (Gtk.Widget widget, double fx = 0.5, double fy = 0.5, int button = 0x110) {
            var p = place_of (widget, fx, fy);
            click (p.x, p.y, button);
        }

        public void drag_widget (Gtk.Widget widget, double fx0, double fy0, double fx1, double fy1, int button = 0x110) {
            var from = place_of (widget, fx0, fy0);
            var to = place_of (widget, fx1, fy1);
            drag (from.x, from.y, to.x, to.y, button);
        }
    }
}

int main (string[] args) {
    Test.init (ref args);
    // One failed check should not hide the others
    Test.set_nonfatal_assertions ();
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR);
    Log.set_default_handler (Gd.Tests.on_log);
    Environment.set_prgname ("flamegradia");

    Gd.Tests.add_logic_tests ();
    // The other tests need a display
    if (Environment.get_variable ("WAYLAND_DISPLAY") != null && Gtk.init_check ()) {
        Adw.init ();
        Gd.Tests.add_gui_tests ();
    }
    return Test.run ();
}
