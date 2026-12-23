# dmgbuild settings for BrowserPick. Invoked by scripts/make-dmg.sh with -D app=… -D background=… -D readme=…
import os.path

app = defines["app"]
background = defines["background"]
readme = defines.get("readme", "")

format = "UDZO"
filesystem = "APFS"
size = None
files = [app] + ([readme] if readme else [])
symlinks = {"Applications": "/Applications"}
icon_locations = {
    os.path.basename(app): (170, 170),
    "Applications": (490, 170),
}
if readme:
    icon_locations[os.path.basename(readme)] = (330, 285)
window_rect = ((200, 160), (660, 460))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
icon_size = 112
text_size = 13
arrange_by = None
# No hide_extensions: it writes com.apple.FinderInfo onto the bundle, which breaks `codesign --strict`.
