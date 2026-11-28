"""Draw a chip layout (GDS) as a PNG, in the IHP sg13cmos5l layer colours.

Needs the KLayout Python module (in the chip-build venv: ~/harden/venv) and the PDK.
Usage:
  python tools/render_gds.py chip.gds chip.png [width_px] [x0 y0 x1 y1]
The optional box (in um) zooms in; without it the whole chip is drawn.
The GDS comes from a chip build: runs/wokwi/final/gds/tt_um_prmtvnassar_protocol_emulator.gds
"""
import glob
import os
import sys

import klayout.db as db
import klayout.lay as lay

pdk_root = os.environ.get('PDK_ROOT', os.path.expanduser('~/.ciel'))
lyp = sorted(glob.glob(f'{pdk_root}/**/ihp-sg13cmos5l/libs.tech/klayout/tech/sg13cmos5l.lyp', recursive=True))
if not lyp:
    sys.exit(f'sg13cmos5l.lyp not found under {pdk_root}; set PDK_ROOT')

gds, png = sys.argv[1], sys.argv[2]
width = int(sys.argv[3]) if len(sys.argv) > 3 else 2400

view = lay.LayoutView()
view.set_config('background-color', '#000000')
view.set_config('grid-visible', 'false')
view.set_config('text-visible', 'false')
cv = view.load_layout(gds, True)
view.load_layer_props(lyp[-1])
view.max_hier()                                   # show every level, down to the transistors
box = view.cellview(cv).layout().top_cell().dbbox()
if len(sys.argv) > 7:
    box = db.DBox(*map(float, sys.argv[4:8]))
view.zoom_box(box)
height = max(1, round(width * box.height() / box.width()))
view.save_image(png, width, height)
print(f'{png}: {width} x {height} px, {box.width():.0f} x {box.height():.0f} um')
