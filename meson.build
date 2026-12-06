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

subdir('po')
subdir('data')
subdir('src')

summary({
  'Prefix': get_option('prefix'),
  'Version': meson.project_version(),
  'Application ID': app_id,
}, section: 'MediaL')
