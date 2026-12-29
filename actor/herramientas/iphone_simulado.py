#!/usr/bin/env python3
"""Crea un iPhone simulado parecido al de la entrega y dice su identificador."""
import json
import subprocess
import sys

r = [x for x in json.loads(subprocess.check_output(["xcrun", "simctl", "list", "runtimes", "-j"]))["runtimes"] if x["isAvailable"] and x["platform"] == "iOS"]
r.sort(key=lambda x: [int(n) for n in x["version"].split(".")], reverse=True)
for aparato in ("iPhone 13 Pro Max", "iPhone 14 Plus", "iPhone 12 Pro Max", "iPhone 17 Pro Max", "iPhone 17"):
    for x in r:
        p = subprocess.run(["xcrun", "simctl", "create", "prueba", aparato, x["identifier"]], capture_output=True, text=True)
        if p.returncode == 0:
            print(aparato, x["version"], file=sys.stderr)
            print(p.stdout.strip())
            sys.exit()
sys.exit("No hay iPhone simulado")
