source taller/cosas.sh
COMO=build-for-testing compilar || exit 1
instalar || exit 1
mirar 200 hdr
salidas > /dev/null
toques testEditor
