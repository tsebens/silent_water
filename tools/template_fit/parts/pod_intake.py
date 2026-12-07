"""The dark intake on the front of each thruster pod's housing: a painted feature (paint_feature.py)."""
PAINT = "dark"
HOSTS = ["thruster_pod"]
SOLIDS = ["Housing"]
ZONE = {"centre": [1.81, 0.8, -1.13], "radius": 0.5}
MIRROR = False          # the port pod is a copy of the starboard pod and shares its map
LIGHTNESS_BELOW = 19    # the housing around the intake is shaded dark too; the intake itself is darker than this
