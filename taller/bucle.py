"""Espera cambios en la rama, corre taller/orden.sh con cada uno y deja lo que salió en la rama taller-sal."""
import json
import os
import pathlib
import shutil
import subprocess
import time

RAMA, SALIDA = "galeria-taller", "taller-sal"
fin = time.time() + float(os.environ.get("MINUTOS", 300)) * 60


def git(*a, **k):
    return subprocess.run(["git", *a], capture_output=True, text=True, **k)


def entregar(sha, datos):
    sal = pathlib.Path("sal")
    sal.mkdir(exist_ok=True)
    (sal / "estado.json").write_text(json.dumps(datos, indent=1))
    env = dict(os.environ, GIT_INDEX_FILE="/tmp/indice-sal", GIT_AUTHOR_NAME="taller", GIT_AUTHOR_EMAIL="taller@users.noreply.github.com",
               GIT_COMMITTER_NAME="taller", GIT_COMMITTER_EMAIL="taller@users.noreply.github.com")
    pathlib.Path("/tmp/indice-sal").unlink(missing_ok=True)
    git("--work-tree=sal", "add", "-f", "-A", ".", env=env)
    arbol = git("write-tree", env=env).stdout.strip()
    c = git("commit-tree", arbol, "-m", "salida de " + sha[:8] + " [skip ci]", env=env).stdout.strip()
    for i in range(5):
        r = git("push", "-f", "origin", c + ":refs/heads/" + SALIDA)
        if r.returncode == 0:
            return
        print("no se pudo subir:", r.stderr[-300:], flush=True)
        time.sleep(4)


hecho = None
entregar("inicio", {"sha": "", "listo": True})
while time.time() < fin:
    r = git("ls-remote", "origin", "refs/heads/" + RAMA)
    sha = r.stdout.split()[0] if r.stdout.strip() else None
    if not sha or sha == hecho:
        time.sleep(3)
        continue
    hecho = sha
    git("fetch", "--depth", "1", "origin", RAMA)
    r = git("checkout", "-f", "--detach", sha)
    print("=====", time.strftime("%T"), sha[:8], r.stderr.strip().splitlines()[-1:], flush=True)
    shutil.rmtree("sal", ignore_errors=True)
    pathlib.Path("sal").mkdir()
    if pathlib.Path("taller/apagar.txt").exists():
        entregar(sha, {"sha": sha, "listo": True, "apagado": True})
        break
    t = time.time()
    with open("sal/orden.txt", "w") as f:
        try:
            codigo = subprocess.run(["bash", "taller/orden.sh"], stdout=f, stderr=subprocess.STDOUT, timeout=45 * 60).returncode
        except subprocess.TimeoutExpired:
            codigo = "demoró demasiado"
    print(pathlib.Path("sal/orden.txt").read_text()[-3000:], flush=True)
    for x in pathlib.Path("~/Library/Logs/DiagnosticReports").expanduser().glob("Galeria*.ips"):
        shutil.move(str(x), "sal/" + x.name)
    entregar(sha, {"sha": sha, "listo": True, "codigo": codigo, "segundos": round(time.time() - t)})
