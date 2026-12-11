"""Export the approved text-free hint rim as separate production layers.

Requires Pillow. Retains the generated source; never stages concept sheets.
"""
import json
from pathlib import Path
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

from stage_turn_seal import art_dir, largest_component, layout_dir


def compact_quiet_strips(image, cap, middle=16):
    """Keep native corner pixels; store only a sample of each stretch strip."""
    width, height = image.size
    assert width > cap*2+middle and height > cap*2+middle
    columns = [(0, cap), ((width-middle)//2, (width-middle)//2+middle),
               (width-cap, width)]
    rows = [(0, cap), ((height-middle)//2, (height-middle)//2+middle),
            (height-cap, height)]
    result = Image.new("RGBA", (cap*2+middle, cap*2+middle))
    y = 0
    for top, bottom in rows:
        x = 0
        for left, right in columns:
            result.paste(image.crop((left, top, right, bottom)), (x, y))
            x += right-left
        y += bottom-top
    # Compaction is lossless for all four native corners, without resizing.
    for old_x, new_x in [(0, 0), (width-cap, result.width-cap)]:
        for old_y, new_y in [(0, 0), (height-cap, result.height-cap)]:
            assert image.crop((old_x, old_y, old_x+cap, old_y+cap)).tobytes() == \
                result.crop((new_x, new_y, new_x+cap, new_y+cap)).tobytes()
    return result


def export(source):
    pack = art_dir()
    frame = Image.open(source).convert("RGBA")
    alpha = frame.getchannel("A")
    barrier = largest_component(alpha.point(lambda a: 255 if a >= 32 else 0)
                                .filter(ImageFilter.MaxFilter(3)))
    # Drop isolated generation speckle, retaining the painted antialiased rim.
    alpha = ImageChops.multiply(alpha.point(lambda a: 0 if a < 4 else a),
                               barrier.filter(ImageFilter.MaxFilter(9)))
    frame.putalpha(alpha)
    bounds = ImageChops.multiply(alpha.point(lambda a: 255 if a >= 128 else 0),
                                 barrier).getbbox()
    assert bounds, "No connected hint border"
    padding = 12
    crop = (bounds[0]-padding, bounds[1]-padding,
            bounds[2]+padding, bounds[3]+padding)
    frame = frame.crop(crop)
    barrier = barrier.crop(crop)
    body = [padding, padding, bounds[2]-bounds[0], bounds[3]-bounds[1]]

    # One enclosed face, underneath its own independent painted frame.
    flood = barrier.copy()
    ImageDraw.floodfill(flood, (0, 0), 128)
    inside = flood.point(lambda p: 255 if p != 128 else 0)
    inside = inside.filter(ImageFilter.MinFilter(5))
    face = Image.new("RGBA", frame.size, (48, 40, 70, 0))
    face.putalpha(inside.point(lambda p: round(p * 0.65)))
    center = (frame.width//2, frame.height//2)
    assert frame.getpixel(center)[3] == 0, "Frame contains an interior fill"
    assert face.getpixel(center)[3] == 166, "Hint border is not closed"

    # The renderer stretches these quiet middles anyway. Keeping their full
    # generated extent wastes atlas space and changes packing across targets.
    uncompacted_size = frame.size
    cap = padding+80
    frame = compact_quiet_strips(frame, cap)
    face = compact_quiet_strips(face, cap)
    body[2:] = [frame.width-padding*2, frame.height-padding*2]
    frame_path, face_path = "frames/match-hint.png", "faces/match-hint.png"
    frame.save(pack / frame_path)
    face.save(pack / face_path)
    metadata = dict(id="match-hint", width=frame.width, height=frame.height,
                    frame=frame_path, face=face_path, body_rect=body,
                    nine_slice_insets=[cap]*4,
                    raster_scale=0.25, face_alpha=0.65,
                    uncompacted_size=uncompacted_size, quiet_middle_pixels=16,
                    scaling="nine-slice; fixed rounded corners and rim thickness",
                    source=Path(source).name,
                    approved_concept="exec-39bfb12a-8104-4156-a8fb-5aa271d88714.png")
    (layout_dir() / "hint-panel.json").write_text(json.dumps(metadata, indent=2)+"\n")
    print(json.dumps(metadata, indent=2))


if __name__ == "__main__":
    export(Path(sys.argv[1]))
