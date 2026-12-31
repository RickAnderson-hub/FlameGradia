public class Gd.ColorWheel : Gtk.Popover {
    private const int DIAMETER = 176;
    private const int SWATCH = 32;
    private const int MARGIN = 6;

    public signal void picked (Gdk.RGBA color);

    construct {
        has_arrow = false;
        position = Gtk.PositionType.BOTTOM;
        add_css_class ("color-wheel");

        NamedColor[] colors = {
            { { 1, 0, 0, 1 }, _("Red") },
            { { 1, 0.5f, 0, 1 }, _("Orange") },
            { { 1, 1, 0, 1 }, _("Yellow") },
            { { 0, 0.8f, 0, 1 }, _("Green") },
            { { 0, 0.8f, 0.8f, 1 }, _("Cyan") },
            { { 0, 0.35f, 1, 1 }, _("Blue") },
            { { 0.55f, 0, 0.8f, 1 }, _("Purple") },
            { { 1, 0, 0.8f, 1 }, _("Pink") },
            { { 0, 0, 0, 1 }, _("Black") },
            { { 1, 1, 1, 1 }, _("White") }
        };

        var ring = new Gtk.Fixed ();
        ring.set_size_request (DIAMETER, DIAMETER);
        ring.margin_top = ring.margin_bottom = ring.margin_start = ring.margin_end = MARGIN;
        var radius = (DIAMETER - SWATCH) / 2.0;
        for (var i = 0; i < colors.length; i++) {
            var color = colors[i].color;
            var button = new ColorSwatchButton (color, colors[i].name, SWATCH);
            button.margin_top = button.margin_bottom = button.margin_start = button.margin_end = 0;
            button.clicked.connect ((source) => choose (((ColorSwatchButton) source).color));
            var angle = 2 * Math.PI * i / colors.length - Math.PI / 2;
            ring.put (button, radius + radius * Math.cos (angle), radius + radius * Math.sin (angle));
        }

        var more = new Gtk.Button.from_icon_name ("color-symbolic") { css_classes = { "capture-button" } };
        // A tooltip here would cover the colors around it
        more.update_property (Gtk.AccessibleProperty.LABEL, _("More Colors…"), -1);
        more.set_size_request (40, 40);
        more.clicked.connect (() => choose_custom.begin ());
        ring.put (more, (DIAMETER - 40) / 2, (DIAMETER - 40) / 2);
        child = ring;
    }

    public void open_at (double x, double y) {
        pointing_to = Gdk.Rectangle () { x = (int) x, y = (int) y, width = 1, height = 1 };
        set_offset (0, -DIAMETER / 2 - MARGIN);
        popup ();
    }

    private void choose (Gdk.RGBA color) {
        popdown ();
        picked (color);
    }

    private async void choose_custom () {
        popdown ();
        var color = yield ColorPicker.choose_color (get_parent (), CaptureArea.UI_COLOR, true);
        if (color != null)
            picked (color);
    }
}
