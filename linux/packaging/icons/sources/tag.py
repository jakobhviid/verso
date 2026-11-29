# Verso's tag icon, a luggage tag with its point to the upper left and a hole by the point, as the Mac's and the
# iPhone's tag (SF Symbols' tag.fill). It marks a photo that has tags in the grid (`grid.tags`). On a 16-pixel grid in one
# solid colour (GTK recolours it), holes by the even-odd rule, as Verso's other icons. Writes verso-tag-symbolic.svg
# into the folder given: python3 linux/packaging/icons/sources/tag.py linux/packaging/icons
import math, sys, pathlib
out = pathlib.Path(sys.argv[1])

def f(v): return f"{v:.3f}".rstrip("0").rstrip(".")

# The tag lying flat, its point at the left: its length, its height, how far in its shoulders are, and the radius of
# its square end's corners.
length, height, shoulder, corner = 14.2, 7.6, 4.2, 1.5
hole_x, hole_radius = 3.6, 1.2
angle = math.radians(45)

def place(x, y):
    """A point of the flat tag, turned so its point is at the upper left, its middle a little up and left of the
    icon's, as its point is narrower than its end."""
    x, y = x - length / 2, y - height / 2
    return (7.7 + x * math.cos(angle) - y * math.sin(angle), 7.7 + x * math.sin(angle) + y * math.cos(angle))

def point(x, y):
    turned = place(x, y)
    return f"{f(turned[0])} {f(turned[1])}"

body = (f"M{point(0, height / 2)} L{point(shoulder, 0)} L{point(length - corner, 0)} "
        f"A{f(corner)} {f(corner)} 0 0 1 {point(length, corner)} L{point(length, height - corner)} "
        f"A{f(corner)} {f(corner)} 0 0 1 {point(length - corner, height)} L{point(shoulder, height)} Z")
centre = place(hole_x, height / 2)
hole = (f"M{f(centre[0] + hole_radius)} {f(centre[1])} A{f(hole_radius)} {f(hole_radius)} 0 1 0 {f(centre[0] - hole_radius)} "
        f"{f(centre[1])} A{f(hole_radius)} {f(hole_radius)} 0 1 0 {f(centre[0] + hole_radius)} {f(centre[1])} Z")
note = "A photo that has tags (its mark in the grid): a tag, its point to the upper left. Drawn by sources/tag.py."
(out / "verso-tag-symbolic.svg").write_text(
    '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">\n'
    f"  <!-- {note} -->\n"
    f'  <path fill="#000000" fill-rule="evenodd" d="{body} {hole}"/>\n</svg>\n')
print("ok")
