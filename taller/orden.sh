source taller/cosas.sh
xcrun simctl status_bar "$U" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularMode active --cellularBars 4 --wifiBars 3
xcrun simctl ui "$U" appearance dark
motor && /tmp/xcodegen/bin/xcodegen generate > "$S/xcodegen.log" 2>&1
verdadera testBajar testEditor testCorto
