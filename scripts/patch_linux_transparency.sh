#!/usr/bin/env bash
set -euo pipefail
F="apps/overlay/linux/runner/my_application.cc"
if [ ! -f "$F" ]; then
  echo "expected $F to exist (run flutter create first)" >&2
  exit 1
fi
python3 - "$F" <<'PY'
import sys
p = sys.argv[1]
src = open(p).read()
if "gdk_screen_get_rgba_visual" in src:
    sys.exit(0)
anchor = "gtk_application_window_new(app)"
if anchor not in src:
    sys.exit("anchor not found in " + p)
snippet = anchor + """
  GdkScreen* screen = gtk_window_get_screen(window);
  GdkVisual* visual = gdk_screen_get_rgba_visual(screen);
  if (visual != nullptr && gdk_screen_is_composited(screen)) {
    gtk_widget_set_visual(GTK_WIDGET(window), visual);
  }"""
open(p, "w").write(src.replace(anchor, snippet, 1))
print("patched", p)
PY
