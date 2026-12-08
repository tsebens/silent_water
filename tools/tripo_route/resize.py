"""python resize.py <in.png> <out.png> <size>: a map scaled to size x size (Lanczos)."""
import sys
from PIL import Image
Image.open(sys.argv[1]).convert("RGB").resize((int(sys.argv[3]),) * 2, Image.LANCZOS).save(sys.argv[2])
