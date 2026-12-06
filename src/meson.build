medial_sources = files(
  'main.vala',
)

medial_deps = [
  dependency('gio-2.0', version: '>= 2.76'),
  dependency('gtk4', version: '>= 4.10'),
]

medial = executable(
  'medial',
  medial_sources,
  dependencies: medial_deps,
  install: true,
)
