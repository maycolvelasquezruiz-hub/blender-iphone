/* SPDX-License-Identifier: GPL-2.0-or-later
 * Modo Actor: de una imagen de la cámara a cuerpo, manos y cara, dentro del iPhone (MediaPipe, sin internet). */
#import "interno.h"
#import "canonica.h"

#import <CoreImage/CoreImage.h>
#import <MediaPipeTasksVision/MediaPipeTasksVision.h>
#import <simd/simd.h>
#import <mutex>

static NSBundle *paquete(void) { return [NSBundle bundleForClass:AMLector.class]; }

@implementation AMLector {
  CIContext *_ctx;
  CVPixelBufferPoolRef _pool;
  size_t _poolW, _poolH;
  MPPHolisticLandmarker *_leedores[2], *_leedor; /* rápido y fino: se quedan cargados para cambiar al instante */
  NSInteger _ultimoMs;
  NSDictionary<NSString *, NSNumber *> *_gesto; /* nombre -> lugar */
  double _ultimaVista;
}

- (instancetype)init
{
  if ((self = [super init])) {
    _manos = _cara = YES;
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (int i = 0; i < 52; i++) {
      d[@(AM_GESTOS[i])] = @(i);
    }
    _gesto = d;
  }
  return self;
}

- (void)dealloc
{
  if (_pool) {
    CVPixelBufferPoolRelease(_pool);
  }
}

- (BOOL)preparar:(BOOL)fino
{
  const int k = fino ? 1 : 0;
  if (_leedores[k]) {
    _leedor = _leedores[k];
    return YES;
  }
  NSString *ruta = [paquete() pathForResource:fino ? @"cuerpo_fino" : @"cuerpo" ofType:@"task"];
  if (!ruta) {
    _problema = @"Falta el archivo que lee el cuerpo.";
    return NO;
  }
  MPPHolisticLandmarkerOptions *o = [MPPHolisticLandmarkerOptions new];
  o.baseOptions.modelAssetPath = ruta;
  o.baseOptions.delegate = MPPDelegateCPU; /* la gráfica se la queda Blender */
  o.runningMode = MPPRunningModeVideo;
  o.outputFaceBlendshapes = YES;
  o.minHandLandmarksConfidence = 0.5;
  NSError *e = nil;
  MPPHolisticLandmarker *n = [[MPPHolisticLandmarker alloc] initWithOptions:o error:&e];
  if (!n) {
    _problema = e.localizedDescription ?: @"No se pudo abrir el lector del cuerpo.";
    NSLog(@"[Modo Actor] lector: %@", e);
    return _leedor != nil;
  }
  _leedor = _leedores[k] = n;
  _problema = nil;
  return YES;
}

- (void)soltar
{
  _leedor = _leedores[0] = _leedores[1] = nil;
}

/* La imagen derecha, en BGRA y a un tamaño cómodo. */
- (CVPixelBufferRef)derecha:(CVPixelBufferRef)img giro:(int)k lado:(size_t)lado CF_RETURNS_RETAINED
{
  if (!_ctx) { /* aquí y no al abrir: prepararlo puede tardar, y esto corre en el hilo de la cámara */
    _ctx = [CIContext contextWithOptions:@{kCIContextCacheIntermediates : @NO, kCIContextWorkingColorSpace : NSNull.null}];
  }
  CIImage *c = [CIImage imageWithCVPixelBuffer:img];
  if (k) {
    c = [c imageByApplyingCGOrientation:k == 90 ? kCGImagePropertyOrientationRight : k == 180 ? kCGImagePropertyOrientationDown : kCGImagePropertyOrientationLeft];
  }
  const CGRect r = c.extent;
  const double e = MIN(1.0, lado / MAX(r.size.width, r.size.height));
  const size_t w = size_t(r.size.width * e) & ~size_t(1), h = size_t(r.size.height * e) & ~size_t(1);
  if (!_pool || _poolW != w || _poolH != h) {
    if (_pool) {
      CVPixelBufferPoolRelease(_pool);
      _pool = NULL;
    }
    NSDictionary *a = @{
      (id)kCVPixelBufferPixelFormatTypeKey : @(kCVPixelFormatType_32BGRA),
      (id)kCVPixelBufferWidthKey : @(w),
      (id)kCVPixelBufferHeightKey : @(h),
      (id)kCVPixelBufferIOSurfacePropertiesKey : @{},
    };
    CVPixelBufferPoolCreate(NULL, NULL, (__bridge CFDictionaryRef)a, &_pool);
    _poolW = w;
    _poolH = h;
  }
  CVPixelBufferRef b = NULL;
  if (CVPixelBufferPoolCreatePixelBuffer(NULL, _pool, &b) != kCVReturnSuccess) {
    return NULL;
  }
  c = [[c imageByApplyingTransform:CGAffineTransformMakeTranslation(-r.origin.x, -r.origin.y)]
      imageByApplyingTransform:CGAffineTransformMakeScale(w / r.size.width, h / r.size.height)];
  static CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  [_ctx render:c toCVPixelBuffer:b bounds:CGRectMake(0, 0, w, h) colorSpace:cs];
  return b;
}

/* El giro de la cabeza por los puntos de la cara (el mejor giro que encaja una cara de molde). */
static void cabeza_por_puntos(NSArray<MPPNormalizedLandmark *> *p, float W, float H, float foco, float *salida)
{
  simd_float3 ma = 0, mb = 0;
  float pesos = 0;
  simd_float3 a[AM_N_CANONICA];
  for (int i = 0; i < AM_N_CANONICA; i++) {
    MPPNormalizedLandmark *q = p[AM_CANONICA[i].id];
    a[i] = simd_make_float3(q.x * W, -q.y * H, -q.z * W);
    const float w = AM_CANONICA[i].peso;
    ma += w * a[i];
    mb += w * simd_make_float3(AM_CANONICA[i].x, AM_CANONICA[i].y, AM_CANONICA[i].z);
    pesos += w;
  }
  ma /= pesos;
  mb /= pesos;
  simd_float3x3 M = simd_matrix(simd_make_float3(0), simd_make_float3(0), simd_make_float3(0));
  for (int i = 0; i < AM_N_CANONICA; i++) {
    const simd_float3 b = simd_make_float3(AM_CANONICA[i].x, AM_CANONICA[i].y, AM_CANONICA[i].z) - mb;
    const simd_float3 u = (a[i] - ma) * AM_CANONICA[i].peso;
    M.columns[0] += u * b.x;
    M.columns[1] += u * b.y;
    M.columns[2] += u * b.z;
  }
  /* La parte de giro de M (descomposición polar por Newton). */
  float n = sqrtf(simd_length_squared(M.columns[0]) + simd_length_squared(M.columns[1]) + simd_length_squared(M.columns[2]));
  if (n < 1e-6f) {
    return;
  }
  simd_float3x3 R = simd_mul(1.0f / n, M);
  for (int i = 0; i < 24; i++) {
    if (fabsf(simd_determinant(R)) < 1e-9f) {
      return;
    }
    const simd_float3x3 I = simd_transpose(simd_inverse(R));
    R = simd_mul(0.5f, simd_add(R, I));
  }
  if (simd_determinant(R) < 0) {
    return;
  }
  /* La cámara ve de lado lo que no está al centro. */
  const simd_float3 v = simd_normalize(simd_make_float3((ma.x - W / 2) / foco, (ma.y + H / 2) / foco, -1));
  R = simd_mul(simd_matrix3x3(simd_quaternion(simd_make_float3(0, 0, -1), v)), R);
  for (int f = 0; f < 3; f++) {
    for (int c = 0; c < 3; c++) {
      salida[f * 3 + c] = R.columns[c][f];
    }
  }
}

- (void)leer:(CVPixelBufferRef)imagen giro:(int)k t:(double)t salida:(ActorLectura *)l quieto:(BOOL)fino
{
  if (![self preparar:fino]) {
    return;
  }
  const size_t W0 = CVPixelBufferGetWidth(imagen), H0 = CVPixelBufferGetHeight(imagen);
  CVPixelBufferRef b = [self derecha:imagen giro:k lado:1280];
  if (!b) {
    return;
  }
  const float W = CVPixelBufferGetWidth(b), H = CVPixelBufferGetHeight(b);
  const double escala = MAX(W, H) / double(MAX(W0, H0));
  l->foco = float(l->foco * escala);
  l->ancho = int(W);
  l->alto = int(H);

  NSError *e = nil;
  MPPImage *mi = [[MPPImage alloc] initWithPixelBuffer:b error:&e];
  _ultimoMs = MAX(_ultimoMs + 1, NSInteger(t * 1000));
  MPPHolisticLandmarkerResult *r = mi ? [_leedor detectVideoFrame:mi timestampInMilliseconds:_ultimoMs error:&e] : nil;
  if (e) {
    _problema = e.localizedDescription;
  }
  l->hay_cuerpo = r.poseWorldLandmarks.count >= 33 && r.poseLandmarks.count >= 33;
  if (l->hay_cuerpo) {
    for (int i = 0; i < 33; i++) {
      MPPLandmark *m = r.poseWorldLandmarks[i];
      MPPNormalizedLandmark *q = r.poseLandmarks[i];
      l->cuerpo[i * 4] = m.x;
      l->cuerpo[i * 4 + 1] = m.y;
      l->cuerpo[i * 4 + 2] = m.z;
      l->cuerpo[i * 4 + 3] = (m.visibility ?: q.visibility ?: @1).floatValue;
      l->cuerpo2d[i * 2] = q.x * W;
      l->cuerpo2d[i * 2 + 1] = q.y * H;
    }
  }
  int32_t *hay[2] = {&l->hay_mano_i, &l->hay_mano_d};
  float *mano[2] = {l->mano_i, l->mano_d};
  NSArray *puntos[2] = {r.leftHandWorldLandmarks ?: @[], r.rightHandWorldLandmarks ?: @[]};
  for (int s = 0; s < 2; s++) {
    *hay[s] = self.manos && puntos[s].count >= 21;
    for (int i = 0; *hay[s] && i < 21; i++) {
      MPPLandmark *m = puntos[s][i];
      mano[s][i * 3] = m.x;
      mano[s][i * 3 + 1] = m.y;
      mano[s][i * 3 + 2] = m.z;
    }
  }
  if (self.cara && !l->hay_cara && r.faceBlendshapes.categories.count > 40) {
    /* Face ID no la ve (muy lejos o cámara de atrás): sirve la de la imagen. */
    for (MPPCategory *c in r.faceBlendshapes.categories) {
      NSNumber *i = c.categoryName ? _gesto[c.categoryName] : nil;
      if (i) {
        l->cara[i.intValue] = c.score;
      }
    }
    l->hay_cara = 1;
  }
  if (!l->hay_cabeza && r.faceLandmarks.count >= 468) {
    cabeza_por_puntos(r.faceLandmarks, W, H, l->foco, l->cabeza);
    l->hay_cabeza = l->cabeza[0] != 0 || l->cabeza[4] != 0;
  }
  void (^ver)(CGImageRef, const ActorLectura *) = self.alVer;
  if (ver && CACurrentMediaTime() - _ultimaVista > 0.045) {
    _ultimaVista = CACurrentMediaTime();
    CIImage *c = [CIImage imageWithCVPixelBuffer:b];
    const double m = 380.0 / MAX(W, H);
    c = [c imageByApplyingTransform:CGAffineTransformMakeScale(m, m)];
    static CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGImageRef g = [_ctx createCGImage:c fromRect:CGRectMake(0, 0, floor(W * m), floor(H * m)) format:kCIFormatRGBA8 colorSpace:cs];
    if (g) {
      ver(g, l);
      CGImageRelease(g);
    }
  }
  CVPixelBufferRelease(b);
}

@end
