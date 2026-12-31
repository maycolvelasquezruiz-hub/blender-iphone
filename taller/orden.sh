source taller/cosas.sh
rapida || exit 1
mirar 100 pestanas
COMO=build-for-testing compilar || exit 1
instalar || exit 1
toques testEditor testCompartir
