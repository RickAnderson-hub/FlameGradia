fs = import('fs')

test_sources = files(
  'support.vala',
  'logic/annotations.vala',
  'logic/basics.vala',
  'logic/images.vala',
  'logic/print-shortcut.vala',
  'logic/tools.vala',
)
# main.vala has its own main (), so it is tested by running the program itself
foreach source : gradia_sources
  if fs.name(source) != 'main.vala'
    test_sources += source
  endif
endforeach

flamegradia_tests = executable('flamegradia-tests', test_sources + gradia_generated,
  dependencies: gradia_deps,
  vala_args: gradia_vala_args,
  build_by_default: false,
)

# The app's own settings, and the parts of GNOME's that it changes
test_schemas = custom_target('test-schemas',
  input: ['schemas/org.gnome.test-stubs.gschema.xml',
    meson.project_build_root() / 'data' / '@0@.gschema.xml'.format(APPLICATION_ID)],
  output: 'gschemas.compiled',
  command: [find_program('sh'), '-c',
    'cp "$1" "$2" "$3" && @0@ --strict "$3"'.format('glib-compile-schemas'), 'sh', '@INPUT@', '@OUTDIR@'],
)

# Never those of the user's own session
test('Logic', flamegradia_tests,
  depends: test_schemas,
  env: {
    'HOME': meson.current_build_dir() / 'home',
    'XDG_CONFIG_HOME': meson.current_build_dir() / 'home/.config',
    'XDG_CACHE_HOME': meson.current_build_dir() / 'home/.cache',
    'XDG_DATA_HOME': meson.current_build_dir() / 'home/.local/share',
    'DBUS_SESSION_BUS_ADDRESS': 'disabled:',
    'GSETTINGS_BACKEND': 'memory',
    'GSETTINGS_SCHEMA_DIR': meson.current_build_dir(),
    'LC_ALL': 'C.UTF-8',
    'WAYLAND_DISPLAY': '',
    'DISPLAY': '',
  },
  protocol: 'tap',
)
