"""Prepare the approved player-panel rim without rescaling native corners.

Requires Pillow; source PNGs and concept sheets never enter the preload.
"""
import json
from pathlib import Path
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

from stage_hint_panel import compact_quiet_strips
from stage_turn_seal import art_dir, largest_component, layout_dir


def export(source):
    pack = art_dir()
    frame = Image.open(source).convert("RGBA")
    alpha = frame.getchannel("A")
    barrier = largest_component(alpha.point(lambda a: 255 if a >= 32 else 0)
                                .filter(ImageFilter.MaxFilter(3)))
    alpha = ImageChops.multiply(alpha.point(lambda a: 0 if a < 4 else a),
                               barrier.filter(ImageFilter.MaxFilter(9)))
    frame.putalpha(alpha)
    bounds = ImageChops.multiply(alpha.point(lambda a: 255 if a >= 128 else 0),
                                 barrier).getbbox()
    assert bounds, "No connected player-panel border"
    padding = 12
    crop = (bounds[0]-padding, bounds[1]-padding,
            bounds[2]+padding, bounds[3]+padding)
    frame, barrier = frame.crop(crop), barrier.crop(crop)
    flood = barrier.copy()
    ImageDraw.floodfill(flood, (0, 0), 128)
    inside = flood.point(lambda p: 255 if p != 128 else 0)
    inside = inside.filter(ImageFilter.MinFilter(5))
    face = Image.new("RGBA", frame.size, (48, 40, 70, 0))
    face.putalpha(inside.point(lambda p: round(p * 0.65)))
    center = (frame.width//2, frame.height//2)
    assert frame.getpixel(center)[3] == 0, "Player rim contains baked content"
    assert face.getpixel(center)[3] == 166, "Player rim is not closed"
    uncompacted_size = frame.size
    cap = padding+144
    frame = compact_quiet_strips(frame, cap)
    face = compact_quiet_strips(face, cap)
    frame_path, face_path = "frames/match-player.png", "faces/match-player.png"
    frame.save(pack / frame_path)
    face.save(pack / face_path)
    metadata = dict(id="match-player", width=frame.width, height=frame.height,
                    frame=frame_path, face=face_path,
                    body_rect=[padding, padding, frame.width-padding*2,
                               frame.height-padding*2],
                    nine_slice_insets=[cap]*4, raster_scale=0.16,
                    face_alpha=0.65, uncompacted_size=uncompacted_size,
                    quiet_middle_pixels=16,
                    scaling="nine-slice; fixed rounded corners and single bevel",
                    source=Path(source).name,
                    approved_concept="exec-e0974fb1-d96e-4e11-a7ec-23cee7d76c36.png")
    (layout_dir() / "player-panel.json").write_text(json.dumps(metadata, indent=2)+"\n")
    print(json.dumps(metadata, indent=2))


if __name__ == "__main__":
    export(Path(sys.argv[1]))
