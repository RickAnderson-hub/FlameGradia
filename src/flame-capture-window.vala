// Gradia's capture window with the interface of Flameshot: round buttons around the area,
// a color wheel, its keys, and the editor's sidebar as a side panel
public class Gd.FlameCaptureWindow : CaptureWindow {
    private const uint PREVIEW_DELAY = 150;
    private const int PREVIEW_SIZE = 640;
    private const int PANEL_WIDTH = 300;

    private CaptureButtons buttons;
    private Gtk.Button panel_button;
    private ColorWheel wheel;
    private Gtk.Revealer panel;
    private ImageSidebar? sidebar;
    private CaptureFrame? frame;
    private SimpleActionGroup capture_actions = new SimpleActionGroup ();

    private bool loaded;
    private signal void canvas_loaded ();
    private DrawingMode pending_mode = DrawingMode.SELECT;
    private LineStyle? pending_style;
    private uint preview_timeout;
    private bool previewing;

    private CaptureArea capture_area {
        get { return (CaptureArea) area; }
    }

    private bool panel_open {
        get { return panel.reveal_child; }
        set {
            panel.reveal_child = value;
            if (value)
                schedule_preview ();
            else
                set_focus (null);
        }
    }

    public FlameCaptureWindow (App app, CaptureSession session, Gdk.Monitor monitor) {
        base (app, session, monitor);
    }

    public override void dispose () {
        if (preview_timeout != 0)
            Source.remove (preview_timeout);
        preview_timeout = 0;
        if (wheel?.get_parent () != null)
            wheel.unparent ();
        if (sidebar != null)
            sidebar.capture_preview.paintable = null;
        // Their callbacks refer back to this window
        foreach (var name in capture_actions.list_actions ())
            capture_actions.remove_action (name);
        foreach (var name in list_actions ())
            remove_action (name);
        base.dispose ();
    }

    protected override CropOverlay create_area () {
        return new CaptureArea (drawing);
    }

    // Keeps the thickness of the tools the same as in the editor
    protected override double unit_scale () {
        return 0;
    }

    protected override void build_toolbar () {
        bars.visible = false;
        hint_revealer.child = new Gtk.Label (_("Drag to select an area\nEnter copies the whole screen, Esc cancels")) {
            justify = Gtk.Justification.CENTER, css_classes = { "capture-hint", "title-2" }
        };

        setup_actions ();
        insert_action_group ("capture", capture_actions);

        buttons = new CaptureButtons () { visible = false };
        overlay.add_overlay (buttons);

        panel_button = new Gtk.Button.from_icon_name ("sidebar-show-symbolic") {
            tooltip_text = "%s (%s)".printf (_("Open Tool Settings"), _("Space")),
            halign = Gtk.Align.START, valign = Gtk.Align.CENTER, focusable = false,
            css_classes = { "capture-button", "capture-panel-button" }
        };
        panel_button.clicked.connect (open_panel);
        overlay.add_overlay (panel_button);

        panel = new Gtk.Revealer () { halign = Gtk.Align.START, transition_type = Gtk.RevealerTransitionType.SLIDE_RIGHT };
        // The wheel changes the thickness everywhere else
        var scroll = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.BOTH_AXES);
        scroll.scroll.connect (() => Gdk.EVENT_STOP);
        panel.add_controller (scroll);
        overlay.add_overlay (panel);

        wheel = new ColorWheel ();
        wheel.set_parent (overlay);
        wheel.picked.connect ((color) => sidebar.drawing_tools_group.pick_color (color));
        var click = new Gtk.GestureClick () { button = Gdk.BUTTON_SECONDARY, propagation_phase = Gtk.PropagationPhase.CAPTURE };
        click.pressed.connect ((gesture, n, x, y) => {
            // A pen's side button erases instead
            if (sidebar == null || gesture.get_current_event ()?.get_device_tool () != null)
                return;
            gesture.set_state (Gtk.EventSequenceState.CLAIMED);
            wheel.open_at (x, y);
        });
        overlay.add_controller (click);

        drawing.notify["options"].connect (on_tool_changed);
        drawing.set_drawing_mode (DrawingMode.SELECT);
        on_tool_changed ();
        // Changes made while busy are not in the preview yet
        session.notify["busy"].connect (schedule_preview);
    }

    private delegate void Callback ();

    private SimpleAction add_capture_action (string name, owned Callback callback) {
        var action = new SimpleAction (name, null);
        action.activate.connect (() => callback ());
        capture_actions.add_action (action);
        return action;
    }

    private void setup_actions () {
        foreach (var mode in DrawingMode.ALL) {
            var m = mode;
            add_capture_action ("set-drawing-mode-" + mode.to_name ().down (), () => choose_tool (m));
        }
        add_capture_action ("draw-line", () => choose_tool (DrawingMode.ARROW, LineStyle.LINE));
        add_capture_action ("draw-arrow", () => choose_tool (DrawingMode.ARROW, LineStyle.ARROW));
        var undo = add_capture_action ("undo", () => drawing.undo ());
        var redo = add_capture_action ("redo", () => drawing.redo ());
        drawing.history.bind_property ("can-undo", undo, "enabled", BindingFlags.SYNC_CREATE);
        drawing.history.bind_property ("can-redo", redo, "enabled", BindingFlags.SYNC_CREATE);
        add_capture_action ("ocr", () => extract_text.begin ());
        add_capture_action ("command", () => continue_in_editor.begin (true));
        add_capture_action ("save", () => save.begin ());
        add_capture_action ("copy", () => copy.begin ());
        add_capture_action ("capture-to-editor", () => continue_in_editor.begin (false));
        add_capture_action ("quit", () => session.cancel ());

        // The sidebar's own buttons
        foreach (var name in new string[] { "save", "copy", "command" }) {
            var action = new SimpleAction (name, null);
            action.activate.connect ((source, param) => capture_actions.activate_action (source.name, null));
            add_action (action);
        }
        var add_image = new SimpleAction ("add-image", null);
        add_image.activate.connect (() => add_picture.begin ());
        add_action (add_image);
    }

    protected override void on_canvas_loaded () {
        if (composition.image != null) {
            sidebar = new ImageSidebar () { width_request = PANEL_WIDTH, hexpand = false };
            sidebar.set_capturing (true);
            sidebar.drawing_tools_group.connect_to (drawing, overlay, pending_mode);
            drawing.selection_changed.connect (() => sidebar.edit_picture (drawing.selected_picture));
            sidebar.picture_changed.connect (() => drawing.queue_draw ());
            panel.child = new Adw.Bin () { child = sidebar, css_classes = { "background" } };
            frame = new CaptureFrame (sidebar.background_selector);
            frame.changed.connect (schedule_preview);
            drawing.history.changed.connect (schedule_preview);
            drawing.can_target = true;
            if (pending_style != null)
                choose_tool (pending_mode, pending_style);
        }
        loaded = true;
        canvas_loaded ();
    }

    // Before an area is selected the tools are not there yet, so the choice is kept for then
    private void choose_tool (DrawingMode mode, LineStyle? style = null) {
        if (sidebar == null) {
            pending_mode = mode;
            pending_style = style;
            buttons.set_active_tool (new ToolOption (mode));
            return;
        }
        // A selected annotation would otherwise keep the tools busy with its own options
        drawing.deselect ();
        if (style != null)
            sidebar.drawing_tools_group.set_line_tool (style);
        else
            sidebar.set_drawing_mode (mode);
    }

    private void on_tool_changed () {
        buttons.set_active_tool (drawing.options);
        area.handles_only = drawing.options.mode != DrawingMode.SELECT;
    }

    protected override void show_style (ToolLayout? layout) {
    }

    // The sidebar handles the wheel
    protected override bool on_scroll (double dx, double dy) {
        return Gdk.EVENT_PROPAGATE;
    }

    protected override void show_bars (bool shown) {
        buttons.visible = shown;
        panel_button.visible = !area.dragging;
    }

    protected override void place_bars () {
        int x, y, width, height;
        selected_pixels (out x, out y, out width, out height);
        capture_area.size_text = "%d × %d".printf (width, height);
        schedule_preview ();

        var selection = selection_rect ();
        buttons.surround (Graphene.Rect ().init (selection.x, selection.y, selection.width, selection.height));
        capture_area.label_inside = buttons.visible
            && buttons.covers (capture_area.outer_label_box (), overlay.get_width (), overlay.get_height ());
    }

    private void open_panel () {
        // Loads the tools when nothing is selected yet
        session.select (this);
        panel_open = true;
    }

    // The frame cannot be shown on the desktop itself, so the panel shows the finished image
    private void schedule_preview () {
        if (!panel_open || session.busy || preview_timeout != 0)
            return;
        preview_timeout = Timeout.add (PREVIEW_DELAY, () => {
            // Tries again later while the previous preview is still being made
            if (previewing || area.dragging || drawing.text_editing)
                return Source.CONTINUE;
            preview_timeout = 0;
            render_preview.begin ();
            return Source.REMOVE;
        });
    }

    private async void render_preview () {
        if (frame == null || session.busy)
            return;
        previewing = true;
        try {
            sidebar.capture_preview.paintable = yield frame.render (yield result (), PREVIEW_SIZE);
        } catch (Error e) {
            warning ("Failed to render the preview: %s", e.message);
        }
        previewing = false;
    }

    public override bool on_key (uint key, uint code, Gdk.ModifierType state) {
        if (session.selected != null && session.selected != this)
            return session.selected.on_key (key, code, state);
        if (texture == null || session.busy)
            return key == Gdk.Key.Escape && texture == null && cancel_early ();
        if (visible_dialog != null)
            return Gdk.EVENT_PROPAGATE;
        if (drawing.text_editing)
            return key == Gdk.Key.Tab || key == Gdk.Key.ISO_Left_Tab;
        if (wheel.visible || focus_widget is Gtk.Editable || focus_widget is Gtk.TextView)
            return Gdk.EVENT_PROPAGATE;

        var shift = Gdk.ModifierType.SHIFT_MASK in state;
        var lower = Gdk.keyval_to_lower (key);
        if (Gdk.ModifierType.CONTROL_MASK in state)
            return on_control_key (lower, shift);
        if (Gdk.ModifierType.ALT_MASK in state)
            return Gdk.EVENT_PROPAGATE;

        switch (lower) {
        case Gdk.Key.Escape:
            escape ();
            return Gdk.EVENT_STOP;
        case Gdk.Key.space:
            if (panel_open)
                panel_open = false;
            else
                open_panel ();
            return Gdk.EVENT_STOP;
        case Gdk.Key.Delete:
            // Colors in the gradient editor of the panel can be deleted too
            if (focus_widget is GradientStop)
                return Gdk.EVENT_PROPAGATE;
            drawing.remove_selected_action ();
            return Gdk.EVENT_STOP;
        case Gdk.Key.F5:
            if (drawing.options.mode == DrawingMode.PEN)
                drawing.options.pen_style = drawing.options.pen_style.next ();
            return Gdk.EVENT_STOP;
        case Gdk.Key.Return:
        case Gdk.Key.KP_Enter:
            if (panel_open)
                return Gdk.EVENT_PROPAGATE;
            copy.begin ();
            return Gdk.EVENT_STOP;
        case Gdk.Key.d:
        case Gdk.Key.l:
            choose_tool (DrawingMode.ARROW, LineStyle.LINE);
            return Gdk.EVENT_STOP;
        case Gdk.Key.a:
            choose_tool (DrawingMode.ARROW, LineStyle.ARROW);
            return Gdk.EVENT_STOP;
        }
        if (on_arrow (key, shift, false))
            return Gdk.EVENT_STOP;
        foreach (var mode in DrawingMode.ALL) {
            if (Gdk.keyval_name (lower) in mode.shortcuts ()) {
                choose_tool (mode);
                return Gdk.EVENT_STOP;
            }
        }
        return Gdk.EVENT_PROPAGATE;
    }

    private bool on_control_key (uint key, bool shift) {
        switch (key) {
        case Gdk.Key.c: copy.begin (); break;
        case Gdk.Key.s: save.begin (); break;
        case Gdk.Key.o: continue_in_editor.begin (false); break;
        case Gdk.Key.m: continue_in_editor.begin (true); break;
        case Gdk.Key.q:
        case Gdk.Key.w: session.cancel (); break;
        case Gdk.Key.x: drawing.cut_selection (); break;
        case Gdk.Key.v:
            if (sidebar != null && !drawing.paste_selection ())
                drawing.paste_clipboard_image.begin ();
            break;
        case Gdk.Key.z:
            if (shift)
                drawing.redo ();
            else
                drawing.undo ();
            break;
        case Gdk.Key.a:
            if (panel_open)
                return Gdk.EVENT_PROPAGATE;
            area.set_crop_rectangle (0, 0, 1, 1);
            break;
        case Gdk.Key.BackSpace:
            if (panel_open)
                return Gdk.EVENT_PROPAGATE;
            area.clear ();
            break;
        default:
            return on_arrow (key, shift, true);
        }
        return Gdk.EVENT_STOP;
    }

    private bool cancel_early () {
        session.cancel ();
        return Gdk.EVENT_STOP;
    }

    // Moves the area, or with Shift resizes it. Up and left shrink it, as in Flameshot.
    private bool on_arrow (uint key, bool shift, bool ctrl) {
        // The controls in the panel need the arrows themselves
        if (panel_open)
            return Gdk.EVENT_PROPAGATE;
        int dx = 0, dy = 0;
        switch (key) {
        case Gdk.Key.Left: dx = -1; break;
        case Gdk.Key.Right: dx = 1; break;
        case Gdk.Key.Up: dy = -1; break;
        case Gdk.Key.Down: dy = 1; break;
        default: return Gdk.EVENT_PROPAGATE;
        }
        if (!area.has_crop () || ctrl && !shift)
            return Gdk.EVENT_STOP;

        int x, y, width, height;
        selected_pixels (out x, out y, out width, out height);
        int left = x, top = y, right = x + width, bottom = y + height;
        if (shift) {
            right += dx;
            bottom += dy;
            left -= ctrl ? dx : 0;
            top -= ctrl ? dy : 0;
        } else {
            dx = dx.clamp (-left, texture.width - right);
            dy = dy.clamp (-top, texture.height - bottom);
            left += dx;
            right += dx;
            top += dy;
            bottom += dy;
        }
        left = int.max (left, 0);
        top = int.max (top, 0);
        right = int.min (right, texture.width);
        bottom = int.min (bottom, texture.height);
        if (right > left && bottom > top)
            area.set_crop_rectangle ((double) left / texture.width, (double) top / texture.height,
                                     (double) (right - left) / texture.width, (double) (bottom - top) / texture.height);
        return Gdk.EVENT_STOP;
    }

    // Leaves one thing at a time: the panel, a selected annotation, then the capture
    private void escape () {
        if (panel_open)
            panel_open = false;
        else if (drawing.has_selection)
            drawing.deselect ();
        else
            session.cancel ();
    }

    // Keeps the overlay as it is until the export is done. The whole screen counts when no area is selected.
    private async bool begin_export () {
        if (texture == null || session.busy)
            return false;
        session.busy = true;
        session.select (this);
        if (!loaded) {
            var handler = canvas_loaded.connect (() => begin_export.callback ());
            yield;
            disconnect (handler);
        }
        return true;
    }

    private async Gdk.Texture finished_image () throws Error {
        var image = yield result ();
        return frame != null && frame.needed ? yield frame.render (image) : image;
    }

    private void fail (string message, Error e) {
        warning ("%s: %s", message, e.message);
        SystemNotifier.send_notification (message, "", new ThemedIcon ("dialog-error"));
        session.busy = false;
    }

    private async void copy () {
        if (!yield begin_export ())
            return;
        try {
            ExportManager.copy_and_hold (yield finished_image (), get_renderer ());
        } catch (Error e) {
            fail (_("Failed to copy image to clipboard"), e);
            return;
        }
        CaptureSession.delete_file (session.file);
        session.dismiss ();
    }

    private async void save () {
        if (!yield begin_export ())
            return;
        var file = yield ExportManager.choose_file (this, _("Screenshot"));
        if (file == null) {
            session.busy = false;
            return;
        }
        try {
            yield ExportManager.write (yield finished_image (), file);
        } catch (IOError.NOT_SUPPORTED e) {
            fail (_("Unsupported image file extension"), e);
            return;
        } catch (Error e) {
            fail (_("Export Failed"), e);
            return;
        }
        if (!is_session_file (file))
            CaptureSession.delete_file (session.file);
        session.dismiss ();
    }

    // Saving over the original screenshot is allowed. In a sandbox the same file can have two paths.
    private bool is_session_file (File file) {
        if (file.equal (session.file))
            return true;
        var path = file.get_path ();
        return path != null
            && LoadedImage.resolve_host_path (path) == LoadedImage.resolve_host_path (session.file.get_path ());
    }

    private async void extract_text () {
        if (!yield begin_export ())
            return;
        int x, y, width, height;
        selected_pixels (out x, out y, out width, out height);
        yield OCRDialog.run (ImageIO.crop (texture, x, y, width, height), this);
        session.busy = false;
    }

    private async void add_picture () {
        if (!yield begin_export ())
            return;
        try {
            yield drawing.add_picture (yield ImageIO.load_async (yield ImportManager.choose_image (this, _("Add Image"))));
        } catch (Error e) {
            if (!(e is Gtk.DialogError.DISMISSED))
                fail (_("Failed to add image"), e);
        }
        session.busy = false;
    }

    private static async void first_frame (Gtk.Window window) {
        var clock = window.get_surface ().get_frame_clock ();
        ulong handler = 0;
        handler = clock.after_paint.connect (() => {
            clock.disconnect (handler);
            Idle.add (first_frame.callback);
        });
        yield;
    }

    // Uploading needs the dialogs and messages of the editor, so it also continues there
    private async void continue_in_editor (bool share) {
        if (!yield begin_export ())
            return;
        int x, y, width, height;
        selected_pixels (out x, out y, out width, out height);
        var scale = composition.unit_scale;
        LoadedImage image;
        try {
            var selected = ImageIO.crop (texture, x, y, width, height);
            yield ExportManager.write (selected, session.file);
            image = yield LoadedImage.from_capture (selected, session.file, scale);
        } catch (Error e) {
            fail (_("Failed to load image: %s").printf (e.message), e);
            return;
        }

        var annotations = drawing.take_actions ();
        // A window that is still empty becomes the editor, any other one returns behind it
        var origin = session.origin;
        session.origin = null;
        var editor = origin != null && origin.image == null ? origin : new MainWindow ((App) application);
        editor.open_capture (image, annotations, -x / scale, -y / scale);
        origin?.reveal ();
        // The window that is drawn last ends up on top
        if (origin != null && origin != editor)
            yield first_frame (origin);
        editor.present ();
        session.dismiss ();
        if (share)
            editor.lookup_action ("command").activate (null);
    }
}
