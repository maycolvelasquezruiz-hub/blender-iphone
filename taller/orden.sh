source taller/cosas.sh
rapida || exit 1
python3 -u taller/dyld.py "$U" $APP "$S/dyld.txt"
otool -L build/rap/Build/Products/Release-iphonesimulator/Galeria.app/Galeria | awk '{print $1}'
ls -l build/rap/Build/Products/Release-iphonesimulator/Galeria.app | head -40
