public class Gd.CaptureButtons : Gtk.Widget {
    private const int SIZE = 40;
    private const int GAP = SIZE / 4;

    private Gtk.Button[] buttons = {};
    private HashTable<string, Gtk.Button> tools = new HashTable<string, Gtk.Button> (str_hash, str_equal);
    private Graphene.Rect target = Graphene.Rect.zero ();

    construct {
        hexpand = vexpand = true;
        add_tool ("select", "set-drawing-mode-select", "pointer-primary-click-symbolic", _("Select"), "S");
        add_tool ("pen", "set-drawing-mode-pen", "edit-symbolic", _("Pen"), "P");
        add_tool ("line", "draw-line", "draw-line-symbolic", _("Line"), "D");
        add_tool ("arrow", "draw-arrow", "arrow1-top-right-symbolic", _("Arrow"), "A");
        add_tool ("square", "set-drawing-mode-square", "box-small-outline-symbolic", _("Rectangle"), "R");
        add_tool ("circle", "set-drawing-mode-circle", "circle-outline-thick-symbolic", _("Oval"), "C");
        add_tool ("highlighter", "set-drawing-mode-highlighter", "marker-symbolic", _("Smart Highlighter"), "M");
        add_tool ("text", "set-drawing-mode-text", "text-insert2-symbolic", _("Text"), "T");
        add_tool ("number", "set-drawing-mode-number", "one-circle-symbolic", _("Number"), "N");
        add_tool ("censor", "set-drawing-mode-censor", "checkerboard-big-symbolic", _("Censor"), "B");
        add_tool ("spotlight", "set-drawing-mode-spotlight", "display-brightness-symbolic", _("Spotlight"), "F");
        add_button ("undo", "gradia-undo-symbolic", _("Undo"), "Ctrl+Z");
        add_button ("redo", "gradia-redo-symbolic", _("Redo"), "Ctrl+Shift+Z");
        if (OCR.is_available ())
            add_button ("ocr", "scanner-symbolic", _("Text Extraction"), null);
        add_button ("command", "share-symbolic", _("Share Image"), "Ctrl+M");
        add_button ("save", "document-save-symbolic", _("Save File"), "Ctrl+S");
        add_button ("copy", "edit-copy-symbolic", _("Copy to Clipboard"), "Ctrl+C");
        add_button ("capture-to-editor", "image-alt-symbolic", _("Continue in the Editor"), "Ctrl+O");
        add_button ("quit", "gradia-close-symbolic", _("Cancel"), "Esc");
    }

    public override void dispose () {
        foreach (var button in buttons)
            button.unparent ();
        buttons = {};
        base.dispose ();
    }

    private Gtk.Button add_button (string action, string icon, string label, string? key) {
        var button = new Gtk.Button.from_icon_name (icon) {
            action_name = "capture." + action,
            tooltip_text = key != null ? "%s (%s)".printf (label, key) : label,
            focusable = false,
            focus_on_click = false,
            css_classes = { "capture-button" }
        };
        button.set_parent (this);
        buttons += button;
        return button;
    }

    private void add_tool (string id, string action, string icon, string label, string key) {
        tools[id] = add_button (action, icon, label, key);
    }

    public void set_active_tool (ToolOption option) {
        var id = option.mode.to_name ().down ();
        if (option.mode == DrawingMode.ARROW && option.line_style == LineStyle.LINE)
            id = "line";
        tools.foreach ((name, button) => {
            if (name == id)
                button.add_css_class ("active");
            else
                button.remove_css_class ("active");
        });
    }

    public void surround (Graphene.Rect selection) {
        target = selection;
        queue_allocate ();
    }

    // Only the buttons take clicks, not the space between them
    public override bool contains (double x, double y) {
        return false;
    }

    public override void measure (Gtk.Orientation orientation, int for_size, out int minimum, out int natural,
                                  out int minimum_baseline, out int natural_baseline) {
        minimum = natural = 0;
        minimum_baseline = natural_baseline = -1;
        foreach (var button in buttons)
            button.measure (orientation, -1, null, null, null, null);
    }

    private CaptureLayout.Spot[] spots (int width, int height) {
        CaptureLayout.Box selection = {
            (int) Math.round (target.get_x ()), (int) Math.round (target.get_y ()),
            (int) Math.round (target.get_width ()), (int) Math.round (target.get_height ())
        };
        return CaptureLayout.place (selection, { 0, 0, width, height }, buttons.length, SIZE, GAP);
    }

    public bool covers (Graphene.Rect area, int width, int height) {
        foreach (var spot in spots (width, height))
            if (area.intersection (Graphene.Rect ().init (spot.x, spot.y, SIZE, SIZE), null))
                return true;
        return false;
    }

    public override void size_allocate (int width, int height, int baseline) {
        var places = spots (width, height);
        for (var i = 0; i < buttons.length; i++)
            buttons[i].allocate (SIZE, SIZE, -1, new Gsk.Transform ().translate ({ places[i].x, places[i].y }));
    }
}
