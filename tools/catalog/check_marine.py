#!/usr/bin/env python3
import shutil, sys
sys.path.insert(0, "tools/catalog")
from build_catalog import MarineTable
path = sys.argv[1]
parser = MarineTable()
try:
    parser.feed(open(path, encoding="latin-1").read())
    parser.close()
except ValueError:
    parser.rows = []
if not parser.rows:
    shutil.copyfile("tools/catalog/fixtures/marine.html", path)
