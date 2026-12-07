core_tests = executable('core-tests',
  files('main.vala', 'time_tests.vala', 'calendar_tests.vala', 'session_tests.vala', 'stats_tests.vala', 'records_tests.vala', 'charts_tests.vala', 'activity_tests.vala', 'scramble_types_tests.vala', 'session_library_tests.vala', 'cs_timer_format_tests.vala', 'scramble_feed_tests.vala', 'session_import_tests.vala', 'layout_tests.vala', 'i18n_tests.vala', 'preferences_tests.vala', 'timer_tests.vala'),
  core_sources,
  dependencies: [glib_dep, gobject_dep, json_dep, m_dep],
)

test('core', core_tests, timeout: 120)
