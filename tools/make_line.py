# Draws Modern/line.tga: a square tile holding a horizontal bar (dark edge, white core) from one side to the other. The map overlay lays
# these tiles end to end and rotates each one along the route, so the route reads as one continuous line.
from PIL import Image, ImageDraw
S = 8
im = Image.new("RGBA", (64 * S, 64 * S), (0, 0, 0, 0))
d = ImageDraw.Draw(im)
c = 32 * S
d.rectangle([0, c - 11 * S, 64 * S, c + 11 * S], fill=(0, 0, 0, 200))
d.rectangle([0, c - 6 * S, 64 * S, c + 6 * S], fill=(255, 255, 255, 255))
im = im.resize((64, 64), Image.LANCZOS)
im.save("../Capitalism/Modern/line.tga")
print("ok")
