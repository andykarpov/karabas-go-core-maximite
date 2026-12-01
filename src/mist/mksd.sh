#!/bin/bash
# MAXIMITE.HD0 for the MiST: drive B: (a 16 MB FAT16 volume) with the files of sd/ (small BASIC checks + README.TXT).
#   mksd.sh   (needs mkfs.fat and mtools)
set -eu
cd "$(dirname "$0")"
rm -f MAXIMITE.HD0
mkfs.fat -C -F 16 -n MAXIMITE -i 4d415849 MAXIMITE.HD0 16384 >/dev/null
for f in sd/*; do mcopy -i MAXIMITE.HD0 -m "$f" ::; done
mdir -i MAXIMITE.HD0 ::
