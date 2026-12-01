#!/bin/bash
# MAXIMITE.HD0 for the MiST: drive B: (a 16 MB FAT16 volume) with the files of sd/ (small BASIC checks + README.TXT,
# CR LF line ends as on the Maximite).
#   mksd.sh   (needs mkfs.fat and mtools)
set -eu
cd "$(dirname "$0")"
rm -f MAXIMITE.HD0
mkfs.fat -C -F 16 -n MAXIMITE -i 4d415849 MAXIMITE.HD0 16384 >/dev/null
T=$(mktemp -d); trap 'rm -r -- "${T:?}"' EXIT
for f in sd/*; do sed 's/\r$//; s/$/\r/' "$f" > "$T/${f#sd/}"; mcopy -i MAXIMITE.HD0 -m "$T/${f#sd/}" ::; done
mdir -i MAXIMITE.HD0 ::
