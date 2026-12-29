// Puts the background, padding and other frame settings around an already flattened selection.
// Anything drawn outside the selection is gone by then, so it cannot spill onto the background.
public class Gd.CaptureFrame : Object {
    private Composition source;
    private Composition framed = new Composition ();
    private Scene scene = new Scene ();
    private ScreenshotAction screenshot = new ScreenshotAction ();
    private bool busy;
    private uint serial;

    public CaptureFrame (Composition source) {
        this.source = source;
    }

    public bool needed {
        get { return source.frame_enabled || source.auto_balance; }
    }

    public async Gdk.Texture render (Gdk.Texture content, int max_size = 0) throws Error {
        // The preview and the export share the scene, so they take turns
        while (busy) {
            Timeout.add (10, render.callback);
            yield;
        }
        busy = true;
        try {
            var image = yield LoadedImage.from_texture (content, ImageOrigin.GENERATED);
            framed.background = source.background;
            framed.padding = source.padding;
            framed.corner_radius = source.corner_radius;
            framed.aspect_ratio = source.aspect_ratio;
            framed.shadow_strength = source.shadow_strength;
            framed.auto_balance = source.auto_balance;
            framed.frame_enabled = source.frame_enabled;
            framed.frame_progress = source.frame_enabled ? 1 : 0;
            framed.load (image);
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
