source taller/cosas.sh
rapida || exit 1
python3 -u taller/abrir.py "$U" "$S"
cp "$(datos)/Library/Application Support/Inicio/"*.jpg "$S/"
ls -l "$S"/*.jpg
