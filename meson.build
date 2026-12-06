# SPDX-FileCopyrightText: 2026 MediaL contributors
# SPDX-License-Identifier: GPL-3.0-or-later

project(
  'medial',
  'vala', 'c',
  version: '0.1.0',
  license: 'GPL-3.0-or-later',
  meson_version: '>= 0.61.0',
  default_options: [
    'warning_level=1',
    'buildtype=debugoptimized',
  ],
)

gnome = import('gnome')
i18n = import('i18n')

app_id = 'io.github.medial.MediaL'
gettext_package = 'medial'

conf = configuration_data()
conf.set('APP_ID', app_id)
conf.set('VERSION', meson.project_version())
conf.set('GETTEXT_PACKAGE', gettext_package)

config_conf = configuration_data()
config_conf.set_quoted('APP_ID', app_id)
config_conf.set_quoted('VERSION', meson.project_version())
config_conf.set_quoted('GETTEXT_PACKAGE', gettext_package)
config_conf.set_quoted('LOCALEDIR', get_option('prefix') / get_option('localedir'))

subdir('po')
subdir('data')
subdir('src')
subdir('tests')

gnome.post_install(
  glib_compile_schemas: true,
  update_desktop_database: true,
  gtk_update_icon_cache: true,
)

summary({
  'Prefix': get_option('prefix'),
  'Version': meson.project_version(),
  'Application ID': app_id,
}, section: 'MediaL')
