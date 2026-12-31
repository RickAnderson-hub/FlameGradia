// These run with GTK's own file dialogs, see run-headless.py
namespace Gd.Tests {
    private void cancel_file_dialog () {
        Gtk.Window? dialog = null;
        wait_until (() => {
            foreach (var window in Gtk.Window.list_toplevels ())
                if (window is Gtk.FileChooser && window.get_mapped ())
                    dialog = (Gtk.Window) window;
            return dialog != null;
        });
        assert_nonnull (dialog);
        dialog?.close ();
        settle (200);
    }

    private void test_cancelled_dialogs () {
        var editor = new Editor (plain (400, 300));
        editor.window.show_close_confirmation = true;
        var image = editor.window.image;
        foreach (var action in new string[] { "save", "open", "add-image" }) {
            editor.run (action);
            cancel_file_dialog ();
        }
        // Nothing was saved, so closing still has to ask
        assert_true (editor.window.show_close_confirmation);
        assert_true (editor.window.image == image);
        assert_cmpint (editor.drawing.actions.size, CompareOperator.EQ, 0);
        editor.close ();
    }

    private void test_cancelled_background () {
        var editor = new Editor (plain (400, 300));
        var selector = editor.window.sidebar.background_selector;
        selector.current_mode = "image";
        assert_true (wait_until (() => selector.image.texture != null));
        var before = selector.image.texture;
        need (selector, typeof (Adw.ButtonRow)).activate ();
        cancel_file_dialog ();
        assert_true (selector.image.texture == before);
        editor.close ();
    }

    private void test_cancelled_capture_dialogs () {
        var capture = new Capture ();
        capture.input.drag (200, 200, 600, 500);
        capture.key (Gdk.Key.s, Gdk.ModifierType.CONTROL_MASK);
        cancel_file_dialog ();
        // The overlay is still there and works
        assert_true (capture.is_open);
        assert_true (exists (capture.file));
        ((Gtk.Widget) capture.window).activate_action ("win.add-image", null);
        cancel_file_dialog ();
        capture.key (Gdk.Key.c, Gdk.ModifierType.CONTROL_MASK);
        assert_true (capture.closes ());
        assert_cmpint (clipboard_image ().width, CompareOperator.EQ, 400);
    }

    public void add_cancel_tests () {
        add ("/cancel/editor", test_cancelled_dialogs);
        add ("/cancel/background", test_cancelled_background);
        add ("/cancel/capture", test_cancelled_capture_dialogs);
    }
}
