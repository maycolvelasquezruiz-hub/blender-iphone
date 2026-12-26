// Saca los datos del juego de los archivos .zip. C puro, para poder probarlo también fuera del iPhone.
#include "sacar.h"
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#include <zlib.h>

typedef struct { const uint8_t *b; size_t n; int fd; const uint8_t *ind; uint32_t cuantos; } zip_t;
typedef struct { const char *nombre; uint16_t largo, metodo; uint32_t crc, chico, grande, sitio; } ficha_t;
typedef struct { zip_t z; ficha_t *f; const char *destino; _Atomic uint64_t *hecho; atomic_uint sig; atomic_int fallo; } obra_t;

static uint16_t n2(const uint8_t *p) { return (uint16_t)(p[0] | p[1] << 8); }
static uint32_t n4(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }

static void cerrar(zip_t *z) { if (z->b) munmap((void *)z->b, z->n); if (z->fd >= 0) close(z->fd); }

static ficha_t *abrir(const char *ruta, zip_t *z) {
    struct stat s; memset(z, 0, sizeof *z); z->fd = open(ruta, O_RDONLY);
    if (z->fd < 0 || fstat(z->fd, &s) || s.st_size < 22) { cerrar(z); return NULL; }
    z->n = (size_t)s.st_size; z->b = mmap(NULL, z->n, PROT_READ, MAP_PRIVATE, z->fd, 0);
    if (z->b == MAP_FAILED) { z->b = NULL; cerrar(z); return NULL; }
    size_t f = z->n - 22, tope = z->n > 65557 ? z->n - 65557 : 0;
    while (f > tope && n4(z->b + f) != 0x06054b50) f--;
    if (n4(z->b + f) != 0x06054b50) { cerrar(z); return NULL; }
    z->cuantos = n2(z->b + f + 10); size_t p = n4(z->b + f + 16);
    ficha_t *r = calloc(z->cuantos + 1, sizeof *r);
    for (uint32_t i = 0; i < z->cuantos; i++) {
        if (p + 46 > z->n || n4(z->b + p) != 0x02014b50) { free(r); cerrar(z); return NULL; }
        const uint8_t *c = z->b + p; r[i] = (ficha_t){(const char *)c + 46, n2(c + 28), n2(c + 10), n4(c + 16), n4(c + 20), n4(c + 24), n4(c + 42)};
        p += 46 + (size_t)n2(c + 28) + n2(c + 30) + n2(c + 32);
        if (p > z->n || (uint64_t)r[i].sitio + 30 + r[i].chico > z->n) { free(r); cerrar(z); return NULL; }
    }
    return r;
}

uint64_t zip_tamano(const char *ruta) {
    zip_t z; ficha_t *f = abrir(ruta, &z); if (!f) return 0;
    uint64_t t = 0; for (uint32_t i = 0; i < z.cuantos; i++) t += f[i].grande;
    free(f); cerrar(&z); return t;
}

static void carpetas(char *ruta, size_t desde) {
    for (char *p = ruta + desde + 1; *p; p++) if (*p == '/') { *p = 0; mkdir(ruta, 0755); *p = '/'; }
}

static int uno(obra_t *o, const ficha_t *f, z_stream *s, uint8_t *tmp, size_t cap) {
    char ruta[2048]; size_t d = strlen(o->destino);
    if (!f->largo || f->largo + d + 8 > sizeof ruta || f->nombre[0] == '/') return 1;
    memcpy(ruta, o->destino, d); ruta[d] = '/'; memcpy(ruta + d + 1, f->nombre, f->largo); ruta[d + 1 + f->largo] = 0;
    if (strstr(ruta + d, "/../") || f->nombre[f->largo - 1] == '/') return f->nombre[f->largo - 1] == '/' ? 0 : 1;
    const uint8_t *c = o->z.b + f->sitio; if (n4(c) != 0x04034b50) return 1;
    size_t ini = (size_t)f->sitio + 30 + n2(c + 26) + n2(c + 28); if (ini + f->chico > o->z.n) return 1;
    struct stat q; if (!stat(ruta, &q) && (uint64_t)q.st_size == f->grande) { atomic_fetch_add(o->hecho, f->grande); return 0; }
    int fd = open(ruta, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0 && errno == ENOENT) { carpetas(ruta, d); fd = open(ruta, O_WRONLY | O_CREAT | O_TRUNC, 0644); }
    if (fd < 0) return 2;
    int mal = 0; uint32_t crc = 0; uint64_t t = 0;
    if (f->metodo == 0) {
        for (size_t k = 0; k < f->chico && !mal; ) { size_t m = f->chico - k < cap ? f->chico - k : cap; if (write(fd, o->z.b + ini + k, m) != (ssize_t)m) mal = 2; crc = (uint32_t)crc32(crc, o->z.b + ini + k, (uInt)m); k += m; t += m; }
    } else if (f->metodo == 8) {
        inflateReset(s); s->next_in = (Bytef *)(o->z.b + ini); s->avail_in = f->chico; int e = Z_OK;
        while (e == Z_OK && !mal) {
            s->next_out = tmp; s->avail_out = (uInt)cap; e = inflate(s, Z_NO_FLUSH);
            if (e != Z_OK && e != Z_STREAM_END) { mal = 1; break; }
            size_t m = cap - s->avail_out; if (m && write(fd, tmp, m) != (ssize_t)m) mal = 2;
            crc = (uint32_t)crc32(crc, tmp, (uInt)m); t += m; if (!m && e == Z_OK) { mal = 1; }
        }
    } else mal = 1;
    if (close(fd)) mal = mal ? mal : 2;
    if (!mal && (t != f->grande || crc != f->crc)) mal = 1;
    if (mal) unlink(ruta); else atomic_fetch_add(o->hecho, f->grande);
    return mal;
}

static void *obrero(void *x) {
    obra_t *o = x; size_t cap = 1 << 18; uint8_t *tmp = malloc(cap); z_stream s; memset(&s, 0, sizeof s); inflateInit2(&s, -15);
    for (;;) {
        uint32_t i = atomic_fetch_add(&o->sig, 1); if (i >= o->z.cuantos || atomic_load(&o->fallo)) break;
        int e = uno(o, o->f + i, &s, tmp, cap); if (e) atomic_store(&o->fallo, e);
    }
    inflateEnd(&s); free(tmp); return NULL;
}

int zip_sacar(const char *ruta, const char *destino, _Atomic uint64_t *hecho) {
    obra_t o; memset(&o, 0, sizeof o); o.f = abrir(ruta, &o.z); if (!o.f) return 1;
    o.destino = destino; o.hecho = hecho; mkdir(destino, 0755);
    pthread_t h[4]; for (int i = 0; i < 4; i++) pthread_create(h + i, NULL, obrero, &o);
    for (int i = 0; i < 4; i++) pthread_join(h[i], NULL);
    free(o.f); cerrar(&o.z); return atomic_load(&o.fallo);
}
