// Puts the background, padding and other frame settings around an already flattened selection.
// Anything drawn outside the selection is gone by then, so it cannot spill onto the background.
public class Gd.CaptureFrame : Object {
    private Composition framed = new Composition ();
    private Scene scene = new Scene ();
    private ScreenshotAction screenshot = new ScreenshotAction ();
    private weak BackgroundSelector selector;
    private bool loading;
    private bool busy;
    private uint serial;

    public signal void changed ();

    public CaptureFrame (BackgroundSelector selector) {
        var settings = Settings.get_default ();
        settings.bind ("image-padding", framed, "padding", SettingsBindFlags.GET);
        settings.bind ("image-corner-radius", framed, "corner-radius", SettingsBindFlags.GET);
        settings.bind ("image-shadow-strength", framed, "shadow-strength", SettingsBindFlags.GET);
        settings.bind ("image-auto-balance", framed, "auto-balance", SettingsBindFlags.GET);
        settings.bind ("image-aspect-ratio", framed, "aspect-ratio", SettingsBindFlags.GET);
        selector.bind_property ("current-background", framed, "background", BindingFlags.SYNC_CREATE);
        framed.notify["frame-enabled"].connect (() => framed.frame_progress = framed.frame_enabled ? 1 : 0);
        this.selector = selector;
        selector.notify["current-mode"].connect (update_enabled);
        update_enabled ();
        framed.changed.connect (on_changed);
        framed.notify.connect (on_changed);
    }

    private void update_enabled () {
        framed.frame_enabled = selector.current_mode != "none";
    }

    private void on_changed () {
        if (!loading)
            changed ();
    }

    public bool needed {
        get { return framed.frame_enabled || framed.auto_balance; }
    }

    public async Gdk.Texture render (Gdk.Texture content, int max_size = 0) throws Error {
        // The background image is read on a thread, and the frame would be left empty until then
        var selector = this.selector;
        while (selector.current_mode == "image" && selector.image.loading) {
            Timeout.add (10, render.callback);
            yield;
        }
        // The preview and the export share the scene, so they take turns
        while (busy) {
            Timeout.add (10, render.callback);
            yield;
        }
        busy = true;
        try {
            var image = yield LoadedImage.from_texture (content, ImageOrigin.GENERATED);
            loading = true;
            framed.load (image);
            loading = false;
            screenshot.reset ("%u".printf (serial++), (float) (image.texture.width / image.unit_scale),
                              (float) (image.texture.height / image.unit_scale));
            scene.update (framed, new Gee.ArrayList<DrawingAction> (), screenshot);

            double scale;
            Graphene.Rect region;
            ExportManager.fit_resolution (framed, scene, out scale, out region);
            if (max_size > 0)
                scale = double.min (scale, max_size / (double) float.max (scene.document.width, scene.document.height));
            return yield Renderer.get_default ().render_pixels (scene.document, scale, region);
        } finally {
            busy = false;
        }
    }
}
