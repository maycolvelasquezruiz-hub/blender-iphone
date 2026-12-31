source taller/cosas.sh
COMO=build-for-testing compilar || exit 1
rapida || exit 1
python3 -u taller/abrir.py "$U" "$S"
mirar 400 llenar fluidez
python3 -u taller/abrir.py "$U" "$S"
