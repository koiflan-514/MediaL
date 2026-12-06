/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * High-level playback state exposed by {@link PlayerController}.
     *
     * The state is backend-neutral: consumers must not need to know whether
     * playback is backed by GstPlay, a direct playbin3 pipeline or another
     * engine.
     */
    public enum PlayerState {
        IDLE,
        OPENING,
        PLAYING,
        PAUSED,
        BUFFERING,
        ENDED,
        ERROR
    }

    /**
     * Returns a stable, untranslated identifier for a state.
     *
     * UI code should map these identifiers through gettext instead of showing
     * them directly.
     */
    public string player_state_name (PlayerState state) {
        switch (state) {
            case PlayerState.IDLE:
                return "idle";
            case PlayerState.OPENING:
                return "opening";
            case PlayerState.PLAYING:
                return "playing";
            case PlayerState.PAUSED:
                return "paused";
            case PlayerState.BUFFERING:
                return "buffering";
            case PlayerState.ENDED:
                return "ended";
            case PlayerState.ERROR:
                return "error";
            default:
                return "unknown";
        }
    }

    /**
     * Whether playback controls should be usable in this state.
     */
    public bool player_state_has_media (PlayerState state) {
        return state != PlayerState.IDLE &&
               state != PlayerState.ERROR;
    }
}
