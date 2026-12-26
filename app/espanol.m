// Pieza que se agrega a CSMoE en el iPhone:
//  - los datos del juego se leen de Documents/CSMoE-Full, así la app pesa poco y se renueva rápido
//  - pone los textos y las letras en español
//  - apaga los reportes de errores a Tencent (Bugly) y el Bluetooth, para que no pida permisos ni mande nada
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static void nada(id yo, SEL orden, ...) {}

static void apagar(const char *clase, NSArray<NSString *> *ordenes) {
    Class c = objc_getClass(clase);
    for (NSString *o in ordenes) {
        Method m = c ? class_getClassMethod(c, NSSelectorFromString(o)) : NULL;
        if (m) method_setImplementation(m, (IMP)nada);
    }
}

static void avisar(NSString *texto) {
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
        static BOOL ya = NO;
        if (ya) return;
        ya = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            UIWindow *v = nil;
            for (UIWindow *w in UIApplication.sharedApplication.windows) if (w.rootViewController && (!v || w.isKeyWindow)) v = w;
            UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Faltan los datos del juego" message:texto preferredStyle:UIAlertControllerStyleAlert];
            [a addAction:[UIAlertAction actionWithTitle:@"Entendido" style:UIAlertActionStyleDefault handler:nil]];
            UIViewController *p = v.rootViewController;
            while (p.presentedViewController) p = p.presentedViewController;
            [p presentViewController:a animated:YES completion:nil];
        });
    }];
}

/// Pasa todo lo de una carpeta a otra; lo que ya existe se reemplaza y las subcarpetas se juntan.
static void juntar(NSString *de, NSString *a) {
    NSFileManager *f = NSFileManager.defaultManager;
    if (![f fileExistsAtPath:a]) { [f moveItemAtPath:de toPath:a error:nil]; return; }
    for (NSString *x in [f contentsOfDirectoryAtPath:de error:nil]) {
        NSString *d = [de stringByAppendingPathComponent:x], *s = [a stringByAppendingPathComponent:x];
        BOOL carpeta = NO, otra = NO;
        [f fileExistsAtPath:d isDirectory:&carpeta];
        if ([f fileExistsAtPath:s isDirectory:&otra] && carpeta && otra) { juntar(d, s); continue; }
        [f removeItemAtPath:s error:nil];
        [f moveItemAtPath:d toPath:s error:nil];
    }
    [f removeItemAtPath:de error:nil];
}

__attribute__((constructor)) static void preparar(void) {
    @autoreleasepool {
        NSFileManager *f = NSFileManager.defaultManager;
        NSString *d = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        NSString *r = [d stringByAppendingPathComponent:@"CSMoE-Full"], *b = NSBundle.mainBundle.bundlePath;
        apagar("Bugly", @[@"startWithAppId:", @"startWithAppId:config:", @"startWithAppId:developmentDevice:config:"]);
        setenv("SDL_JOYSTICK_HIDAPI", "0", 1);
        [f createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:nil];
        // si los datos vinieron en varias partes (CSMoE-Full-1, CSMoE-Full-2…), se juntan en una sola carpeta
        for (NSString *x in [[f contentsOfDirectoryAtPath:d error:nil] sortedArrayUsingSelector:@selector(localizedStandardCompare:)]) {
            NSString *p = [d stringByAppendingPathComponent:x];
            BOOL carpeta = NO;
            if ([x hasPrefix:@"CSMoE-Full"] && ![x isEqualToString:@"CSMoE-Full"] && [f fileExistsAtPath:p isDirectory:&carpeta] && carpeta) juntar(p, r);
        }
        NSString *doble = [r stringByAppendingPathComponent:@"CSMoE-Full"];
        if ([f fileExistsAtPath:doble]) juntar(doble, r);
        BOOL lista = YES;
        for (NSString *x in @[@"csmoe", @"cstrike", @"valve"]) {
            // por si dejaron las tres carpetas sueltas: se juntan en su sitio
            NSString *suelta = [d stringByAppendingPathComponent:x], *sitio = [r stringByAppendingPathComponent:x];
            if (![f fileExistsAtPath:sitio] && [f fileExistsAtPath:[suelta stringByAppendingPathComponent:@"liblist.gam"]]) {
                [f createDirectoryAtPath:r withIntermediateDirectories:YES attributes:nil error:nil];
                [f moveItemAtPath:suelta toPath:sitio error:nil];
            }
            if (![f fileExistsAtPath:sitio]) lista = NO;
        }
        if (!lista) {
            [@"Pon aquí la carpeta CSMoE-Full.\n" writeToFile:[d stringByAppendingPathComponent:@"LEEME.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
            avisar(@"Pon la carpeta CSMoE-Full en Archivos › En mi iPhone › CSMoE y vuelve a abrir la app.");
            return;
        }
        for (NSString *x in @[@"csmoe", @"cstrike", @"valve"])
            [f createDirectoryAtPath:[d stringByAppendingPathComponent:x] withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *e = [b stringByAppendingPathComponent:@"espanol"];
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
}
