# The app without its main(), against a stand-in model service (a socket and a D-Bus name). Built only for `meson test`
test(
    'atelier',
    executable(
        'atelier-test',
        'AtelierTest.vala', app_sources,
        dependencies: app_deps,
        vala_args: ['--pkg', 'marble-core-1', '--pkg', 'marble-9'],
        build_by_default: false
    ),
    env: ['GSETTINGS_BACKEND=memory', 'LANGUAGE=C', 'DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nonexistent'],
    timeout: 120
)
