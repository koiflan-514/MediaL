# SPDX-FileCopyrightText: 2026 MediaL contributors
# SPDX-License-Identifier: GPL-3.0-or-later

# The desktop and AppStream files are translated by merging the gettext
# catalog at build time. Keep these templates free of inline [zh_CN] /
# xml:lang translations: po/*.po is the single source of truth.
desktop_template = configure_file(
  input: 'io.github.medial.MediaL.desktop.in',
  output: 'io.github.medial.MediaL.desktop.in',
  configuration: conf,
)

desktop_file = i18n.merge_file(
  input: desktop_template,
  output: 'io.github.medial.MediaL.desktop',
  po_dir: '../po',
  type: 'desktop',
  install: true,
  install_dir: get_option('datadir') / 'applications',
)

metainfo_template = configure_file(
  input: 'io.github.medial.MediaL.metainfo.xml',
  output: 'io.github.medial.MediaL.metainfo.xml.in',
  configuration: conf,
)

metainfo_file = i18n.merge_file(
  input: metainfo_template,
  output: 'io.github.medial.MediaL.metainfo.xml',
  po_dir: '../po',
  type: 'xml',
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
