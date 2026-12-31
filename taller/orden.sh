source taller/cosas.sh
COMO=build-for-testing compilar || exit 1
instalar || exit 1
toques testEditor testRecorrido testCorto
