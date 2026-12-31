source taller/cosas.sh
compilar || exit 1
instalar || exit 1
mirar 200 reemplazar
grep -v "PRUEBA\|unrecognised" "$S/consola.txt" | cut -c1-700 | tail -40
salidas | grep " r-"
for f in "$S"/salidas/r-*; do sips -g all "$f" | grep -E "format:|pixel|hasAlpha|profile|space"; done
rm -f "$S"/salidas/[kvh]*
