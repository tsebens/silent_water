"""Small shared solids for the part scripts. Sub frame, metres: bow -Z, +X starboard, Y up."""
import build123d as bd

LOW = (bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN)
UP = bd.Rot(-90, 0, 0)              # turns a shape built along +Z to stand along +Y


def post(x: float, y0: float, z: float, r: float, y1: float) -> bd.Shape:
    """A round post standing from y0 to y1."""
    return bd.Pos(x, y0, z) * UP * bd.Cylinder(r, max(y1 - y0, 0.01), align=LOW)


def slab(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float) -> bd.Shape:
    """An axis-aligned block between two corners."""
    return bd.Pos((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2) * bd.Box(max(x1 - x0, 0.01), max(y1 - y0, 0.01), max(z1 - z0, 0.01))


def flank_block(x_out: float, y_mid: float, z_mid: float, length: float, height: float, yaw_deg: float, depth: float = 0.5) -> bd.Shape:
    """A block lying on the hull's flank: its outboard face is centred on the point given and turned by yaw about Y
    to follow the hull; it runs `depth` inboard, into the hull."""
    box = bd.Box(depth, height, length, align=(bd.Align.MAX, bd.Align.CENTER, bd.Align.CENTER))
    return bd.Pos(x_out, y_mid, z_mid) * bd.Rot(0, yaw_deg, 0) * box
