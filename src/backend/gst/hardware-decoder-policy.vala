/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL.Backend {

    /**
     * Runtime rank policy for hardware video decoders.
     *
     * AUTO leaves GStreamer's normal rank/caps negotiation untouched.
     * DISABLED demotes every registered hardware video decoder to rank NONE
     * in this process, so decodebin3 chooses a software decoder.
     *
     * The explicit VAAPI/NVDEC/V4L2 modes are diagnostic overrides: they
     * restore the selected family and demote the others.
     *
     * The policy remembers the original rank of every feature it changes and
     * can restore it, so switching back to AUTO does not permanently alter
     * the process registry.
     */
    public class HardwareDecoderPolicy : GLib.Object {
        private GLib.HashTable<string, uint> original_ranks;

        public HardwareDecoderPolicy () {
            original_ranks = new GLib.HashTable<string, uint> (str_hash, str_equal);
        }

        public void apply (HardwareDecodingMode mode) {
            switch (mode) {
                case HardwareDecodingMode.AUTO:
                    restore_all ();
                    break;

                case HardwareDecodingMode.DISABLED:
                    demote_all ();
                    break;

                case HardwareDecodingMode.VAAPI:
                    apply_family_prefix ("va");
                    break;

                case HardwareDecodingMode.NVDEC:
                    apply_family_prefixes (new string[] { "nv", "d3d11", "d3d12" });
                    break;

                case HardwareDecodingMode.V4L2:
                    apply_family_prefix ("v4l2");
                    break;
            }
        }

        /**
         * Demotes one failing decoder factory only.
         *
         * This is the application-level fallback: do not disable the whole
         * VA/NVDEC/V4L2 plugin, because another codec may still use it.
         */
        public bool demote_factory (string factory_name) {
            var factory = Gst.ElementFactory.find (factory_name);
            if (factory == null) {
                return false;
            }

            if (!original_ranks.contains (factory_name)) {
                original_ranks.insert (factory_name, factory.get_rank ());
            }
            factory.set_rank (0);
            return true;
        }

        /**
         * Restores one factory to the rank observed before this policy first
         * touched it.
         */
        public void restore_factory (string factory_name) {
            if (!original_ranks.contains (factory_name)) {
                return;
            }
            uint original = original_ranks.lookup (factory_name);
            var factory = Gst.ElementFactory.find (factory_name);
            if (factory != null) {
                factory.set_rank (original);
            }
        }

        public void restore_all () {
            var iter = GLib.HashTableIter<string, uint> (original_ranks);
            unowned string name;
            unowned uint rank;
            while (iter.next (out name, out rank)) {
                var factory = Gst.ElementFactory.find (name);
                if (factory != null) {
                    factory.set_rank (rank);
                }
            }
            original_ranks.remove_all ();
        }

        public bool has_overrides () {
            return original_ranks.size () > 0;
        }

        /**
         * Whether a factory is a hardware-accelerated video decoder.
         *
         * Classification uses the element klass metadata plus common naming
         * prefixes. It is deliberately conservative: encoders, parsers and
         * post-processing elements are never demoted.
         */
        public static bool is_hardware_decoder_factory (string factory_name) {
            var factory = Gst.ElementFactory.find (factory_name);
            if (factory == null) {
                return false;
            }
            var klass = factory.get_metadata (Gst.ELEMENT_METADATA_KLASS) ?? "";
            return is_hardware_video_decoder (factory_name, klass);
        }

        public static bool is_hardware_video_decoder (string name, string klass) {
            if (!klass.contains ("Decoder") || !klass.contains ("Video")) {
                return false;
            }
            if (klass.contains ("Hardware")) {
                return true;
            }

            string[] prefixes = {
                "va", "nv", "v4l2", "msdk", "d3d11", "d3d12",
                "vtdec", "rkv", "omx", "amf"
            };
            foreach (var prefix in prefixes) {
                if (name.has_prefix (prefix)) {
                    return true;
                }
            }
            return false;
        }

        private void demote_all () {
            var names = collect_hardware_decoders ();
            for (unowned GLib.List<string> l = names; l != null; l = l.next) {
                demote_factory (l.data);
            }
        }

        private void apply_family_prefix (string prefix) {
            var names = collect_hardware_decoders ();
            for (unowned GLib.List<string> l = names; l != null; l = l.next) {
                var name = l.data;
                if (name.has_prefix (prefix)) {
                    restore_factory (name);
                } else {
                    demote_factory (name);
                }
            }
        }

        private void apply_family_prefixes (string[] prefixes) {
            var names = collect_hardware_decoders ();
            for (unowned GLib.List<string> l = names; l != null; l = l.next) {
                var name = l.data;
                bool selected = false;
                foreach (var prefix in prefixes) {
                    if (name.has_prefix (prefix)) {
                        selected = true;
                        break;
                    }
                }
                if (selected) {
                    restore_factory (name);
                } else {
                    demote_factory (name);
                }
            }
        }

        private GLib.List<string> collect_hardware_decoders () {
            var names = new GLib.List<string> ();

            GLib.List<Gst.PluginFeature> features =
                Gst.Registry.get ().get_feature_list (typeof (Gst.ElementFactory));
            for (unowned GLib.List<Gst.PluginFeature> l = features;
                 l != null; l = l.next) {
                var factory = l.data as Gst.ElementFactory;
                if (factory == null) {
                    continue;
                }
                var name = factory.get_name ();
                var klass = factory.get_metadata (Gst.ELEMENT_METADATA_KLASS);
                if (name != null && klass != null &&
                    is_hardware_video_decoder (name, klass)) {
                    names.append (name);
                }
            }

            return names;
        }
    }
}
