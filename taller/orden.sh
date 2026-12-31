source taller/cosas.sh
COMO=build-for-testing compilar || exit 1
bash taller/nuevo.sh; U=$(cat /tmp/u2) || exit 1
toques testRecorrido testCorto testCrear testEditorVideo testBajar
