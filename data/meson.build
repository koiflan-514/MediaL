desktop_file = configure_file(
  input: 'io.github.medial.MediaL.desktop.in',
  output: 'io.github.medial.MediaL.desktop',
  configuration: conf,
  install: true,
  install_dir: get_option('datadir') / 'applications',
)

metainfo_file = configure_file(
  input: 'io.github.medial.MediaL.metainfo.xml',
  output: 'io.github.medial.MediaL.metainfo.xml',
  configuration: conf,
  install: true,
  install_dir: get_option('datadir') / 'metainfo',
)

gschema_file = files('io.github.medial.MediaL.gschema.xml')

gnome.compile_schemas(
  depend_files: gschema_file,
  build_by_default: true,
)

install_data(
  gschema_file,
  install_dir: get_option('datadir') / 'glib-2.0' / 'schemas',
)

install_data(
  'icons/io.github.medial.MediaL.svg',
  install_dir: get_option('datadir') / 'icons' / 'hicolor' / 'scalable' / 'apps',
)
