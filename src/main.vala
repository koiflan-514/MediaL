/*
 * MediaL - a lightweight, efficient and smooth GTK4 multimedia player.
 *
 * Copyright (C) 2026 MediaL contributors
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */

int main (string[] args) {
    var app = new Gtk.Application ("io.github.medial.MediaL", ApplicationFlags.DEFAULT_FLAGS);
    app.activate.connect (() => {
        var window = app.active_window;
        if (window == null) {
            window = new MediaLWindow (app);
        }
        window.present ();
    });

    return app.run (args);
}

public class MediaLWindow : Gtk.ApplicationWindow {
    public MediaLWindow (Gtk.Application app) {
        Object (
            application: app,
            title: "MediaL",
            default_width: 960,
            default_height: 600
        );

        var header = new Gtk.HeaderBar ();
        set_titlebar (header);

        var title = new Gtk.Label ("MediaL");
        title.add_css_class ("title-1");

        var subtitle = new Gtk.Label ("轻量、高效、流畅的 GTK4 多媒体播放器");
        subtitle.add_css_class ("dim-label");
        subtitle.set_wrap (true);
        subtitle.set_justify (Gtk.Justification.CENTER);

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        box.set_halign (Gtk.Align.CENTER);
        box.set_valign (Gtk.Align.CENTER);
        box.append (title);
        box.append (subtitle);

        set_child (box);
    }
}
