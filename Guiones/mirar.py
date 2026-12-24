#!/usr/bin/env python3
"""mirar.py <iPhone simulado> <carpeta> <segundos> <parte…>: abre la app en modo recorrido, guarda lo que cuenta y toma las fotos que pide."""

import pathlib
import subprocess
import sys
import threading
import time

U, sal, tope, partes = sys.argv[1], pathlib.Path(sys.argv[2]), float(sys.argv[3]), sys.argv[4:]
(sal / "fotos").mkdir(parents=True, exist_ok=True)
APP = "com.jairo.bajador"
datos = subprocess.run(["xcrun", "simctl", "get_app_container", U, APP, "data"], capture_output=True, text=True).stdout.strip()
p = subprocess.Popen(["xcrun", "simctl", "launch", "--console-pty", "--terminate-running-process", U, APP, "-sin-portapapeles", "-recorrido", *partes],
                     stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
guardia = threading.Timer(tope, lambda: subprocess.run(["xcrun", "simctl", "terminate", U, APP]))
guardia.start()
t = time.time()
fin = False


def carga():
    """Cada 15 s, quién está usando el procesador (los programas del iPhone simulado también salen)."""
    with open(sal / "carga.txt", "w") as g:
        while not fin and p.poll() is None:
            r = subprocess.run(["ps", "-Aceo", "pcpu,rss,comm", "-r"], capture_output=True, text=True).stdout.splitlines()[1:8]
            g.write("%6.0f  %s\n" % (time.time() - t, " | ".join(" ".join(x.split()) for x in r)))
            g.flush()
            time.sleep(15)


threading.Thread(target=carga, daemon=True).start()
with open(sal / "consola.txt", "w") as f:
    for linea in p.stdout:
        linea = linea.decode("utf-8", "replace").rstrip()
        f.write(f"{time.time() - t:7.1f} {linea}\n")
        f.flush()
        if "PRUEBAFOTO " in linea:
            n = linea.split("PRUEBAFOTO ", 1)[1].strip()
            subprocess.run(["xcrun", "simctl", "io", U, "screenshot", "--type=jpeg", str(sal / "fotos" / (n + ".jpg"))], capture_output=True)
            pathlib.Path(datos, "tmp", f"foto-{n}.ok").touch()
        elif "PRUEBA " in linea:
            print(f"{time.time() - t:6.0f} s  {linea}", flush=True)
            if linea.endswith("PRUEBA FIN"):
                fin = True
                break
guardia.cancel()
subprocess.run(["xcrun", "simctl", "terminate", U, APP], capture_output=True)
print("terminó el recorrido" if fin else "LA APP SE CERRÓ O NO TERMINÓ", flush=True)
sys.exit(0 if fin else 1)
