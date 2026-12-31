source taller/cosas.sh
xcrun simctl status_bar "$U" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularMode active --cellularBars 4 --wifiBars 3
xcrun simctl ui "$U" appearance dark
COMO=build-for-testing compilar || exit 1
toques testBajar testCompartir testRecorrido
rapida
mirar 400 llenar
mirar 300 fluidez
mirar 300 pestanas
