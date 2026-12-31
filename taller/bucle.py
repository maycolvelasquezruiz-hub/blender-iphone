"""Espera cambios en la rama, corre taller/orden.sh con cada uno y deja lo que salió en la rama taller-sal.
Cada tanto deja también lo que va saliendo. Si llega un cambio con [cortar], corta lo que esté haciendo."""
import json
import os
import pathlib
import shutil
import signal
import subprocess
import time

RAMA, SALIDA = "galeria-taller", "taller-sal"
fin = time.time() + float(os.environ.get("MINUTOS", 300)) * 60


def git(*a, **k):
    try:
        return subprocess.run(["git", *a], capture_output=True, text=True, timeout=90, **k)
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(a, 1, "", "demoró")


def cabeza():
    r = git("ls-remote", "origin", "refs/heads/" + RAMA)
    return r.stdout.split()[0] if r.stdout.strip() else None


def entregar(sha, datos):
    sal = pathlib.Path("sal")
    sal.mkdir(exist_ok=True)
    (sal / "estado.json").write_text(json.dumps(dict(datos, sha=sha), indent=1))
    env = dict(os.environ, GIT_INDEX_FILE="/tmp/indice-sal", GIT_AUTHOR_NAME="taller", GIT_AUTHOR_EMAIL="taller@users.noreply.github.com",
               GIT_COMMITTER_NAME="taller", GIT_COMMITTER_EMAIL="taller@users.noreply.github.com")
    pathlib.Path("/tmp/indice-sal").unlink(missing_ok=True)
    git("--work-tree=sal", "add", "-f", "-A", ".", env=env)
    arbol = git("write-tree", env=env).stdout.strip()
    c = git("commit-tree", arbol, "-m", "salida de " + sha[:8] + " [skip ci]", env=env).stdout.strip()
    for _ in range(5):
        r = git("push", "-f", "origin", c + ":refs/heads/" + SALIDA)
        if r.returncode == 0:
            return
        print("no se pudo subir:", r.stderr[-300:], flush=True)
        time.sleep(4)


def correr(sha, tope):
    t = time.time()
    with open("sal/orden.txt", "w") as f:
        p = subprocess.Popen(["bash", "taller/orden.sh"], stdout=f, stderr=subprocess.STDOUT, start_new_session=True)
        ultimo, miro = time.time(), time.time()
        while True:
            try:
                return p.wait(timeout=2), round(time.time() - t)
            except subprocess.TimeoutExpired:
                pass
            corta = time.time() - t > tope
            if time.time() - miro > 8:
                miro = time.time()
                h = cabeza()
                if h and h != sha:
                    git("fetch", "--depth", "1", "origin", RAMA)
                    corta = corta or "[cortar]" in git("log", "-1", "--format=%B", h).stdout
            if corta:
                for x in (signal.SIGTERM, signal.SIGKILL):
                    try:
                        os.killpg(p.pid, x)
                    except (ProcessLookupError, PermissionError):
                        pass
                    time.sleep(3)
                return "cortado", round(time.time() - t)
            if time.time() - ultimo > 40:
                ultimo = time.time()
                f.flush()
                entregar(sha, {"listo": False, "segundos": round(time.time() - t)})


hecho = None
entregar("inicio", {"listo": True})
while time.time() < fin:
    sha = cabeza()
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
        entregar(sha, {"listo": True, "apagado": True})
        break
    codigo, segundos = correr(sha, 45 * 60)
    print(pathlib.Path("sal/orden.txt").read_text(errors="replace")[-3000:], flush=True)
    for x in pathlib.Path("~/Library/Logs/DiagnosticReports").expanduser().glob("Galeria*.ips"):
        shutil.move(str(x), "sal/" + x.name)
    entregar(sha, {"listo": True, "codigo": codigo, "segundos": segundos})
