#include "Relleno.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

// Medio lado del pedacito que se compara: 7×7 puntos, saltando de a uno.
#define P 3

static uint32_t azar(uint32_t *s) { uint32_t x = *s; x ^= x << 13; x ^= x >> 17; x ^= x << 5; return *s = x; }

static inline int difer(const uint8_t *a, int n, int x, int y, int u, int v, int tope) {
    int d = 0;
    for (int j = -P; j <= P; j++) {
        const uint8_t *p = a + ((y + j) * n + x - P) * 4, *q = a + ((v + j) * n + u - P) * 4;
        for (int i = 0; i < 2 * P + 1; i++, p += 4, q += 4) {
            int b = p[0] - q[0], g = p[1] - q[1], r = p[2] - q[2];
            d += b * b + 2 * g * g + r * r;
        }
        if (d >= tope) return d;
    }
    return d;
}

/// Busca, para cada punto del hueco, el lugar sano que más se le parece (PatchMatch).
static int buscar(const uint8_t *a, const uint8_t *hueco, int n, int16_t *campo) {
    uint8_t *sano = malloc((size_t)n * n);
    int *lista = malloc(sizeof(int) * n * n), *fuente = malloc(sizeof(int) * n * n), *costo = malloc(sizeof(int) * n * n);
    int nl = 0, nf = 0, bien = 0;
    if (!sano || !lista || !fuente || !costo) goto fin;
    for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) {
        int ok = x >= P && y >= P && x < n - P && y < n - P;
        if (ok) for (int j = -P; j <= P && ok; j++) for (int i = -P; i <= P; i++) if (hueco[(y + j) * n + x + i]) { ok = 0; break; }
        sano[y * n + x] = (uint8_t)ok;
        if (ok) fuente[nf++] = y * n + x;
        if (hueco[y * n + x] && x >= P && y >= P && x < n - P && y < n - P) lista[nl++] = y * n + x;
    }
    memset(campo, 0, sizeof(int16_t) * 2 * n * n);
    if (nl == 0 || nf < 200) goto fin;
    uint32_t s = 2463534242u;
    for (int k = 0; k < nl; k++) {
        int p = lista[k], x = p % n, y = p / n, mejor = 1 << 30, u0 = 0, v0 = 0;
        for (int i = 0; i < 6; i++) {
            int f = fuente[azar(&s) % (uint32_t)nf], u = f % n, v = f / n, d = difer(a, n, x, y, u, v, mejor);
            if (d < mejor) { mejor = d; u0 = u; v0 = v; }
        }
        campo[p * 2] = (int16_t)(u0 - x); campo[p * 2 + 1] = (int16_t)(v0 - y); costo[p] = mejor;
    }
    for (int vuelta = 0; vuelta < 6; vuelta++) {
        int paso = vuelta % 2 ? -1 : 1;
        for (int k = paso > 0 ? 0 : nl - 1; k >= 0 && k < nl; k += paso) {
            int p = lista[k], x = p % n, y = p / n, mejor = costo[p];
            int dx = campo[p * 2], dy = campo[p * 2 + 1];
            int cerca[2] = { p - paso, p - paso * n };
            for (int i = 0; i < 2; i++) {
                int q = cerca[i];
                if (q < 0 || q >= n * n || !hueco[q]) continue;
                int u = x + campo[q * 2], v = y + campo[q * 2 + 1];
                if (u < P || v < P || u >= n - P || v >= n - P || !sano[v * n + u]) continue;
                int d = difer(a, n, x, y, u, v, mejor);
                if (d < mejor) { mejor = d; dx = u - x; dy = v - y; }
            }
            for (int r = n / 2; r >= 1; r /= 2) {
                int u = x + dx + (int)(azar(&s) % (uint32_t)(2 * r + 1)) - r, v = y + dy + (int)(azar(&s) % (uint32_t)(2 * r + 1)) - r;
                if (u < P || v < P || u >= n - P || v >= n - P || !sano[v * n + u]) continue;
                int d = difer(a, n, x, y, u, v, mejor);
                if (d < mejor) { mejor = d; dx = u - x; dy = v - y; }
            }
            campo[p * 2] = (int16_t)dx; campo[p * 2 + 1] = (int16_t)dy; costo[p] = mejor;
        }
    }
    bien = 1;
fin:
    free(sano); free(lista); free(fuente); free(costo);
    return bien;
}

/// Lee una imagen chica agrandada con una curva suave (Catmull-Rom).
static void leer(const uint8_t *a, int n, float x, float y, float s[3]) {
    x -= 0.5f; y -= 0.5f;
    int ix = (int)floorf(x), iy = (int)floorf(y);
    float fx = x - ix, fy = y - iy, wx[4], wy[4];
    wx[0] = fx * (-0.5f + fx * (1 - 0.5f * fx)); wx[1] = 1 + fx * fx * (-2.5f + 1.5f * fx);
    wx[2] = fx * (0.5f + fx * (2 - 1.5f * fx)); wx[3] = fx * fx * (-0.5f + 0.5f * fx);
    wy[0] = fy * (-0.5f + fy * (1 - 0.5f * fy)); wy[1] = 1 + fy * fy * (-2.5f + 1.5f * fy);
    wy[2] = fy * (0.5f + fy * (2 - 1.5f * fy)); wy[3] = fy * fy * (-0.5f + 0.5f * fy);
    float r = 0, g = 0, b = 0;
    for (int j = 0; j < 4; j++) {
        int v = iy + j - 1; v = v < 0 ? 0 : v >= n ? n - 1 : v;
        for (int i = 0; i < 4; i++) {
            int u = ix + i - 1; u = u < 0 ? 0 : u >= n ? n - 1 : u;
            const uint8_t *p = a + (v * n + u) * 4;
            float w = wx[i] * wy[j];
            b += p[0] * w; g += p[1] * w; r += p[2] * w;
        }
    }
    s[0] = r / 255; s[1] = g / 255; s[2] = b / 255;
}

static float leer1(const float *a, int n, float x, float y) {
    x = fminf(fmaxf(x - 0.5f, 0), n - 1.001f); y = fminf(fmaxf(y - 0.5f, 0), n - 1.001f);
    int ix = (int)x, iy = (int)y; float fx = x - ix, fy = y - iy;
    const float *p = a + iy * n + ix;
    int dx = ix + 1 < n, dy = iy + 1 < n ? n : 0;
    return (p[0] * (1 - fx) + p[dx] * fx) * (1 - fy) + (p[dy] * (1 - fx) + p[dy + dx] * fx) * fy;
}

static float lineal(float x) { return x <= 0.04045f ? fmaxf(x, 0) / 12.92f : powf((x + 0.055f) / 1.055f, 2.4f); }

int rellenar(const Relleno *r) {
    int n = r->n, t = r->t;
    size_t nn = (size_t)n * n;
    uint8_t *junta = malloc(nn * 4);
    int16_t *campo = malloc(nn * 4);
    float *borde = malloc(nn * sizeof(float)), *paso = malloc(nn * sizeof(float));
    int bien = 0;
    if (!junta || !campo || !borde || !paso) goto fin;
    memset(campo, 0, nn * 4);

    // El borde del hueco se funde con la foto en unos pocos puntos.
    for (size_t i = 0; i < nn; i++) borde[i] = r->hueco[i] ? 1.0f : 0.0f;
    for (int v = 0; v < 2; v++) {
        for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) {
            float s = 0;
            for (int k = -2; k <= 2; k++) { int u = x + k; s += borde[y * n + (u < 0 ? 0 : u >= n ? n - 1 : u)]; }
            paso[y * n + x] = s / 5;
        }
        for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) {
            float s = 0;
            for (int k = -2; k <= 2; k++) { int u = y + k; s += paso[(u < 0 ? 0 : u >= n ? n - 1 : u) * n + x]; }
            borde[y * n + x] = s / 5;
        }
    }
    // Se queda del lado de adentro: afuera del hueco la foto no se toca.
    for (size_t i = 0; i < nn; i++) { float b = (borde[i] - 0.5f) * 2; borde[i] = b < 0 ? 0 : b * b * (3 - 2 * b); }

    for (size_t i = 0; i < nn; i++) memcpy(junta + i * 4, (r->hueco[i] ? r->hecho : r->antes) + i * 4, 4);
    float k = (float)n / t;
    int textura = r->textura && t > n * 1.15f && buscar(junta, r->hueco, n, campo);

    for (int y = 0; y < t; y++) for (int x = 0; x < t; x++) {
        float cx = (x + 0.5f) * k, cy = (y + 0.5f) * k;
        float a = leer1(borde, n, cx, cy);
        float *s = r->sale + ((size_t)y * t + x) * 4, *h = r->saleHdr ? r->saleHdr + ((size_t)y * t + x) * 4 : NULL;
        if (a <= 0.001f) { memset(s, 0, 16); if (h) memset(h, 0, 16); continue; }
        float c[3];
        leer(r->hecho, n, cx, cy, c);
        if (textura) {
            int px = (int)cx, py = (int)cy; size_t p = (size_t)py * n + px;
            int dx = campo[p * 2], dy = campo[p * 2 + 1];
            if (dx || dy) {
                int u = x + (int)lrintf(dx / k), v = y + (int)lrintf(dy / k);
                if (u >= 0 && v >= 0 && u < t && v < t) {
                    float d[3];
                    leer(r->antes, n, (u + 0.5f) * k, (v + 0.5f) * k, d);
                    const float *g = r->grande + ((size_t)v * t + u) * 4;
                    for (int i = 0; i < 3; i++) { float e = g[i] - d[i]; c[i] += fminf(fmaxf(e, -0.16f), 0.16f); }
                }
            }
        }
        for (int i = 0; i < 3; i++) { c[i] = fminf(fmaxf(c[i], 0), 1); s[i] = c[i] * a; }
        s[3] = a;
        if (h) {
            float b = leer1(r->brillo, r->m, (x + 0.5f) * r->m / t, (y + 0.5f) * r->m / t);
            for (int i = 0; i < 3; i++) h[i] = lineal(c[i]) * b * a;
            h[3] = a;
        }
    }
    bien = 1;
fin:
    free(junta); free(campo); free(borde); free(paso);
    return bien;
}
