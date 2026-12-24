#import <Foundation/Foundation.h>
#import <JavaScriptCore/JavaScriptCore.h>
#include <Python.h>

#include "Convertir.h"
#include "MotorPy.h"

static AvisosMotor losAvisos;

// ---------------------------------------------------------------- lo que Python le puede pedir a la app

static PyObject *pAvance(PyObject *yo, PyObject *a) {
    const char *quien, *texto;
    double f, rapidez;
    if (!PyArg_ParseTuple(a, "sdsd", &quien, &f, &texto, &rapidez)) return NULL;
    if (losAvisos.avance) losAvisos.avance(quien, f, texto, rapidez);
    Py_RETURN_NONE;
}

static PyObject *pCancelado(PyObject *yo, PyObject *a) {
    const char *quien;
    if (!PyArg_ParseTuple(a, "s", &quien)) return NULL;
    return PyBool_FromLong(losAvisos.cancelado ? losAvisos.cancelado(quien) : 0);
}

static PyObject *pSalidas(PyObject *yo, PyObject *a) { return PyLong_FromLong(losAvisos.salidas ? losAvisos.salidas() : 0); }

/// Ejecuta JavaScript con el motor del iPhone (YouTube lo necesita). Devuelve lo que el código escribe con console.log.
static PyObject *pJs(PyObject *yo, PyObject *a) {
    const char *codigo;
    Py_ssize_t largo;
    if (!PyArg_ParseTuple(a, "s#", &codigo, &largo)) return NULL;
    char *salida = NULL;
    Py_BEGIN_ALLOW_THREADS
    @autoreleasepool {
        NSString *texto = [[NSString alloc] initWithBytes:codigo length:(NSUInteger)largo encoding:NSUTF8StringEncoding];
        JSContext *c = [[JSContext alloc] init];
        NSMutableString *dicho = [NSMutableString string];
        void (^decir)(JSValue *) = ^(JSValue *v) { [dicho appendFormat:@"%@\n", [v toString]]; };
        c[@"console"] = @{@"log": decir, @"error": ^(JSValue *v) {}, @"warn": ^(JSValue *v) {}};
        [c evaluateScript:texto];
        if (c.exception && !dicho.length) [dicho appendFormat:@"ERROR:%@", c.exception];
        salida = strdup(dicho.UTF8String ?: "");
    }
    Py_END_ALLOW_THREADS
    PyObject *r = PyUnicode_DecodeUTF8(salida, (Py_ssize_t)strlen(salida), "replace");
    free(salida);
    return r;
}

typedef struct {
    char quien[96], texto[96];
    double desde, hasta;
} Quien;

static int convCancelado(void *yo) { return losAvisos.cancelado ? losAvisos.cancelado(((Quien *)yo)->quien) : 0; }
static void convAvance(void *yo, double f) {
    Quien *q = yo;
    if (losAvisos.avance) losAvisos.avance(q->quien, q->desde + (q->hasta - q->desde) * f, q->texto, 0);
}

static PyObject *pConvertir(PyObject *yo, PyObject *a) {
    const char *json;
    if (!PyArg_ParseTuple(a, "s", &json)) return NULL;
    char error[256] = "";
    int r = -1;
    Py_BEGIN_ALLOW_THREADS
    @autoreleasepool {
        NSData *b = [NSData dataWithBytes:json length:strlen(json)];
        NSDictionary *d = [NSJSONSerialization JSONObjectWithData:b options:0 error:nil];
        Quien q = {.desde = [d[@"desde"] doubleValue], .hasta = [d[@"hasta"] doubleValue]};
        strlcpy(q.quien, [d[@"id"] UTF8String] ?: "", sizeof q.quien);
        strlcpy(q.texto, [d[@"texto"] UTF8String] ?: "", sizeof q.texto);
        AvisosConvertir av = {&q, convCancelado, convAvance};
        r = convertirArchivo([d[@"video"] UTF8String], [d[@"audio"] UTF8String], [d[@"salida"] UTF8String],
                             [d[@"modo"] isEqual:@"audio"], [d[@"bitrate"] longLongValue], av, error, sizeof error);
    }
    Py_END_ALLOW_THREADS
    return PyUnicode_DecodeUTF8(r ? error : "", (Py_ssize_t)(r ? strlen(error) : 0), "replace");
}

static PyMethodDef funciones[] = {
    {"avance", pAvance, METH_VARARGS, NULL},
    {"cancelado", pCancelado, METH_VARARGS, NULL},
    {"salidas", pSalidas, METH_NOARGS, NULL},
    {"js", pJs, METH_VARARGS, NULL},
    {"convertir", pConvertir, METH_VARARGS, NULL},
    {NULL, NULL, 0, NULL},
};
static struct PyModuleDef modulo = {PyModuleDef_HEAD_INIT, "puente", NULL, -1, funciones};
static PyObject *crearPuente(void) { return PyModule_Create(&modulo); }

// ---------------------------------------------------------------- prender y llamar

static char *elError(void) {
    PyObject *e = PyErr_GetRaisedException();
    PyObject *t = e ? PyObject_Repr(e) : NULL;
    const char *s = t ? PyUnicode_AsUTF8(t) : NULL;
    char *r = strdup(s ?: "error de Python");
    Py_XDECREF(t);
    Py_XDECREF(e);
    PyErr_Clear();
    return r;
}

char *motorPrender(const char *app, const char *recursos, const char *datos, AvisosMotor avisos) {
    losAvisos = avisos;
    @autoreleasepool {
        NSString *rec = @(recursos), *dat = @(datos);
        setenv("SSL_CERT_FILE", [rec stringByAppendingPathComponent:@"cacert.pem"].UTF8String, 1);
        setenv("REQUESTS_CA_BUNDLE", [rec stringByAppendingPathComponent:@"cacert.pem"].UTF8String, 1);
        setenv("BAJADOR_CACHE", [dat stringByAppendingPathComponent:@"cache"].UTF8String, 1);
        setenv("TMPDIR", NSTemporaryDirectory().UTF8String, 1);
        setenv("YTDLP_NO_PLUGINS", "1", 1);

        PyPreConfig antes;
        PyPreConfig_InitIsolatedConfig(&antes);
        antes.utf8_mode = 1;
        PyStatus s = Py_PreInitialize(&antes);
        if (PyStatus_Exception(s)) return strdup(s.err_msg ?: "no prendió");
        PyImport_AppendInittab("puente", crearPuente);

        PyConfig c;
        PyConfig_InitIsolatedConfig(&c);
        c.write_bytecode = 0;
        c.buffered_stdio = 0;
        c.install_signal_handlers = 0;
        c.module_search_paths_set = 1;
        c.site_import = 0;
        // Python busca sus piezas (.fwork) al lado de su ejecutable: la carpeta de la app.
        wchar_t *w = Py_DecodeLocale([@(app) stringByAppendingPathComponent:@"Bajador"].UTF8String, NULL);
        PyConfig_SetString(&c, &c.executable, w);
        PyMem_RawFree(w);
        w = Py_DecodeLocale(recursos, NULL);
        PyConfig_SetString(&c, &c.home, w);
        PyMem_RawFree(w);
        for (NSString *n in @[@"python.zip", @"piezas"]) {
            w = Py_DecodeLocale([rec stringByAppendingPathComponent:n].UTF8String, NULL);
            PyWideStringList_Append(&c.module_search_paths, w);
            PyMem_RawFree(w);
        }
        s = Py_InitializeFromConfig(&c);
        PyConfig_Clear(&c);
        if (PyStatus_Exception(s)) return strdup(s.err_msg ?: "no prendió");

        // Primero las piezas al día, si hay; después el motor.
        char *mal = NULL;
        PyObject *m = PyImport_ImportModule("bajador.nuevo");
        PyObject *r = m ? PyObject_CallMethod(m, "activar", "s", [dat stringByAppendingPathComponent:@"motor"].UTF8String) : NULL;
        if (!r) mal = elError();
        Py_XDECREF(r);
        Py_XDECREF(m);
        if (!mal) {
            m = PyImport_ImportModule("bajador.motor");
            if (!m) mal = elError();
            Py_XDECREF(m);
        }
        PyEval_SaveThread();
        return mal;
    }
}

char *motorLlamar(const char *funcion, const char *json) {
    PyGILState_STATE g = PyGILState_Ensure();
    char *salida = NULL;
    PyObject *m = PyImport_ImportModule("bajador.motor");
    PyObject *r = m ? PyObject_CallMethod(m, "llamar", "ss", funcion, json) : NULL;
    const char *t = r ? PyUnicode_AsUTF8(r) : NULL;
    if (t) {
        salida = strdup(t);
    } else {
        char *e = elError();
        NSData *b = [NSJSONSerialization dataWithJSONObject:@{@"ok": @NO, @"error": @"El motor falló.", @"detalle": @(e)}
                                                    options:0 error:nil];
        salida = strndup(b.bytes, b.length);
        free(e);
    }
    Py_XDECREF(r);
    Py_XDECREF(m);
    PyGILState_Release(g);
    return salida;
}
