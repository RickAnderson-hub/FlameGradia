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
}

int main (string[] args) {
    Test.init (ref args);
    // One failed check should not hide the others
    Test.set_nonfatal_assertions ();
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR);
    Log.set_default_handler (Gd.Tests.on_log);
    Environment.set_prgname ("flamegradia");

    Gd.Tests.add_logic_tests ();
    return Test.run ();
}
