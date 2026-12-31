source taller/cosas.sh
compilar || exit 1
bash taller/limpio.sh
instalar || exit 1
D=$(datos); mkdir -p "$D/Documents/Música"; cp Pruebas/sonidos/demo* "$D/Documents/Música/"
mirar 400 galeria inicio musica
