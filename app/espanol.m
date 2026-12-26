// Pieza que se agrega a CSMoE en el iPhone:
//  - los datos del juego se leen de Documents/CSMoE-Full, así la app pesa poco y se renueva rápido
//  - junta las partes de los datos que se guardan en su carpeta (datos.m, sacar.c)
//  - pone los textos y las letras en español
//  - apaga los reportes de errores a Tencent (Bugly) y el Bluetooth, para que no pida permisos ni mande nada
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "datos.h"

static NSString *documentos(void) { return NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject; }
static NSString *destino(void) { return [documentos() stringByAppendingPathComponent:@"CSMoE-Full"]; }

static void nada(id yo, SEL orden, ...) {}

static void apagar(const char *clase, NSArray<NSString *> *ordenes) {
    Class c = objc_getClass(clase);
    for (NSString *o in ordenes) {
        Method m = c ? class_getClassMethod(c, NSSelectorFromString(o)) : NULL;
        if (m) method_setImplementation(m, (IMP)nada);
    }
}

/// Deja los archivos en español en su sitio y le dice al juego dónde están los datos.
static void alistar(void) {
    NSFileManager *f = NSFileManager.defaultManager;
    NSString *r = destino(), *e = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"espanol"];
    for (NSString *x in @[@"csmoe", @"cstrike", @"valve"])
        [f createDirectoryAtPath:[documentos() stringByAppendingPathComponent:x] withIntermediateDirectories:YES attributes:nil error:nil];
    for (NSString *x in [f enumeratorAtPath:e]) {
        NSString *de = [e stringByAppendingPathComponent:x], *a = [r stringByAppendingPathComponent:x];
        BOOL carpeta = NO;
        if (![f fileExistsAtPath:de isDirectory:&carpeta] || carpeta || [f contentsEqualAtPath:de andPath:a]) continue;
        [f createDirectoryAtPath:a.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        [f removeItemAtPath:a error:nil];
        [f copyItemAtPath:de toPath:a error:nil];
    }
    setenv("XASH3D_RODIR", r.fileSystemRepresentation, 1);
}

static UIViewController *buscar(UIViewController *v, Class c) {
    if (!v || !c || [v isKindOfClass:c]) return c ? v : nil;
    for (UIViewController *h in v.childViewControllers) { UIViewController *x = buscar(h, c); if (x) return x; }
    return buscar(v.presentedViewController, c);
}

/// Sin datos, la app se queda en su pantalla de instrucciones: encima va la nuestra, y al terminar empieza el juego.
static void pedirDatos(void) {
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
        static BOOL ya = NO;
        if (ya) return;
        ya = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
            UIWindow *v = nil;
            for (UIWindow *w in UIApplication.sharedApplication.windows) if (w.rootViewController && (!v || w.isKeyWindow)) v = w;
            UIViewController *p = v.rootViewController, *t = buscar(p, NSClassFromString(@"TutorViewController"));
            while (p.presentedViewController) p = p.presentedViewController;
            Datos *d = [[Datos alloc] initConDocumentos:documentos() destino:destino() final:^{
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                    alistar();
                    dispatch_async(dispatch_get_main_queue(), ^{
                        SEL empezar = NSSelectorFromString(@"OnInstallationFinishComfirmed:");
                        if (![t respondsToSelector:empezar]) exit(0);
                        [p dismissViewControllerAnimated:NO completion:^{ ((void (*)(id, SEL, id))[t methodForSelector:empezar])(t, empezar, nil); }];
                    });
                });
            }];
            [p presentViewController:d animated:NO completion:nil];
        });
    }];
}

__attribute__((constructor)) static void preparar(void) {
    @autoreleasepool {
        apagar("Bugly", @[@"startWithAppId:", @"startWithAppId:config:", @"startWithAppId:developmentDevice:config:"]);
        setenv("SDL_JOYSTICK_HIDAPI", "0", 1);
        NSFileManager *f = NSFileManager.defaultManager;
        [f createDirectoryAtPath:documentos() withIntermediateDirectories:YES attributes:nil error:nil];
        for (NSString *x in @[@"csmoe", @"cstrike", @"valve"]) {
            // por si dejaron las carpetas sueltas: se juntan en su sitio
            NSString *suelta = [documentos() stringByAppendingPathComponent:x], *sitio = [destino() stringByAppendingPathComponent:x];
            if (![f fileExistsAtPath:sitio] && [f fileExistsAtPath:[suelta stringByAppendingPathComponent:@"liblist.gam"]]) {
                [f createDirectoryAtPath:destino() withIntermediateDirectories:YES attributes:nil error:nil];
                [f moveItemAtPath:suelta toPath:sitio error:nil];
            }
        }
        if ([Datos completos:destino()]) alistar();
        else {
            // el iPhone solo muestra la carpeta de una app cuando tiene algo adentro
            [@"Guarda aquí las partes de los datos de CSMoE (los archivos .zip, sin descomprimir) y abre la app.\n"
                writeToFile:[documentos() stringByAppendingPathComponent:@"LEEME.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
            pedirDatos();
        }
    }
}
