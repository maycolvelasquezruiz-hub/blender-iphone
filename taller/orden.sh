source taller/cosas.sh
compilar || exit 1
instalar || exit 1
mirar 200 reemplazar | tail -9
salidas | grep " r-"
for f in "$S"/salidas/r-*; do echo "$f" | sed 's#.*/##'; sips -g format -g hasAlpha -g pixelWidth -g pixelHeight "$f" | tail -4 | tr '\n' ' '; echo; done
