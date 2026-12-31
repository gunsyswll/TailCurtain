# dmgbuild settings: the window that opens with the disk image
app = defines["app"]
files = [app]
symlinks = {"Applications": "/Applications"}
icon = defines["icon"]
background = defines["background"]
format = "UDZO"
window_rect = ((240, 240), (600, 412))   # with the title bar; the text also fits when Finder shows its path bar
icon_size = 112
text_size = 13
icon_locations = {"TailCurtain.app": (160, 200), "Applications": (440, 200)}
default_view = "icon-view"
show_toolbar = show_status_bar = show_sidebar = show_tab_view = show_pathbar = False
