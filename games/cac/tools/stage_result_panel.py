"""Export result B: preserve its crest, shoulders and corners at native resolution.

Only quiet strips are shortened. The flat face mask uses quarter-density pixels;
painted frame and divider pixels are retained without resampling.
"""
import json
from pathlib import Path
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter
from stage_turn_seal import art_dir, largest_component, layout_dir


def clean(source, connected):
    image = Image.open(source).convert("RGBA")
    alpha = image.getchannel("A")
    barrier = alpha.point(lambda a: 255 if a >= 32 else 0).filter(ImageFilter.MaxFilter(3))
    if connected:
        barrier = largest_component(barrier)
    image.putalpha(ImageChops.multiply(alpha.point(lambda a: 0 if a < 4 else a),
                                      barrier.filter(ImageFilter.MaxFilter(9))))
    return image, barrier


def export(frame_source, divider_source):
    pack = art_dir()
    frame, barrier = clean(frame_source, True)
    bounds = frame.getchannel("A").point(lambda a: 255 if a >= 128 else 0).getbbox()
    padding = 12
    crop = (bounds[0]-padding, max(0, bounds[1]-padding),
            bounds[2]+padding, min(frame.height, bounds[3]+padding))
    frame, barrier = frame.crop(crop), barrier.crop(crop)
    # Measured on the chosen thicker cutout, not the rejected thin revision.
    body = [bounds[0]-crop[0], 245-crop[1], bounds[2]-bounds[0], bounds[3]-245]
    seal = [919-crop[0], 14-crop[1], 334, 334]
    glyph = [983-crop[0], 77-crop[1], 206, 206]
    flood = barrier.copy()
    ImageDraw.floodfill(flood, (0, 0), 128)
    inside = flood.point(lambda p: 255 if p != 128 else 0).filter(ImageFilter.MinFilter(5))
    face = Image.new("RGBA", frame.size, (48, 40, 70, 0))
    face.putalpha(inside.point(lambda p: round(p*0.80)))
    for point in [(seal[0]+167, seal[1]+167),
                  (body[0]+body[2]//2, body[1]+body[3]//2)]:
        assert frame.getpixel(point)[3] == 0
        assert face.getpixel(point)[3] == 204, "The frame must enclose one union face"

    left = right = padding+180
    top = (body[1]+181)//2*2
    bottom = padding+180
    center_start, center_end = 535-crop[0], 1637-crop[0]
    old_size = frame.size
    x_ranges = [(0, left), ((left+center_start-16)//2, (left+center_start-16)//2+16),
                (center_start, center_end),
                ((center_end+frame.width-right-16)//2, (center_end+frame.width-right-16)//2+16),
                (frame.width-right, frame.width)]
    y_ranges = [(0, top), ((top+frame.height-bottom-16)//2,
                            (top+frame.height-bottom-16)//2+16),
                (frame.height-bottom, frame.height)]
    size = (left+16+center_end-center_start+16+right, top+16+bottom)

    def compact(image):
        result = Image.new("RGBA", size)
        y = 0
        for y0, y1 in y_ranges:
            x = 0
            for x0, x1 in x_ranges:
                patch = image.crop((x0, y0, x1, y1))
                result.paste(patch, (x, y))
                assert result.crop((x, y, x+x1-x0, y+y1-y0)).tobytes() == patch.tobytes()
                x += x1-x0
            y += y1-y0
        return result

    frame, face = compact(frame), compact(face)
    shift = left+16-center_start
    glyph[0] += shift
    seal[0] += shift
    body[2] = size[0]-padding*2
    body[3] = size[1]-body[1]-padding
    face = face.resize((round(size[0]/4), round(size[1]/4)), Image.Resampling.BOX)
    frame_path, face_path = "frames/match-result.png", "faces/match-result.png"
    frame.save(pack/frame_path)
    face.save(pack/face_path)
    # Trim each of the fifteen native paint regions independently. Large
    # transparent areas should not reserve rectangular space in the atlas.
    xs = [0, left, left+16, left+16+center_end-center_start, size[0]-right, size[0]]
    ys = [0, top, top+16, size[1]]
    def pack_tiles(image, regions, directory):
        tiles = []
        target = pack/directory
        target.mkdir(exist_ok=True)
        for old in target.glob("*.png"):
            old.unlink()
        for parent, (left, top, right, bottom) in regions:
            for y in range(top, bottom, 128):
                for x in range(left, right, 256):
                    cell = image.crop((x, y, min(x+256, right), min(y+128, bottom)))
                    box = cell.getchannel("A").getbbox()
                    if not box:
                        continue
                    area = [x+box[0], y+box[1], box[2]-box[0], box[3]-box[1]]
                    # Original neighboring pixels form a sampling gutter, so
                    # independent atlas placements cannot introduce seams.
                    pad = 2
                    tile = image.crop((area[0]-pad, area[1]-pad,
                        area[0]+area[2]+pad, area[1]+area[3]+pad))
                    file = f"{directory}/{len(tiles)}.png"
                    tile.save(pack/file)
                    tiles.append(dict(file=file, source_rect=area, slice=parent, padding=pad))
        return tiles
    tiles = pack_tiles(frame, [(row*5+col, (xs[col], ys[row], xs[col+1], ys[row+1]))
        for row in range(3) for col in range(5)], "frames/match-result")

    divider, _ = clean(divider_source, False)
    db = divider.getchannel("A").point(lambda a: 255 if a >= 128 else 0).getbbox()
    divider = divider.crop((db[0]-12, db[1]-12, db[2]+12, db[3]+12))
    divider_path = "icons/hd/match-result-divider.png"
    divider.save(pack/divider_path)
    divider_tiles = pack_tiles(divider, [(0, (0, 0, divider.width, divider.height))],
                               "icons/hd/match-result-divider")
    metadata = dict(id="match-result", width=size[0], height=size[1],
        frame=frame_path, face=face_path, face_width=face.width, face_height=face.height,
        frame_tiles=tiles,
        divider_tiles=divider_tiles, divider_width=divider.width, divider_height=divider.height,
        body_rect=body, nine_slice_insets=[left, top, right, bottom],
        fixed_center_strip=[left+16, center_end-center_start],
        crest_rect=seal, glyph_rect=glyph, raster_scale=0.36, face_alpha=0.80,
        divider=divider_path, uncompacted_size=old_size, quiet_middle_pixels=16,
        scaling="five horizontal bands, three vertical bands; fixed crest and corners",
        source=Path(frame_source).name, divider_source=Path(divider_source).name,
        approved_concept="exec-c37dd289-59a5-420b-836e-6d04172b7eac.png, option B",
        rejected_thin_revision="exec-c1b07a08-8163-4038-a87b-8964122d117d.png")
    (layout_dir()/"result-panel.json").write_text(json.dumps(metadata, indent=2)+"\n")
    print(json.dumps(metadata, indent=2))


if __name__ == "__main__":
    export(Path(sys.argv[1]), Path(sys.argv[2]))
