// The interface of Flameshot on top of the capture: round buttons around the area,
// a color wheel, its keys, and the editor's sidebar as a side panel. All windows share it.
public class Gd.CaptureTools : Object {
    private const uint PREVIEW_DELAY = 150;
    private const int PREVIEW_SIZE = 640;
    private const int PANEL_WIDTH = 300;

    // The session owns this
    private weak CaptureSession session;
    public CaptureWindow? window { get; private set; }
    private CaptureCanvas canvas;
    private DrawingOverlay drawing;
    private CaptureArea area;

    private CaptureButtons buttons = new CaptureButtons () { visible = false };
    private Gtk.Button panel_button;
    private ColorWheel wheel = new ColorWheel ();
    private Gtk.Revealer panel;
    private ImageSidebar? sidebar;
    private CaptureFrame? frame;
    private SimpleActionGroup capture_actions = new SimpleActionGroup ();
    private SimpleActionGroup window_actions = new SimpleActionGroup ();

    private bool canvas_requested;
    private bool loaded;
    private signal void canvas_loaded ();
    private DrawingMode pending_mode = DrawingMode.SELECT;
    private LineStyle? pending_style;
    private uint preview_timeout;
    private bool previewing;

    private bool panel_open {
        get { return panel.reveal_child; }
        set {
            panel.reveal_child = value;
            if (value)
                schedule_preview ();
            else
                window.set_focus (null);
        }
    }

    public CaptureTools (CaptureSession session) {
        this.session = session;
        canvas = session.canvas;
        drawing = canvas.drawing;
        area = canvas.area;
        setup_actions ();

        panel_button = new Gtk.Button.from_icon_name ("sidebar-show-symbolic") {
            tooltip_text = "%s (%s)".printf (_("Open Tool Settings"), _("Space")),
            halign = Gtk.Align.START, valign = Gtk.Align.CENTER, focusable = false,
            css_classes = { "capture-button", "capture-panel-button" }
        };
        panel_button.clicked.connect (open_panel);

        panel = new Gtk.Revealer () { halign = Gtk.Align.START, transition_type = Gtk.RevealerTransitionType.SLIDE_RIGHT };
        // The wheel changes the thickness everywhere else
        var scroll = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.BOTH_AXES);
        scroll.scroll.connect (() => Gdk.EVENT_STOP);
        panel.add_controller (scroll);

        wheel.picked.connect ((color) => sidebar.drawing_tools_group.pick_color (color));
        open_wheel_from (canvas);
        open_wheel_from (buttons);

        area.changed.connect (on_area_changed);
        drawing.notify["text-editing"].connect (session.follow_pointer);
        wheel.closed.connect (session.follow_pointer);
        drawing.notify["options"].connect (on_tool_changed);
        drawing.set_drawing_mode (DrawingMode.SELECT);
        on_tool_changed ();
        // Changes made while busy are not in the preview yet
        session.notify["busy"].connect (schedule_preview);
    }

    // Lets go of everything that refers back to this
    public void close () {
        if (preview_timeout != 0)
            Source.remove (preview_timeout);
        preview_timeout = 0;
        if (wheel.get_parent () != null)
            wheel.unparent ();
        if (sidebar != null)
            sidebar.capture_preview.paintable = null;
        foreach (var name in capture_actions.list_actions ())
            capture_actions.remove_action (name);
        foreach (var name in window_actions.list_actions ())
            window_actions.remove_action (name);
    }

    public void add_actions_to (CaptureWindow window) {
        window.insert_action_group ("capture", capture_actions);
        // The sidebar uses the names of the actions in the editor window
        window.insert_action_group ("win", window_actions);
    }

    public void move_to (CaptureWindow window) {
        if (this.window == window)
            return;
        foreach (var widget in new Gtk.Widget[] { buttons, panel_button, panel }) {
            if (this.window != null)
                this.window.overlay.remove_overlay (widget);
            window.overlay.add_overlay (widget);
        }
        move_wheel_to (window.overlay);
        this.window = window;
        var p = window.place;
        area.label_bounds = drawing.insert_bounds = Graphene.Rect ().init (p.x, p.y, p.width, p.height);
    }

    // Moving the canvas to another window would interrupt these
    public bool needs_canvas_in_place {
        get { return area.dragging || drawing.text_editing || wheel.visible; }
    }

    private void open_wheel_from (Gtk.Widget widget) {
        var click = new Gtk.GestureClick () { button = Gdk.BUTTON_SECONDARY, propagation_phase = Gtk.PropagationPhase.CAPTURE };
        click.pressed.connect ((gesture, n, x, y) => {
            // A pen's side button erases instead
            if (sidebar == null || gesture.get_current_event ()?.get_device_tool () != null)
                return;
            gesture.set_state (Gtk.EventSequenceState.CLAIMED);
            open_wheel (gesture.get_widget (), x, y);
        });
        widget.add_controller (click);
    }

    private void open_wheel (Gtk.Widget widget, double x, double y) {
        var parent = ((CaptureWindow) widget.get_root ()).overlay;
        Graphene.Point p;
        if (!widget.compute_point (parent, { (float) x, (float) y }, out p))
            return;
        move_wheel_to (parent);
        wheel.open_at (p.x, p.y);
    }

    private void move_wheel_to (Gtk.Widget parent) {
        if (wheel.get_parent () == parent)
            return;
        if (wheel.get_parent () != null)
            wheel.unparent ();
        wheel.set_parent (parent);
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
            window_actions.add_action (action);
        }
        var add_image = new SimpleAction ("add-image", null);
        add_image.activate.connect (() => add_picture.begin ());
        window_actions.add_action (add_image);
    }

    private async void load_canvas () {
        if (canvas_requested)
            return;
        canvas_requested = true;
        // The tools are as thick as in a screenshot of this monitor alone
        var pixels = session.pixels_of (window);
        var composition = canvas.composition;
        try {
            composition.load (yield LoadedImage.from_texture (canvas.screenshot, ImageOrigin.SCREENSHOT, "",
                                                              LoadedImage.compute_unit_scale (pixels.width, pixels.height)));
            canvas.show_composition ();
        } catch (Error e) {
            warning ("Failed to prepare the drawing tools: %s", e.message);
        }
        if (composition.image != null) {
            sidebar = new ImageSidebar () { width_request = PANEL_WIDTH, hexpand = false };
            sidebar.set_capturing (true);
            sidebar.drawing_tools_group.connect_to (drawing, canvas, pending_mode);
            sidebar.drawing_tools_group.resize_from (buttons);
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

    private void select (CaptureWindow window) {
        session.select (window);
        load_canvas.begin ();
    }

    private void on_area_changed () {
        if (canvas.screenshot == null)
            return;
        // While dragging the tools are hidden, so they only move at the end
        if (area.has_crop () && (session.selected == null || !area.dragging))
            select (session.window_of (area_on_desktop ()));
        buttons.visible = area.has_crop () && !area.dragging;
        panel_button.visible = !area.dragging;
        if (area.has_crop ())
            place_buttons ();
    }

    private Gdk.Rectangle area_on_desktop () {
        double x, y, w, h;
        area.get_crop_rectangle (out x, out y, out w, out h);
        var left = (int) (x * canvas.desktop_width);
        var top = (int) (y * canvas.desktop_height);
        return { left, top, (int) ((x + w) * canvas.desktop_width) - left, (int) ((y + h) * canvas.desktop_height) - top };
    }

    private void place_buttons () {
        int x, y, width, height;
        selected_pixels (out x, out y, out width, out height);
        area.size_text = "%d × %d".printf (width, height);
        schedule_preview ();

        var place = window.place;
        var selection = area_on_desktop ();
        buttons.surround (Graphene.Rect ().init (selection.x - place.x, selection.y - place.y, selection.width, selection.height));
        area.label_inside = buttons.visible
            && buttons.covers (area.outer_label_box ().offset_r (-place.x, -place.y), place.width, place.height);
    }

    // Without an area this is the monitor with the tools
    private void selected_pixels (out int x, out int y, out int width, out int height) {
        var all = canvas.screenshot;
        if (!area.has_crop ()) {
            var pixels = session.pixels_of (window);
            x = pixels.x;
            y = pixels.y;
            width = pixels.width;
            height = pixels.height;
            return;
        }
        double rx, ry, rw, rh;
        area.get_crop_rectangle (out rx, out ry, out rw, out rh);
        x = (int) Math.round (rx * all.width);
        y = (int) Math.round (ry * all.height);
        width = ((int) Math.round (rw * all.width)).clamp (1, all.width - x);
        height = ((int) Math.round (rh * all.height)).clamp (1, all.height - y);
    }

    private void select_monitor () {
        var p = window.place;
        area.set_crop_rectangle ((double) p.x / canvas.desktop_width, (double) p.y / canvas.desktop_height,
                                 (double) p.width / canvas.desktop_width, (double) p.height / canvas.desktop_height);
    }

    private async Gdk.Texture result () throws Error {
        int x, y, width, height;
        selected_pixels (out x, out y, out width, out height);
        if (canvas.composition.image == null)
            return ImageIO.crop (canvas.screenshot, x, y, width, height);
        drawing.finish_editing ();
        var scene = drawing.export_scene ();
        if (scene == null)
            throw new IOError.FAILED ("Nothing to export");
        return yield Renderer.get_default ().render_pixels (scene.document, 1, Graphene.Rect ().init (x, y, width, height));
    }

    private void open_panel () {
        // Loads the tools when nothing is selected yet
        select (window);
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

    public bool on_key (CaptureWindow source, uint key, uint code, Gdk.ModifierType state) {
        // Before there is an area, the keys are for the monitor that gets them
        if (session.selected == null)
            move_to (source);
        if (canvas.screenshot == null || session.busy)
            return key == Gdk.Key.Escape && canvas.screenshot == null && cancel_early ();
        if (window.visible_dialog != null)
            return Gdk.EVENT_PROPAGATE;
        if (drawing.text_editing)
            return key == Gdk.Key.Tab || key == Gdk.Key.ISO_Left_Tab;
        if (wheel.visible || window.focus_widget is Gtk.Editable || window.focus_widget is Gtk.TextView)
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
            if (window.focus_widget is GradientStop)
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
            select_monitor ();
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

        var texture = canvas.screenshot;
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
        if (canvas.screenshot == null || session.busy)
            return false;
        session.busy = true;
        select (window);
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
            ExportManager.copy_and_hold (yield finished_image (), window.get_renderer ());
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
        var file = yield ExportManager.choose_file (window, _("Screenshot"));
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
        yield OCRDialog.run (ImageIO.crop (canvas.screenshot, x, y, width, height), window);
        session.busy = false;
    }

    private async void add_picture () {
        if (!yield begin_export ())
            return;
        try {
            yield drawing.add_picture (yield ImageIO.load_async (yield ImportManager.choose_image (window, _("Add Image"))));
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
        var scale = canvas.composition.unit_scale;
        LoadedImage image;
        try {
            var selected = ImageIO.crop (canvas.screenshot, x, y, width, height);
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
        var editor = origin != null && origin.image == null ? origin : new MainWindow ((App) window.application);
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
