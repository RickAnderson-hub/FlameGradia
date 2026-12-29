// Runs a window as a fullscreen, Flameshot-like capture of the desktop
public class Gd.CaptureMode : Object {
    // Actions that only make sense in the normal editor
    private const string[] EDITOR_ACTIONS = {
        "open", "crop", "reset-crop", "screenshot", "create-source-image", "toggle-sidebar", "delete-screenshots"
    };

    private const uint PREVIEW_DELAY = 150;
    private const int PREVIEW_SIZE = 640;

    private weak MainWindow window;
    private MainWindow? origin;
    private File file;
    private CaptureSelection selection;
    private CaptureButtons buttons;
    private ColorWheel wheel;
    private Gtk.Label hint;
    private Gtk.Button panel_button;
    private Gtk.GestureClick click;
    private Gtk.EventControllerKey keys;
    private SimpleAction editor_action;
    private uint preview_timeout;
    private bool previewing;
    private bool busy;
    private bool closed;

    public CaptureFrame frame { get; private set; }

    private DrawingOverlay overlay {
        get { return window.drawing_overlay; }
    }

    public CaptureMode (MainWindow window, File file, MainWindow? origin) {
        this.window = window;
        this.file = file;
        this.origin = origin;
        build ();
    }

    private void build () {
        window.image_bin.set_capturing (true);
        frame = new CaptureFrame (window.composition);

        selection = new CaptureSelection (window);
        buttons = new CaptureButtons () { visible = false };
        hint = new Gtk.Label (_("Drag to select an area\nEnter copies the whole screen, Esc cancels")) {
            justify = Gtk.Justification.CENTER,
            halign = Gtk.Align.CENTER,
            valign = Gtk.Align.CENTER,
            can_target = false,
            css_classes = { "capture-hint", "title-2" }
        };
        window.image_bin.add_capture_layer (selection);
        window.image_bin.add_capture_layer (buttons);
        window.image_bin.add_capture_layer (hint);

        panel_button = new Gtk.Button.from_icon_name ("sidebar-show-symbolic") {
            tooltip_text = "%s (%s)".printf (_("Open Tool Settings"), _("Space")),
            halign = Gtk.Align.START,
            valign = Gtk.Align.CENTER,
            focusable = false,
            css_classes = { "capture-button", "capture-panel-button" }
        };
        panel_button.clicked.connect (() => window.panel_open = true);
        window.image_bin.add_capture_layer (panel_button);
        window.notify["panel-open"].connect (() => schedule_preview ());
        window.composition.changed.connect (schedule_preview);

        editor_action = new SimpleAction ("capture-to-editor", null);
        editor_action.activate.connect (() => continue_in_editor.begin ());
        window.add_action (editor_action);

        selection.changed.connect (update);
        selection.notify["dragging"].connect (update);
        overlay.notify["options"].connect (() => buttons.set_active_tool (overlay.options));
        buttons.set_active_tool (overlay.options);

        wheel = new ColorWheel ();
        wheel.set_parent (window.image_bin);
        wheel.picked.connect ((color) => window.sidebar.drawing_tools_group.pick_color (color));

        click = new Gtk.GestureClick () { button = Gdk.BUTTON_SECONDARY, propagation_phase = Gtk.PropagationPhase.CAPTURE };
        click.pressed.connect ((n, x, y) => {
            // A pen's side button erases instead
            if (click.get_current_event ()?.get_device_tool () != null)
                return;
            click.set_state (Gtk.EventSequenceState.CLAIMED);
            wheel.open_at (x, y);
        });
        window.image_bin.add_controller (click);

        keys = new Gtk.EventControllerKey () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        keys.key_pressed.connect (on_key);
        ((Gtk.Widget) window).add_controller (keys);

        watch_monitor ();
        foreach (var name in EDITOR_ACTIONS)
            ((SimpleAction) window.lookup_action (name)).set_enabled (false);
    }

    private void toggle_panel () {
        window.panel_open = !window.panel_open;
        schedule_preview ();
    }

    // The frame cannot be shown on the desktop itself, so the panel shows the finished image
    private void schedule_preview () {
        if (closed || !window.panel_open || preview_timeout != 0)
            return;
        preview_timeout = Timeout.add (PREVIEW_DELAY, () => {
            // Tries again later while the previous preview is still being made
            if (previewing)
                return Source.CONTINUE;
            preview_timeout = 0;
            render_preview.begin ();
            return Source.REMOVE;
        });
    }

    private async void render_preview () {
        previewing = true;
        try {
            var content = yield window.export_manager.render_selection ();
            var texture = yield frame.render (content, PREVIEW_SIZE);
            if (!closed)
                window.sidebar.capture_preview.paintable = texture;
        } catch (Error e) {
            warning ("Failed to render the preview: %s", e.message);
        }
        previewing = false;
    }

    // The portal captures all monitors in one image, but the window covers only one of them
    private void watch_monitor () {
        var monitors = window.get_display ().get_monitors ();
        if (monitors.get_n_items () < 2)
            return;
        window.image_bin.opacity = 0;
        ulong handler = 0;
        ((Gtk.Widget) window).realize.connect (() => {
            handler = window.get_surface ().enter_monitor.connect ((surface, monitor) => {
                surface.disconnect (handler);
                show_monitor.begin (monitor);
            });
        });
    }

    private async void show_monitor (Gdk.Monitor monitor) {
        var monitors = window.get_display ().get_monitors ();
        var all = monitor.geometry;
        for (var i = 0; i < monitors.get_n_items (); i++) {
            Gdk.Rectangle joined;
            all.union (((Gdk.Monitor) monitors.get_item (i)).geometry, out joined);
            all = joined;
        }
        var image = window.image;
        var sx = (double) image.texture.width / all.width;
        var sy = (double) image.texture.height / all.height;
        var area = monitor.geometry;
        var x = ((int) Math.round ((area.x - all.x) * sx)).clamp (0, image.texture.width - 1);
        var y = ((int) Math.round ((area.y - all.y) * sy)).clamp (0, image.texture.height - 1);
        var width = ((int) Math.round (area.width * sx)).clamp (1, image.texture.width - x);
        var height = ((int) Math.round (area.height * sy)).clamp (1, image.texture.height - y);
        try {
            window.set_image (yield image.cropped (x, y, width, height));
        } catch (Error e) {
            warning ("Failed to crop the capture to one monitor: %s", e.message);
        }
        window.image_bin.opacity = 1;
    }

    private void update () {
        hint.visible = selection.empty;
        buttons.visible = !selection.empty && !selection.dragging;
        panel_button.visible = !selection.dragging;
        if (buttons.visible)
            buttons.surround (selection.widget_bounds ());
        selection.label_inside = buttons.visible
                                 && buttons.covers (selection.outer_label_box (), selection.get_width (), selection.get_height ());
    }

    public Graphene.Rect region () {
        return selection.region ();
    }

    private bool on_key (uint keyval, uint keycode, Gdk.ModifierType state) {
        if (overlay.text_editing || window.visible_dialog != null || wheel.visible)
            return Gdk.EVENT_PROPAGATE;

        var focus = window.get_focus ();
        if (focus is Gtk.Editable || focus is Gtk.TextView)
            return Gdk.EVENT_PROPAGATE;
        var modifiers = state & (Gdk.ModifierType.SHIFT_MASK | Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK);
        var shift = Gdk.ModifierType.SHIFT_MASK in modifiers;
        var ctrl = Gdk.ModifierType.CONTROL_MASK in modifiers;
        if (keyval == Gdk.Key.space && modifiers == 0) {
            toggle_panel ();
            return Gdk.EVENT_STOP;
        }
        if (ctrl && (keyval == Gdk.Key.o || keyval == Gdk.Key.O)) {
            continue_in_editor.begin ();
            return Gdk.EVENT_STOP;
        }
        // The controls in the panel need the arrows and Enter themselves
        if (window.panel_open)
            return Gdk.EVENT_PROPAGATE;

        int dx = 0, dy = 0;
        switch (keyval) {
        case Gdk.Key.Left: dx = -1; break;
        case Gdk.Key.Right: dx = 1; break;
        case Gdk.Key.Up: dy = -1; break;
        case Gdk.Key.Down: dy = 1; break;
        case Gdk.Key.Return:
        case Gdk.Key.KP_Enter:
            copy.begin ();
            return Gdk.EVENT_STOP;
        case Gdk.Key.BackSpace:
            if (!ctrl)
                return Gdk.EVENT_PROPAGATE;
            selection.clear ();
            return Gdk.EVENT_STOP;
        case Gdk.Key.a:
        case Gdk.Key.A:
            if (!ctrl)
                return Gdk.EVENT_PROPAGATE;
            selection.select_all ();
            return Gdk.EVENT_STOP;
        default:
            return Gdk.EVENT_PROPAGATE;
        }

        if (shift && ctrl)
            selection.grow_by (dx, dy, true);
        else if (shift)
            // Up and left shrink the selection, as in Flameshot
            selection.grow_by (dx, dy, false);
        else if (!ctrl)
            selection.move_by (dx, dy);
        return Gdk.EVENT_STOP;
    }

    // Leaves one thing at a time: the panel, a selected annotation, then the capture
    public void escape () {
        if (window.panel_open)
            window.panel_open = false;
        else if (overlay.has_selection)
            overlay.deselect ();
        else
            cancel ();
    }

    public void cancel () {
        if (!busy)
            finish ();
    }

    public async void copy () {
        if (busy || closed)
            return;
        busy = true;
        var copied = yield window.export_manager.copy_for_close ();
        busy = false;
        if (copied)
            finish ();
    }

    public async void save () {
        if (busy || closed)
            return;
        busy = true;
        var saved = yield window.export_manager.save_to_file ();
        busy = false;
        if (saved)
            finish ();
    }

    public async void continue_in_editor () {
        if (busy || closed)
            return;
        busy = true;
        var area = selection.region ();
        var x = (int) area.get_x ();
        var y = (int) area.get_y ();
        var scale = window.image.unit_scale;
        LoadedImage image;
        try {
            image = yield window.image.cropped (x, y, (int) area.get_width (), (int) area.get_height (), true);
        } catch (Error e) {
            warning ("Failed to open the selection in the editor: %s", e.message);
            busy = false;
            return;
        }
        var annotations = overlay.take_actions ();
        tear_down ();
        origin?.reveal ();
        window.leave_capture (image, annotations, -x / scale, -y / scale);
    }

    private void tear_down () {
        closed = true;
        if (preview_timeout != 0)
            Source.remove (preview_timeout);
        preview_timeout = 0;
        wheel.unparent ();
        foreach (var layer in new Gtk.Widget[] { selection, buttons, hint, panel_button })
            window.image_bin.remove_capture_layer (layer);
        window.image_bin.remove_controller (click);
        ((Gtk.Widget) window).remove_controller (keys);
        window.remove_action (editor_action.name);
        foreach (var name in EDITOR_ACTIONS)
            ((SimpleAction) window.lookup_action (name)).set_enabled (name != "delete-screenshots");
    }

    private void finish () {
        if (closed)
            return;
        tear_down ();
        file.trash_async.begin (Priority.DEFAULT, null, (obj, res) => {
            try {
                file.trash_async.end (res);
            } catch (Error e) {
                warning ("Failed to trash the captured screen: %s", e.message);
            }
        });
        origin?.reveal ();
        window.close_now ();
    }
}
