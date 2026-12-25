# Everything but main(), also built into the tests
app_sources = files(
    'Application.vala',
    'AiCheck.vala',
    'AiOffDialog.vala',
    'ModelsApi.vala',
    'Installer.vala',
    'Gallery.vala',
    'MainWindow.vala',
)

app_deps = [
    dependency('glib-2.0', version: '>= 2.80'),
    dependency('gobject-2.0'),
    dependency('gio-2.0'),
    dependency('marble-core-1'),
    dependency('marble-9'),
    # marble-9.vapi refers to Adw and ships no .deps file saying so
    dependency('libadwaita-1'),
    dependency('gtk4', version: '>= 4.14'),
    dependency('granite-9'),
    dependency('libsoup-3.0'),
    dependency('json-glib-1.0'),
    meson.get_compiler('vala').find_library('posix'),
]

executable(
    app_id,
    'main.vala',
    app_sources,
    dependencies: app_deps,
    vala_args: ['--pkg', 'config', '--pkg', 'marble-core-1', '--pkg', 'marble-9', '--vapidir', meson.project_source_root() / 'vapi'],
    c_args: ['-DPKGDATADIR="@0@"'.format(get_option('prefix') / get_option('datadir') / app_id),
             '-DLOCALEDIR="@0@"'.format(get_option('prefix') / get_option('localedir'))],
    install: true
)
