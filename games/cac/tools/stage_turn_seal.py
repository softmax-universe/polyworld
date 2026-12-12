"""Export the approved border cutout into independent runtime PNG layers.

Requires Pillow. Pass the transparent, text-free generated border PNG.
The source is retained; only the production frame, face and metadata are written.
"""
from collections import deque
from pathlib import Path
import json
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter


def art_dir():
    """The production amethyst art, in the polyworld_art checkout."""
    repo = Path(__file__).resolve().parents[3]
    art = Path(os.environ.get("POLYWORLD_ART", repo.parent / "polyworld_art"))
    return art / "cac/ui/amethyst-v2"


def layout_dir():
    """The layout manifests the game reads at compile time."""
    return Path(__file__).resolve().parents[1] / "ui/amethyst"


def largest_component(mask):
    width, height = mask.size
    pixels = mask.tobytes()
    visited = bytearray(len(pixels))
    best = []
    for start, value in enumerate(pixels):
        if not value or visited[start]:
            continue
        queue = deque([start])
        visited[start] = 1
        component = []
        while queue:
            index = queue.popleft()
            component.append(index)
            x, y = index % width, index // width
            for nx, ny in ((x-1, y), (x+1, y), (x, y-1), (x, y+1)):
                if 0 <= nx < width and 0 <= ny < height:
                    neighbor = ny * width + nx
                    if pixels[neighbor] and not visited[neighbor]:
                        visited[neighbor] = 1
                        queue.append(neighbor)
        if len(component) > len(best):
            best = component
    result = bytearray(len(pixels))
    for index in best:
        result[index] = 255
    return Image.frombytes("L", mask.size, bytes(result))


def export(source):
    pack = art_dir()
    image = Image.open(source).convert("RGBA")
    alpha = image.getchannel("A")
    barrier = largest_component(alpha.point(lambda a: 255 if a >= 32 else 0)
                                .filter(ImageFilter.MaxFilter(3)))
    support = barrier.filter(ImageFilter.MaxFilter(9))
    alpha = ImageChops.multiply(alpha.point(lambda a: 0 if a < 4 else a), support)
    image.putalpha(alpha)
    bounds = ImageChops.multiply(alpha.point(lambda a: 255 if a >= 128 else 0),
                                 barrier).getbbox()
    assert bounds, "No connected painted frame"
    padding = 12
    crop = (max(0, bounds[0]-padding), max(0, bounds[1]-padding),
            min(image.width, bounds[2]+padding), min(image.height, bounds[3]+padding))
    image = image.crop(crop)
    barrier = barrier.crop(crop)
    body = [bounds[0]-crop[0], bounds[1]-crop[1],
            bounds[2]-bounds[0], bounds[3]-bounds[1]]

    # Fill the outline's enclosed areas once, including the circular/rail
    # junction. A single union mask prevents overlap from doubling face alpha.
    flood = barrier.copy()
    ImageDraw.floodfill(flood, (0, 0), 128)
    inside = flood.point(lambda p: 255 if p != 128 else 0)
    inside = inside.filter(ImageFilter.MinFilter(5))
    face = Image.new("RGBA", image.size, (48, 40, 70, 0))
    face.putalpha(inside.point(lambda p: round(p * 0.65)))
    assert face.getpixel((body[0]+body[3]//2, body[1]+body[3]//2))[3] == 166
    assert face.getpixel((body[0]+body[2]//2, body[1]+body[3]//2))[3] == 166

    caps = [body[0]+round(body[3]*1.10), 0,
            image.width-(body[0]+body[2])+round(body[3]*0.28), 0]
    old_size = image.size
    # Quiet rail compaction preserves every cap/seal pixel and releases atlas
    # room for result B. No accepted border is rescaled or redesigned.
    def compact_rails(source):
        result = Image.new("RGBA", (caps[0]+64+caps[2], source.height))
        middle = (source.width-64)//2
        result.paste(source.crop((0, 0, caps[0], source.height)), (0, 0))
        result.paste(source.crop((middle, 0, middle+64, source.height)), (caps[0], 0))
        result.paste(source.crop((source.width-caps[2], 0, source.width, source.height)),
                     (caps[0]+64, 0))
        assert result.crop((0, 0, caps[0], result.height)).tobytes() == \
            source.crop((0, 0, caps[0], source.height)).tobytes()
        assert result.crop((result.width-caps[2], 0, result.width, result.height)).tobytes() == \
            source.crop((source.width-caps[2], 0, source.width, source.height)).tobytes()
        return result
    image, face = compact_rails(image), compact_rails(face)
    body[2] -= old_size[0]-image.width
    frame_path = "frames/match-turn-seal.png"
    face_path = "faces/match-turn-seal.png"
    image.save(pack / frame_path)
    face.save(pack / face_path)
    metadata = dict(id="match-turn-seal", width=image.width, height=image.height,
                    frame=frame_path, face=face_path, body_rect=body,
                    nine_slice_insets=caps, uncompacted_size=old_size, quiet_middle_pixels=64,
                    face_alpha=0.65, scaling="horizontal-only; uniform seal/caps",
                    source=Path(source).name,
                    approved_concept="exec-fa5af537-e0fe-41b5-b562-59ad59c501c2.png")
    (layout_dir() / "turn-seal.json").write_text(json.dumps(metadata, indent=2)+"\n")
    print(json.dumps(metadata, indent=2))


if __name__ == "__main__":
    export(Path(sys.argv[1]))
