/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

int main (string[] args) {
    Intl.setlocale (LocaleCategory.ALL, "");

    // Allows running from the build tree (MEDIAL_LOCALEDIR=build/po) without
    // installing the catalogs into the configured prefix.
    var locale_dir = Environment.get_variable ("MEDIAL_LOCALEDIR");
    Intl.bindtextdomain (
        Config.GETTEXT_PACKAGE,
        locale_dir != null ? locale_dir : Config.LOCALEDIR);
    Intl.bind_textdomain_codeset (Config.GETTEXT_PACKAGE, "UTF-8");
    Intl.textdomain (Config.GETTEXT_PACKAGE);

    // Always initialize GStreamer before GTK and before creating any sink.
    MediaL.Backend.GstInitializer.initialize (ref args);

    var app = new MediaL.Application ();
    return app.run (args);
}
