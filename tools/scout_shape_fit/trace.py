# Silhouette traced by eye from concept/scout_side_profile.png (1376x768), checked against the pixel grid.
# Each row: image x, roof y, keel y (pixels, y down). Hull only: no antenna, arm, duct or diver.
TRACE = [
    (265, 225, 490),   # dome ring
    (300, 160, 505),
    (350, 140, 538),
    (400, 128, 552),
    (500, 126, 570),
    (600, 122, 578),   # deepest
    (700, 125, 572),
    (780, 135, 550),
    (820, 163, 525),   # roof steps down aft of the roof hump
    (860, 163, 492),
    (900, 164, 455),
    (950, 166, 422),
    (1000, 170, 397),
    (1065, 180, 370),  # tail end, duct ring
]
X_BOW, X_STERN = 200, 1218     # dome front, duct lip
Y_TOP, Y_KEEL = 122, 578
HEIGHT_M = 6.0
S = HEIGHT_M / (Y_KEEL - Y_TOP)
XC = (X_BOW + X_STERN) / 2
YC = (Y_TOP + Y_KEEL) / 2
def z(px): return round((px - XC) * S, 2)
def y(py): return round((YC - py) * S, 2)
if __name__ == "__main__":
    print("m/px", S, "length", (X_STERN - X_BOW) * S, "hull to duct", (1065 - X_BOW) * S)
    for x, t, b in TRACE: print(z(x), y(t), y(b))
    print("dome: front z", z(200), "diam", (490 - 225) * S, "centre y", y(358))
    print("duct: z", z(1070), z(1218), "centre y", y(272), "diam", 200 * S)
