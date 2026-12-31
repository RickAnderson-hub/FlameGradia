fs = import('fs')

test_sources = files(
  'support.vala',
  'logic/annotations.vala',
  'logic/basics.vala',
  'logic/images.vala',
  'logic/print-shortcut.vala',
  'logic/tools.vala',
  'gui/background.vala',
  'gui/cancel.vala',
  'gui/capture.vala',
  'gui/dialogs.vala',
  'gui/editor.vala',
  'gui/export.vala',
  'gui/gui.vala',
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

test_python = import('python').find_installation('python3')
test('Resources', test_python, args: [files('resources.py'), meson.project_source_root()])

# The others run in a desktop of their own, and are skipped where Mutter or PyGObject is missing
headless = files('run-headless.py')
one_monitor = ['--monitor', '1280x800']
# GTest does not look inside nested groups, so each one is named
editor_groups = ['-p', '/gui/editor', '-p', '/gui/export', '-p', '/gui/background', '-p', '/gui/dialogs']
desktop_tests = {
  'Editor': [one_monitor, editor_groups],
  'Overlay': [one_monitor, ['-p', '/capture']],
  'Overlay on two monitors': [one_monitor + one_monitor, ['-p', '/capture']],
  'Overlay at twice the scale': [['--monitor', '2560x1600', '--scale', '2'], ['-p', '/capture']],
  'Cancelled file dialogs': [one_monitor + ['--own-dialogs'], ['-p', '/cancel']],
}
foreach name, options : desktop_tests
  test(name, test_python,
    args: [headless, options[0], '--', flamegradia_tests, options[1]],
    depends: test_schemas,
    env: {'GSETTINGS_SCHEMA_DIR': meson.current_build_dir()},
    timeout: 300,
    suite: 'desktop',
  )
endforeach

test('Programs', test_python,
  args: [headless, one_monitor, '--', test_python, files('programs.py'), flamegradia, flamegradia_daemon, APPLICATION_ID],
  depends: test_schemas,
  env: {'GSETTINGS_SCHEMA_DIR': meson.current_build_dir()},
  timeout: 200,
  suite: 'desktop',
)

# Whole tasks in the finished app, from the first key to the saved or copied picture
journeys = {
  'Journeys': [one_monitor, ['Overlay', 'Editor', 'Shortcut']],
  'Journeys on two monitors': [one_monitor + one_monitor, ['SecondMonitor']],
}
foreach name, options : journeys
  test(name, test_python,
    args: [headless, options[0], '--', test_python, files('e2e.py'), flamegradia, flamegradia_daemon, APPLICATION_ID, options[1]],
    depends: test_schemas,
    env: {'GSETTINGS_SCHEMA_DIR': meson.current_build_dir()},
    timeout: 200,
    suite: 'desktop',
  )
endforeach
