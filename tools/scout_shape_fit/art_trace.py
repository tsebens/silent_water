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
