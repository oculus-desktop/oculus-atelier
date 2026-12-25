project(
    'com.oculusdesktop.Atelier',
    'vala', 'c',
    version: '27.0',
    license: 'GPL-3.0-or-later',
    meson_version: '>= 1.1'
)

app_id = meson.project_name()

add_project_arguments(
    '-DGETTEXT_PACKAGE="@0@"'.format(app_id),
    '-DG_LOG_DOMAIN="atelier"',
    language: 'c'
)

subdir('data')
subdir('src')
subdir('tests')
