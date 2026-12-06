config_file = configure_file (
  input: 'config.vala.in',
  output: 'config.vala',
  configuration: config_conf,
)

gio_dep = dependency('gio-2.0', version: '>= 2.76')
gtk_dep = dependency('gtk4', version: '>= 4.14')
gst_dep = dependency('gstreamer-1.0', version: '>= 1.26')
# Declared now so CI/packaging catches a missing gstreamer-play-1.0 early;
# the M1 backend links against it. The skeleton only queries the registry.
gst_play_dep = dependency('gstreamer-play-1.0', version: '>= 1.26')

subdir('core')
subdir('settings')
subdir('library')
subdir('backend')
subdir('ui')

medial_sources = files (
  'main.vala',
  'application.vala',
)
medial_sources += [config_file]
medial_sources += core_sources
medial_sources += settings_sources
medial_sources += library_sources
medial_sources += backend_sources
medial_sources += ui_sources

medial_deps = [
  gio_dep,
  gtk_dep,
  gst_dep,
  gst_play_dep,
]

medial = executable (
  'medial',
  medial_sources,
  dependencies: medial_deps,
  c_args: ['-DGETTEXT_PACKAGE="@0@"'.format(gettext_package)],
  install: true,
)
