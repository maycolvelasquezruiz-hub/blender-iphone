/* SPDX-License-Identifier: GPL-2.0-or-later — Modo Actor: ajustes, llavero y mensajes con Python. */
#import "interno.h"
#import <Photos/Photos.h>
#import <Security/Security.h>
#import <deque>
#import <mutex>
#import <string>

static NSDictionary *predeterminados(void)
{
  return @{
    @"atras" : @NO,         /* cámara de atrás */
    @"espejo" : @YES,
    @"manos" : @YES,
    @"cara" : @YES,
    @"cara_reves" : @NO,    /* por si la cara va al lado contrario que el cuerpo */
    @"caminar" : @YES,      /* moverse por el lugar */
    @"gestos" : @1.0,       /* fuerza de los gestos: 0.8, 1, 1.3 */
    @"espera" : @5,         /* cuenta regresiva en segundos */
    @"duracion" : @0,       /* grabar tantos segundos (0 = hasta parar) */
    @"hablar" : @YES,       /* avisos con voz */
    @"oir" : @NO,           /* obedecer órdenes habladas */
    @"previa" : @YES,       /* la ventanita de la cámara */
    @"ligero" : @NO,        /* menos lecturas por segundo, menos calor */
    @"modelo" : @"",        /* el de Venice */
    @"programar" : @YES,    /* la IA puede programar en Blender */
    @"tamano" : @"2K",      /* de las fotos */
    @"ver_luces" : @YES,    /* la vista muestra las luces cuando la IA las cambia */
    @"boton_y" : @0.62,
    @"boton_izq" : @YES,
  };
}

static NSMutableDictionary *g_ajustes;
static NSObject *g_llave;

NSString *AMCarpeta(void)
{
  static NSString *c;
  static dispatch_once_t una;
  dispatch_once(&una, ^{
    c = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/jairo/actor"];
    [NSFileManager.defaultManager createDirectoryAtPath:c withIntermediateDirectories:YES attributes:nil error:nil];
    g_llave = [NSObject new];
    g_ajustes = [predeterminados() mutableCopy];
    NSData *d = [NSData dataWithContentsOfFile:[c stringByAppendingPathComponent:@"ajustes.json"]];
    id o = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
    if ([o isKindOfClass:NSDictionary.class]) {
      [g_ajustes addEntriesFromDictionary:o];
    }
  });
  return c;
}

id AMAjuste(NSString *clave)
{
  AMCarpeta();
  @synchronized(g_llave) {
    return g_ajustes[clave];
  }
}

BOOL AMSi(NSString *clave) { return [AMAjuste(clave) boolValue]; }

void AMPoner(NSString *clave, id valor)
{
  NSString *c = AMCarpeta();
  @synchronized(g_llave) {
    g_ajustes[clave] = valor;
    NSData *d = [NSJSONSerialization dataWithJSONObject:g_ajustes options:NSJSONWritingPrettyPrinted error:nil];
    [d writeToFile:[c stringByAppendingPathComponent:@"ajustes.json"] atomically:YES];
  }
  AMOrden(@{ @"que" : @"ajuste", @"clave" : clave, @"valor" : valor });
}

/* --- llavero: las claves de las IA nunca van a un archivo --- */
static NSMutableDictionary *busca(NSString *nombre)
{
  return [@{
    (__bridge id)kSecClass : (__bridge id)kSecClassGenericPassword,
    (__bridge id)kSecAttrService : @"modo-actor",
    (__bridge id)kSecAttrAccount : nombre,
  } mutableCopy];
}

/* Si el llavero no se deja usar (pasa con algunas firmas), quedan en un archivo de la app cifrado por iOS: no se
 * ve en Archivos y solo se puede leer con el iPhone desbloqueado. */
static NSString *archivo_claves(void) { return [AMCarpeta() stringByAppendingPathComponent:@"claves.plist"]; }

NSString *AMClave(NSString *nombre)
{
  NSMutableDictionary *q = busca(nombre);
  q[(__bridge id)kSecReturnData] = @YES;
  CFTypeRef r = NULL;
  if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &r) == errSecSuccess && r) {
    NSData *d = (__bridge_transfer NSData *)r;
    return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"";
  }
  id v = [NSDictionary dictionaryWithContentsOfFile:archivo_claves()][nombre];
  return [v isKindOfClass:NSString.class] ? v : @"";
}

void AMGuardarClave(NSString *nombre, NSString *valor)
{
  valor = [valor stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  SecItemDelete((__bridge CFDictionaryRef)busca(nombre));
  OSStatus st = errSecSuccess;
  if (valor.length) {
    NSMutableDictionary *q = busca(nombre);
    q[(__bridge id)kSecValueData] = [valor dataUsingEncoding:NSUTF8StringEncoding];
    q[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    st = SecItemAdd((__bridge CFDictionaryRef)q, NULL);
  }
  NSMutableDictionary *d = [NSMutableDictionary dictionaryWithContentsOfFile:archivo_claves()] ?: [NSMutableDictionary dictionary];
  if (st != errSecSuccess || d[nombre]) {
    d[nombre] = st != errSecSuccess ? valor : nil;
    NSData *x = [NSPropertyListSerialization dataWithPropertyList:d format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    [x writeToFile:archivo_claves() options:NSDataWritingAtomic | NSDataWritingFileProtectionComplete error:nil];
  }
  AMOrden(@{ @"que" : @"clave", @"nombre" : nombre, @"hay" : @(valor.length > 0) });
}

/* --- pantalla --- */
/* La app dibuja a Blender en una ventana y sus propios botones en otra, encima, que deja pasar los toques.
 * El Modo Actor va en esa segunda: así queda sobre Blender y el teclado funciona como en el resto de la app. */
UIWindow *AMVentana(void)
{
  UIWindow *mejor = nil;
  int puntos = 0;
  for (UIScene *e in UIApplication.sharedApplication.connectedScenes) {
    if (![e isKindOfClass:UIWindowScene.class] || e.activationState == UISceneActivationStateUnattached) {
      continue;
    }
    for (UIWindow *w in ((UIWindowScene *)e).windows) {
      NSString *c = NSStringFromClass(w.class);
      const BOOL deBotones = [c isEqualToString:@"SHOverlayWindow"]; /* se esconde un momento con cada menú */
      const BOOL delSistema = ([c hasPrefix:@"UI"] || [c hasPrefix:@"_UI"]) && ![c isEqualToString:@"UIWindow"];
      if (!w.rootViewController || delSistema || (w.hidden && !deBotones)) {
        continue;
      }
      int p = 1 + (deBotones ? 40 : [c isEqualToString:@"GHOSTNativeOverlayWindow"] ? 20 : [c hasPrefix:@"GHOST"] ? 10 : 0);
      p += (e.activationState == UISceneActivationStateForegroundActive ? 100 : 0) + (w.isKeyWindow ? 2 : 0);
      if (p > puntos) {
        puntos = p;
        mejor = w;
      }
    }
  }
  return mejor;
}

UIViewController *AMArriba(void)
{
  UIViewController *vc = AMVentana().rootViewController;
  while (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed) {
    vc = vc.presentedViewController;
  }
  return vc;
}

void AMAvisar(NSString *titulo, NSString *mensaje)
{
  dispatch_async(dispatch_get_main_queue(), ^{
    UIAlertController *a = [UIAlertController alertControllerWithTitle:titulo message:mensaje preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Entendido" style:UIAlertActionStyleDefault handler:nil]];
    [AMArriba() presentViewController:a animated:YES completion:nil];
  });
}

/* --- mensajes con Python --- */
static std::mutex g_cola_llave;
static std::deque<std::string> g_cola;

void AMOrden(NSDictionary *orden)
{
  NSData *d = [NSJSONSerialization dataWithJSONObject:orden options:0 error:nil];
  if (!d) {
    return;
  }
  std::lock_guard<std::mutex> g(g_cola_llave);
  if (g_cola.size() < 400) {
    g_cola.emplace_back((const char *)d.bytes, d.length);
  }
}

extern "C" {

int actor_version(void) { return ACTOR_VERSION; }

void actor_iniciar(void)
{
  dispatch_async(dispatch_get_main_queue(), ^{
    [[AMPanel uno] instalar];
  });
}

int actor_leer(ActorLectura *salida, uint32_t ultimo) { return [[AMCamara una] ultima:salida desde:ultimo] ? 1 : 0; }

const char *actor_orden(void)
{
  static std::string ahora;
  std::lock_guard<std::mutex> g(g_cola_llave);
  if (g_cola.empty()) {
    return nullptr;
  }
  ahora = std::move(g_cola.front());
  g_cola.pop_front();
  return ahora.c_str();
}

void actor_decir(const char *json)
{
  @autoreleasepool {
    NSData *d = [NSData dataWithBytes:json length:strlen(json)];
    id o = [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
    if ([o isKindOfClass:NSDictionary.class]) {
      dispatch_async(dispatch_get_main_queue(), ^{
        [[AMPanel uno] recibir:o];
      });
    }
  }
}

int actor_clave(const char *nombre, char *salida, int cabe)
{
  @autoreleasepool {
    const char *v = AMClave(@(nombre)).UTF8String;
    const int n = int(strlen(v));
    if (cabe <= 0 || n == 0) {
      return 0;
    }
    strlcpy(salida, v, size_t(cabe));
    return n;
  }
}

int actor_video(const char *carpeta, int fps, const char *salida)
{
  @autoreleasepool {
    NSString *c = @(carpeta);
    NSArray *fotos = [[[NSFileManager.defaultManager contentsOfDirectoryAtPath:c error:nil]
        filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF ENDSWITH '.jpg' OR SELF ENDSWITH '.png'"]]
        sortedArrayUsingSelector:@selector(compare:)];
    if (fotos.count == 0) {
      return 1;
    }
    CGImageRef (^abrir)(NSString *) = ^CGImageRef(NSString *n) {
      NSURL *u = [NSURL fileURLWithPath:[c stringByAppendingPathComponent:n]];
      CGImageSourceRef s = CGImageSourceCreateWithURL((__bridge CFURLRef)u, NULL);
      CGImageRef i = s ? CGImageSourceCreateImageAtIndex(s, 0, NULL) : NULL;
      if (s) {
        CFRelease(s);
      }
      return i;
    };
    CGImageRef p = abrir(fotos[0]);
    if (!p) {
      return 2;
    }
    const size_t w = CGImageGetWidth(p) & ~size_t(1), h = CGImageGetHeight(p) & ~size_t(1);
    CGImageRelease(p);
    NSURL *u = [NSURL fileURLWithPath:@(salida)];
    [NSFileManager.defaultManager removeItemAtURL:u error:nil];
    NSError *e = nil;
    AVAssetWriter *aw = [AVAssetWriter assetWriterWithURL:u fileType:AVFileTypeMPEG4 error:&e];
    if (!aw) {
      return 3;
    }
    AVAssetWriterInput *in = [AVAssetWriterInput
        assetWriterInputWithMediaType:AVMediaTypeVideo
                       outputSettings:@{
                         AVVideoCodecKey : AVVideoCodecTypeH264,
                         AVVideoWidthKey : @(w),
                         AVVideoHeightKey : @(h),
                         AVVideoCompressionPropertiesKey : @{AVVideoAverageBitRateKey : @(MAX(4000000, w * h * 6))},
                       }];
    AVAssetWriterInputPixelBufferAdaptor *ad = [AVAssetWriterInputPixelBufferAdaptor
        assetWriterInputPixelBufferAdaptorWithAssetWriterInput:in
                                   sourcePixelBufferAttributes:@{
                                     (id)kCVPixelBufferPixelFormatTypeKey : @(kCVPixelFormatType_32BGRA),
                                     (id)kCVPixelBufferWidthKey : @(w),
                                     (id)kCVPixelBufferHeightKey : @(h),
                                   }];
    [aw addInput:in];
    if (![aw startWriting]) {
      return 4;
    }
    [aw startSessionAtSourceTime:kCMTimeZero];
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    int error = 0;
    for (NSUInteger i = 0; i < fotos.count && !error; i++) {
      @autoreleasepool {
        while (!in.readyForMoreMediaData && aw.status == AVAssetWriterStatusWriting) {
          [NSThread sleepForTimeInterval:0.005];
        }
        CVPixelBufferRef b = NULL;
        CGImageRef f = abrir(fotos[i]);
        if (!f || CVPixelBufferPoolCreatePixelBuffer(NULL, ad.pixelBufferPool, &b) != kCVReturnSuccess) {
          error = 5;
        }
        else {
          CVPixelBufferLockBaseAddress(b, 0);
          CGContextRef g = CGBitmapContextCreate(CVPixelBufferGetBaseAddress(b), w, h, 8, CVPixelBufferGetBytesPerRow(b), cs,
                                                 kCGImageAlphaPremultipliedFirst | (CGBitmapInfo)kCGBitmapByteOrder32Little);
          CGContextDrawImage(g, CGRectMake(0, 0, w, h), f);
          CGContextRelease(g);
          CVPixelBufferUnlockBaseAddress(b, 0);
          if (![ad appendPixelBuffer:b withPresentationTime:CMTimeMake(int64_t(i), fps)]) {
            error = 6;
          }
        }
        if (b) {
          CVPixelBufferRelease(b);
        }
        if (f) {
          CGImageRelease(f);
        }
      }
    }
    CGColorSpaceRelease(cs);
    [in markAsFinished];
    [aw endSessionAtSourceTime:CMTimeMake(int64_t(fotos.count), fps)];
    dispatch_semaphore_t s = dispatch_semaphore_create(0);
    [aw finishWritingWithCompletionHandler:^{
      dispatch_semaphore_signal(s);
    }];
    dispatch_semaphore_wait(s, dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC));
    return error ?: (aw.status == AVAssetWriterStatusCompleted ? 0 : 7);
  }
}

void actor_a_fotos(const char *ruta, int es_video)
{
  NSURL *u = [NSURL fileURLWithPath:@(ruta)];
  [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly
                                             handler:^(PHAuthorizationStatus st) {
                                               if (st != PHAuthorizationStatusAuthorized && st != PHAuthorizationStatusLimited) {
                                                 return;
                                               }
                                               [PHPhotoLibrary.sharedPhotoLibrary
                                                   performChanges:^{
                                                     PHAssetCreationRequest *r = [PHAssetCreationRequest creationRequestForAsset];
                                                     [r addResourceWithType:es_video ? PHAssetResourceTypeVideo : PHAssetResourceTypePhoto
                                                                    fileURL:u
                                                                    options:nil];
                                                   }
                                                completionHandler:^(BOOL, NSError *){
                                                }];
                                             }];
}

} /* extern "C" */
