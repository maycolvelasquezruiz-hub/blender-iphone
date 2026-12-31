source taller/cosas.sh
xcrun simctl spawn "$U" log show --style compact --start "2026-12-31 07:52:20" --end "2026-12-31 07:53:06" --predicate 'process == "Galeria" AND (subsystem CONTAINS[c] "coreimage" OR subsystem CONTAINS[c] "metal" OR eventMessage CONTAINS[c] "CoreImage" OR eventMessage CONTAINS "CIContext" OR eventMessage CONTAINS "GPU" OR eventMessage CONTAINS "Color" OR messageType == fault OR messageType == error)' > "$S/log.txt" 2>&1
wc -l "$S/log.txt"; tail -60 "$S/log.txt" | cut -c1-420
