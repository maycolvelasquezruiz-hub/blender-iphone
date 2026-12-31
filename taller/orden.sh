source taller/cosas.sh
compilar || exit 1
instalar || exit 1
if [ ! -f /tmp/grandes.ok ]; then
  mkdir -p /tmp/g; for i in 1011 1015 1025 1043 1074; do curl -sSL -m 60 -o /tmp/g/p$i.jpg "https://picsum.photos/id/$i/4032/3024.jpg"; done
  xcrun simctl addmedia "$U" /tmp/g/*.jpg && touch /tmp/grandes.ok
fi
mirar 700 borrador crear video
salidas
