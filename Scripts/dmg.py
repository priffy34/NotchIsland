import os
app = os.path.abspath(defines["app"])
files = [app]
symlinks = {"Applications": "/Applications"}
icon_locations = {"NotchIsland.app": (153, 212), "Applications": (487, 212)}
window_rect = ((170, 140), (640, 366))
background = os.path.abspath("docs/images/install.png")
icon_size = 100
text_size = 14
default_view = "icon-view"
show_toolbar = False
show_status_bar = False
show_sidebar = False
show_pathbar = False
format = "UDZO"
