/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Backend-neutral description of one audio or subtitle track.
     *
     * The same value object is used for both track kinds; the list it comes
     * from tells the consumer which kind it is. `id` is an opaque, stable
     * identifier owned by the backend (for GStreamer it is normally the
     * stream index converted to a decimal string). Consumers must treat it
     * as a token and never parse it.
     *
     * Text fields are untranslated metadata as reported by the container:
     * `title` is the track title, `language` is an ISO 639 code (for example
     * "eng" or "zh"), `codec` is a short codec name (for example "aac" or
     * "subrip"). Empty strings mean "unknown". UI code is responsible for
     * turning language codes into human-readable, translated labels.
     *
     * Instances are plain GLib.Object subclasses so they can live in a
     * GLib.ListStore and be exposed through GLib.ListModel without a GTK
     * dependency.
     */
    public class TrackInfo : GLib.Object {
        /** Opaque backend identifier; never empty and never localized. */
        public string id { get; construct; }

        /** Track title from the container, or "" when absent. */
        public string title { get; set; default = ""; }

        /** ISO 639 language code from the container, or "" when absent. */
        public string language { get; set; default = ""; }

        /** Short codec name, or "" when unknown. */
        public string codec { get; set; default = ""; }

        /** Whether the backend selected this track by default. */
        public bool is_default { get; set; default = false; }

        public TrackInfo (string id,
                          string? title = null,
                          string? language = null,
                          string? codec = null,
                          bool is_default = false) {
            Object (
                id: id,
                title: title ?? "",
                language: language ?? "",
                codec: codec ?? "",
                is_default: is_default
            );
        }
    }
}
