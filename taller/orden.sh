source taller/cosas.sh
compilar || exit 1
instalar || exit 1
mirar 200 reemplazar | tail -9
grep "editor: opaca" "$S/consola.txt" | cut -c1-200
salidas | grep " r-"
for f in "$S"/salidas/r-*; do echo "$f" | sed 's#.*/##'; grep -c "hevc:2015:auxid:1" "$f"; done
