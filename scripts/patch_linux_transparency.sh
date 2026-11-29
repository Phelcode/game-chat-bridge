#!/usr/bin/env bash
set -uo pipefail
F="apps/overlay/linux/runner/my_application.cc"
if [ ! -f "$F" ]; then
  echo "warning: $F not found (flutter create did not generate linux runner); skipping transparency patch"
  exit 0
fi
python3 - "$F" <<'PY'
import sys
p = sys.argv[1]
src = open(p).read()
if "gdk_screen_get_rgba_visual" in src:
    sys.exit(0)
anchor = "gtk_application_window_new"
idx = src.find(anchor)
if idx < 0:
    print("warning: gtk_application_window_new not found in", p, "; skipping transparency patch")
    sys.exit(0)
line_end = src.find("\n", idx)
snippet = """
  GdkScreen* screen = gtk_window_get_screen(window);
  GdkVisual* visual = gdk_screen_get_rgba_visual(screen);
  if (visual != nullptr && gdk_screen_is_composited(screen)) {
    gtk_widget_set_visual(GTK_WIDGET(window), visual);
  }"""
src = src[:line_end] + snippet + src[line_end:]
open(p, "w").write(src)
print("patched", p)
PY
