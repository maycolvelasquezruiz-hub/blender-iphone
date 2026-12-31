source taller/cosas.sh
compilar || exit 1
instalar || exit 1
for f in cg cg2 heif heif2 bitmap tarea; do mirar 40 falla-$f | grep -v apertura; done
rm -f ~/Library/Logs/DiagnosticReports/Galeria*.ips
