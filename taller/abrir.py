#!/usr/bin/env python3
"""abrir.py <iPhone simulado> <carpeta>: mide cuánto demora en verse la galería, y lo graba en video."""
import pathlib, signal, subprocess, sys, threading, time

U, sal = sys.argv[1], pathlib.Path(sys.argv[2])
APP = "com.jairo.galeria"
sim = lambda *a: subprocess.run(["xcrun", "simctl", *a], capture_output=True, text=True)


def abrir(*mas):
    lineas, t = [], time.time()
    p = subprocess.Popen(["xcrun", "simctl", "launch", "--console-pty", "--terminate-running-process", U, APP, *mas], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

    def leer():
        for l in p.stdout:
            l = l.decode("utf-8", "replace").rstrip()
            if "PRUEBA" in l:
                lineas.append((time.time() - t, l.split("PRUEBA ", 1)[-1]))

    threading.Thread(target=leer, daemon=True).start()
    return p, lineas


def hasta(lineas, que, s):
    fin = time.time() + s
    while time.time() < fin:
        if any(q in x for _, x in lineas for q in que):
            return True
        time.sleep(0.05)
    return False


def fuera(lineas):
    time.sleep(3)
    sim("launch", U, "com.apple.Preferences")
    bien = hasta(lineas, ["vistazo guardado", "sin vistazo"], 15)
    time.sleep(1)
    sim("terminate", U, APP)
    return bien


p, l = abrir()
hasta(l, ["fotos en pantalla", "cuadrícula lista"], 30)
fuera(l)
print("primera vez:", *[x for _, x in l], sep="\n   ", flush=True)
for n in (1, 2, 3):
    time.sleep(2)
    g = subprocess.Popen(["xcrun", "simctl", "io", U, "recordVideo", "--codec=h264", "--force", str(sal / f"abre{n}.mov")], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) if n == 3 else None
    time.sleep(2.5 if g else 0.2)
    p, l = abrir()
    hasta(l, ["fotos en pantalla"], 30)
    time.sleep(1.5)
    if g:
        g.send_signal(signal.SIGINT)
        g.wait()
    fuera(l)
    print(f"vez {n + 1}:", *[x for _, x in l], sep="\n   ", flush=True)
