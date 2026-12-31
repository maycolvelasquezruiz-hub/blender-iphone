#!/usr/bin/env python3
"""dyld.py <iPhone simulado> <app> <salida>: en qué se va el tiempo antes de que empiece la app."""
import os, subprocess, sys, threading, time
U, APP, sal = sys.argv[1:4]
e = dict(os.environ, SIMCTL_CHILD_DYLD_PRINT_LIBRARIES="1", SIMCTL_CHILD_DYLD_PRINT_INITIALIZERS="1")
for vez in range(3):
    subprocess.run(["xcrun", "simctl", "terminate", U, APP], capture_output=True); time.sleep(1.5)
    t = time.time(); r = []
    p = subprocess.Popen(["xcrun", "simctl", "launch", "--console-pty", U, APP], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=e)
    def leer():
        for l in p.stdout: r.append((time.time() - t, l.decode("utf-8", "replace").rstrip()))
    threading.Thread(target=leer, daemon=True).start()
    time.sleep(9)
    subprocess.run(["xcrun", "simctl", "terminate", U, APP], capture_output=True)
    with open(sal, "w") as f:
        for a, l in r: f.write(f"{a*1000:7.0f} {l}\n")
    lib = [a for a, l in r if ".dylib" in l or ".framework" in l]
    ini = [a for a, l in r if "initializer" in l]
    print(f"vez {vez+1}: {len(r)} líneas; primera librería {lib[0]*1000:.0f} ms, última {lib[-1]*1000:.0f} ms; " if lib else "sin datos", f"primer inicio {ini[0]*1000:.0f}, último {ini[-1]*1000:.0f}" if ini else "", flush=True)
    for a, l in r:
        if "PRUEBA" in l: print(f"   {a*1000:6.0f} {l[:120]}")
    antes = 0
    for a, l in r:
        if a - antes > 0.08: print(f"   salto de {(a-antes)*1000:.0f} ms antes de: {l[:170]}")
        antes = a
