executable(
    app_id,
    'main.vala',
    'Application.vala',
    'ModelsApi.vala',
    'Installer.vala',
    'Gallery.vala',
    'MainWindow.vala',
    dependencies: [
        dependency('glib-2.0', version: '>= 2.80'),
        dependency('gobject-2.0'),
        dependency('gio-2.0'),
        dependency('gtk4', version: '>= 4.14'),
        dependency('granite-9'),
        dependency('libsoup-3.0'),
        dependency('json-glib-1.0'),
        meson.get_compiler('vala').find_library('posix'),
    ],
    vala_args: ['--pkg', 'config', '--vapidir', meson.project_source_root() / 'vapi'],
    c_args: ['-DPKGDATADIR="@0@"'.format(get_option('prefix') / get_option('datadir') / app_id),
             '-DLOCALEDIR="@0@"'.format(get_option('prefix') / get_option('localedir'))],
    install: true
)
