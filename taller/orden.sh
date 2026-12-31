source taller/cosas.sh
compilar || exit 1
instalar || exit 1
mirar 200 reemplazar
grep -v "PRUEBA\|unrecognised" "$S/consola.txt" | cut -c1-700 | tail -40
