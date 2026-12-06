"""The cinematic art (style_4_cinematic.png, 1376x768) traced by eye: outline of hull + dome + deck + duct, areas to
ignore (things on the art the model does not have), and landmarks. Pixel coordinates."""
OUTLINE = [(220,116),(400,108),(600,102),(770,104),(800,118),(850,111),(925,110),(975,125),(1025,157),(1060,190),
           (1095,228),(1125,265),(1147,310),(1160,360),(1162,400),(1157,440),(1145,475),(1125,505),(1100,530),
           (1065,550),(1025,556),(980,553),(940,565),(900,585),(850,612),(800,635),(750,645),(700,640),(650,625),
           (600,600),(575,592),(550,575),(525,550),(500,510),(475,475),(450,445),(425,420),(400,397),(375,377),
           (350,360),(325,345),(300,340),(275,339),(250,330),(215,300),(202,250),(207,200),(225,165),(222,152)]
IGNORE = [
    [(600,60),(790,60),(790,106),(600,104)],                       # hatch housing and antenna on the roof
    [(600,598),(980,552),(1100,560),(1100,768),(600,768)],         # pods, skids and lamps under the belly
]
LANDMARKS = {
    "side_cut": (892, 400),                      # where the dome opening's edge crosses the starboard widest line
    "bay": {"centre": (647, 321), "width": 195, "height": 248},   # outer edge of the round side bay's orange ring
    "duct_rim": {"left": 202, "centre_y": 250, "height": 184},    # the duct's aft rim
}

# The starboard side thruster (the pod in the round side bay), outline only: nozzle, body and intake lip, without the
# mount frame behind it.
THRUSTER_OUTLINE = [(458,285),(462,272),(475,268),(492,266),(500,264),(517,262),(550,259),(580,257),(620,261),(650,266),
                    (672,271),(684,285),(688,320),(684,352),(672,368),(655,371),(605,370),(555,360),(520,351),(505,347),
                    (490,346),(470,340),(458,325),(455,305)]
THRUSTER_LANDMARKS = {
    "intake": {"centre": (668, 320), "width": 42, "height": 104},   # the intake lip's outer edge
    "nozzle_left": 455,                                             # aft end of the nozzle
    "collar_x": 505,                                                # where the nozzle meets the body, along the top edge
}

# The thruster's mount: the round bay in the starboard flank (orange ring, dark recess) and the rectangular yoke
# frame round the pod. Extremes and corners read off the art; parts hidden by the pod are left out.
MOUNT_LANDMARKS = {
    "ring_outer": {"left": 547.5, "right": 744.0, "top": 195.5, "bottom": 445.5,
                   # where those extremes sit along the other axis (the ring's tilt); left is half hidden, so rougher
                   "left_at_y": 355.0, "right_at_y": 296.0, "top_at_x": 642.0, "bottom_at_x": 629.0},
    "ring_inner": {"right": 717.5, "top": 212.0, "bottom": 420.0},
    "frame": {"aft_top": (574.0, 245.5), "fwd_top": (697.0, 257.0), "fwd_bottom": (680.0, 391.0), "aft_bottom": (561.0, 372.0)},
}
