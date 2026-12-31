[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/background_selector.ui")]
public class Gd.BackgroundSelector : Adw.Bin {
    private const string[] MODES = { "none", "solid", "gradient", "image" };

    [GtkChild] private unowned Gtk.Stack stack;
    [GtkChild] private unowned Gtk.Revealer stack_revealer;

    public SolidBackground solid { get; private set; }
    public GradientBackground gradient { get; private set; }
    public ImageBackground image { get; private set; }

    private SimpleAction mode_action;

    private string _current_mode = "";
    public string current_mode {
        get { return _current_mode; }
        set {
            if (!(value in MODES) || value == _current_mode)
                return;
            _current_mode = value;
            Settings.get_default ().background_mode = value;
            if (value != "none")
                stack.visible_child_name = value;
            update_revealer_visibility ();
            update_current_background ();
        }
    }

    public Background? current_background { get; private set; }

    construct {
        var settings = Settings.get_default ();
        solid = SolidBackground.from_json (settings.solid_state);
        gradient = GradientBackground.from_json (settings.gradient_state);
        image = new ImageBackground ();

        solid.changed.connect (() => Settings.get_default ().solid_state = solid.to_json ());
        gradient.changed.connect (() => Settings.get_default ().gradient_state = gradient.to_json ());
        image.changed.connect (update_current_background);

        stack.add_named (new SolidSelector (solid), "solid");
        stack.add_named (new GradientSelector (gradient), "gradient");
        stack.add_named (new ImageSelector (image), "image");

        current_mode = settings.background_mode in MODES ? settings.background_mode : "gradient";

        // A PropertyAction would refer back to this widget and keep it alive
        mode_action = new SimpleAction.stateful ("mode", VariantType.STRING, new Variant.string (current_mode));
        mode_action.activate.connect ((source, mode) => current_mode = mode.get_string ());
        notify["current-mode"].connect (() => mode_action.set_state (new Variant.string (current_mode)));
        var actions = new SimpleActionGroup ();
        actions.add_action (mode_action);
        insert_action_group ("background", actions);
    }

    private void update_current_background () {
        switch (current_mode) {
        case "solid":
            current_background = solid;
            break;
        case "gradient":
            current_background = gradient;
            break;
        case "image":
            image.ensure_loaded ();
            if (image.texture != null)
                current_background = image;
            break;
        default:
            current_background = null;
            break;
        }
    }

    private void update_revealer_visibility () {
        var reveal = current_mode != "none";
        var was_revealed = stack_revealer.child_revealed;
        stack_revealer.reveal_child = reveal;

        if (!reveal) {
            stack_revealer.overflow = Gtk.Overflow.HIDDEN;
        } else if (!was_revealed) {
            Timeout.add (300, () => {
                stack_revealer.overflow = Gtk.Overflow.VISIBLE;
                return Source.REMOVE;
            });
        } else {
            stack_revealer.overflow = Gtk.Overflow.VISIBLE;
        }
    }
}
