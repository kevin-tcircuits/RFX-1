#!/usr/bin/env python3
"""Render GDS column macros as PNG layout images."""

import gdstk
import matplotlib.pyplot as plt
from matplotlib.collections import PatchCollection
from matplotlib.patches import Polygon as MplPolygon
import numpy as np
import os

# SKY130 layers to render (layer, datatype) -> (color, alpha)
RENDER_LAYERS = [
    ((64, 20), '#445500', 0.3),    # nwell - olive
    ((65, 20), '#22dd22', 0.4),    # li1 - green
    ((66, 20), '#5555ff', 0.35),   # met1 - blue
    ((67, 20), '#ff55ff', 0.35),   # met2 - magenta
    ((68, 20), '#55dddd', 0.4),    # met3 - cyan
    ((69, 20), '#ffaa33', 0.45),   # met4 - orange
]


def render_gds(gds_path, output_path, title=None):
    """Render a GDS file to PNG using rasterized approach for speed."""
    lib = gdstk.read_gds(gds_path)
    top_cells = lib.top_level()
    if not top_cells:
        print(f"  No top-level cells in {gds_path}")
        return

    cell = top_cells[0]
    bb = cell.bounding_box()
    if bb is None:
        print(f"  Empty cell in {gds_path}")
        return

    x_min, y_min = bb[0]
    x_max, y_max = bb[1]
    width = x_max - x_min
    height = y_max - y_min

    aspect = height / width if width > 0 else 1
    fig_width = 6
    fig_height = fig_width * aspect
    fig, ax = plt.subplots(1, 1, figsize=(fig_width, min(fig_height, 30)),
                           dpi=150)

    margin = 0.01
    ax.set_xlim(x_min - width*margin, x_max + width*margin)
    ax.set_ylim(y_min - height*margin, y_max + height*margin)
    ax.set_aspect('equal')
    ax.set_facecolor('#0d1117')
    fig.patch.set_facecolor('#010409')

    for (layer, datatype), color, alpha in RENDER_LAYERS:
        polys = cell.get_polygons(depth=-1, layer=layer, datatype=datatype)
        if not polys:
            continue

        count = len(polys)
        # For very large polygon counts, subsample but keep more
        max_polys = 100000
        if count > max_polys:
            import random
            random.seed(42 + layer)
            polys = random.sample(polys, max_polys)

        patch_list = [MplPolygon(p.points, closed=True) for p in polys]
        pc = PatchCollection(patch_list, facecolor=color, edgecolor='none',
                           alpha=alpha, antialiased=False, rasterized=True)
        ax.add_collection(pc)
        print(f"  Layer ({layer},{datatype}): {len(patch_list)}/{count} polygons")

    if title:
        ax.set_title(title, color='#e6edf3', fontsize=14, fontweight='bold',
                     pad=10, fontfamily='sans-serif')

    ax.text(x_max - width*0.02, y_min + height*0.005,
            f'{width:.0f} \u00d7 {height:.0f} \u00b5m',
            color='#8b949e', fontsize=8, fontfamily='monospace',
            ha='right', va='bottom')

    ax.set_xticks([])
    ax.set_yticks([])
    for spine in ax.spines.values():
        spine.set_visible(False)

    plt.tight_layout()
    plt.savefig(output_path, dpi=200, bbox_inches='tight',
                facecolor=fig.get_facecolor(), pad_inches=0.1)
    plt.close()
    print(f"  -> {output_path}")


def main():
    base_dir = '/home/thinkcircuits/Reflexible/RFX-1'
    gds_dir = os.path.join(base_dir, 'gds')
    docs_dir = os.path.join(base_dir, 'docs')
    os.makedirs(docs_dir, exist_ok=True)

    columns = [
        ('rfx_col_compute', 'COMPUTE Column (x4)'),
        ('rfx_col_select', 'SELECT Column'),
        ('rfx_col_multiply', 'MULTIPLY Column'),
        ('rfx_col_state', 'STATE Column'),
        ('rfx_col_iter', 'ITER Column'),
    ]

    for name, title in columns:
        gds_path = os.path.join(gds_dir, f'{name}.gds')
        if os.path.exists(gds_path):
            output_path = os.path.join(docs_dir, f'{name}_layout.png')
            print(f"Rendering {name}...")
            try:
                render_gds(gds_path, output_path, title)
            except Exception as e:
                print(f"  Error: {e}")
                import traceback
                traceback.print_exc()
        else:
            print(f"Skipping {name}: GDS not found")


if __name__ == '__main__':
    main()
