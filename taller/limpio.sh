#!/bin/bash
# Deja el iPhone simulado como nuevo, con las fotos de muestra.
xcrun simctl terminate "$U" com.jairo.galeria 2>/dev/null; xcrun simctl shutdown "$U"; xcrun simctl erase "$U"
P=~/Library/Developer/CoreSimulator/Devices/$U/data/Library/Preferences; mkdir -p "$P"
defaults write "$P/.GlobalPreferences.plist" AppleLanguages -array es-PE; defaults write "$P/.GlobalPreferences.plist" AppleLocale es_PE
xcrun simctl bootstatus "$U" -b | tail -1; date +%T; xcrun simctl ui "$U" appearance dark
xcrun simctl status_bar "$U" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularMode active --cellularBars 4 --wifiBars 3 2>/dev/null
xcrun simctl addmedia "$U" Pruebas/medios/*.jpg Pruebas/medios/*.mov && echo "como nuevo"
