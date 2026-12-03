// Surface Pro 7 — Firefox Wayland touch scrolling, OSK trigger & copy-paste fluency
pref("dom.w3c_touch_events.enabled", 1);
pref("general.smoothScroll", true);
pref("apz.overscroll.enabled", true);
pref("apz.gtk.kinetic_scroll.enabled", true);
pref("apz.drag.touch.enabled", true);
pref("apz.touch_start_tolerance", "0.06");
pref("ui.touch_radius.enabled", true);
pref("widget.wayland.async-clipboard.enabled", true);
pref("layout.accessiblecaret.enabled_on_touch", true);
pref("layout.accessiblecaret.hide_carets_for_mouse_input", true);
