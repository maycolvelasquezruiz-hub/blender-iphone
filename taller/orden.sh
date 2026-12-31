source taller/cosas.sh
mkdir -p "$S/caidas"
ls -lt ~/Library/Logs/DiagnosticReports/ | head -20
for f in $(ls -t ~/Library/Logs/DiagnosticReports/*.ips 2>/dev/null | head -6); do cp "$f" "$S/caidas/"; done
