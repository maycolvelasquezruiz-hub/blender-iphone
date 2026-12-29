/* SPDX-License-Identifier: GPL-2.0-or-later
 * Modo Actor: la cámara. Adelante con Face ID (ARKit da los 52 gestos), adelante o atrás sin Face ID, o un
 * video para las pruebas. Nada se guarda ni sale del iPhone: cada imagen se lee y se suelta. */
#import "interno.h"
#import "canonica.h"

#import <atomic>
#import <mutex>

@interface AMCamara () <ARSessionDelegate, AVCaptureVideoDataOutputSampleBufferDelegate>
@end

struct Vista {
  simd_float3 gravedad = {0, 0, 0}; /* ejes de la imagen cruda: x derecha, y abajo, z adelante */
  bool hay_gravedad = false;
  float foco = 0;
  bool hay_cara = false, hay_cabeza = false;
  float cara[52] = {};
  simd_float3x3 cabeza = matrix_identity_float3x3; /* ejes de la cámara: x derecha, y arriba, z hacia la cámara */
};

@implementation AMCamara {
  ARSession *_ar;
  AVCaptureSession *_av;
  AVCaptureVideoDataOutput *_salida;
  CMMotionManager *_mov;
  dispatch_queue_t _entrada, _trabajo;
  std::atomic<bool> _ocupado, _corre;
  std::atomic<int> _turno;
  std::mutex _llave;
  ActorLectura _ultima;
  uint32_t _cuadro;
  double _tAnterior, _ritmo, _tCara;
  int _giro;
  bool _volteado, _seguro;
  int _bien, _mal;
  float _focoAv;
  /* qué lector usar */
  int _lecturas;
  double _suma;
  bool _finoVivo, _decidido, _ultimoFino;
  double _ms;
  NSArray<ARBlendShapeLocation> *_lugares;
}

+ (instancetype)una
{
  static AMCamara *c;
  static dispatch_once_t v;
  dispatch_once(&v, ^{
    c = [AMCamara new];
  });
  return c;
}

- (instancetype)init
{
  if ((self = [super init])) {
    _lector = [AMLector new];
    _entrada = dispatch_queue_create("modoactor.camara", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    _trabajo = dispatch_queue_create("modoactor.lector", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    memset(&_ultima, 0, sizeof(_ultima));
    _lugares = @[
      ARBlendShapeLocationBrowDownLeft, ARBlendShapeLocationBrowDownRight, ARBlendShapeLocationBrowInnerUp,
      ARBlendShapeLocationBrowOuterUpLeft, ARBlendShapeLocationBrowOuterUpRight, ARBlendShapeLocationCheekPuff,
      ARBlendShapeLocationCheekSquintLeft, ARBlendShapeLocationCheekSquintRight, ARBlendShapeLocationEyeBlinkLeft,
      ARBlendShapeLocationEyeBlinkRight, ARBlendShapeLocationEyeLookDownLeft, ARBlendShapeLocationEyeLookDownRight,
      ARBlendShapeLocationEyeLookInLeft, ARBlendShapeLocationEyeLookInRight, ARBlendShapeLocationEyeLookOutLeft,
      ARBlendShapeLocationEyeLookOutRight, ARBlendShapeLocationEyeLookUpLeft, ARBlendShapeLocationEyeLookUpRight,
      ARBlendShapeLocationEyeSquintLeft, ARBlendShapeLocationEyeSquintRight, ARBlendShapeLocationEyeWideLeft,
      ARBlendShapeLocationEyeWideRight, ARBlendShapeLocationJawForward, ARBlendShapeLocationJawLeft,
      ARBlendShapeLocationJawOpen, ARBlendShapeLocationJawRight, ARBlendShapeLocationMouthClose,
      ARBlendShapeLocationMouthDimpleLeft, ARBlendShapeLocationMouthDimpleRight, ARBlendShapeLocationMouthFrownLeft,
      ARBlendShapeLocationMouthFrownRight, ARBlendShapeLocationMouthFunnel, ARBlendShapeLocationMouthLeft,
      ARBlendShapeLocationMouthLowerDownLeft, ARBlendShapeLocationMouthLowerDownRight, ARBlendShapeLocationMouthPressLeft,
      ARBlendShapeLocationMouthPressRight, ARBlendShapeLocationMouthPucker, ARBlendShapeLocationMouthRight,
      ARBlendShapeLocationMouthRollLower, ARBlendShapeLocationMouthRollUpper, ARBlendShapeLocationMouthShrugLower,
      ARBlendShapeLocationMouthShrugUpper, ARBlendShapeLocationMouthSmileLeft, ARBlendShapeLocationMouthSmileRight,
      ARBlendShapeLocationMouthStretchLeft, ARBlendShapeLocationMouthStretchRight, ARBlendShapeLocationMouthUpperUpLeft,
      ARBlendShapeLocationMouthUpperUpRight, ARBlendShapeLocationNoseSneerLeft, ARBlendShapeLocationNoseSneerRight,
      ARBlendShapeLocationTongueOut,
    ];
    for (NSNotificationName n in @[ UIApplicationDidEnterBackgroundNotification, UIApplicationWillTerminateNotification ]) {
      [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(alFondo) name:n object:nil];
    }
  }
  return self;
}

- (BOOL)prendida { return _corre; }
- (double)porSegundo { return _ritmo; }
- (NSString *)resumen
{
  if (!_corre || _ms <= 0) {
    return @"Apagada";
  }
  NSString *c = _fuente == AMFuenteFaceID ? @"Face ID" : _fuente == AMFuenteAtras ? @"atrás" : _fuente == AMFuenteAdelante ? @"adelante" : @"video";
  return [NSString stringWithFormat:@"%@ · %@ · %.0f ms · %.0f/s", c, _ultimoFino ? @"fina" : @"rápida", _ms, _ritmo];
}

- (void)alFondo
{
  if (_corre) {
    [self apagar];
    [NSNotificationCenter.defaultCenter postNotificationName:@"AMCamaraApagada" object:nil];
  }
}

#pragma mark - prender y apagar

- (void)prender:(BOOL)atras listo:(void (^)(NSString *_Nullable))listo
{
  /* En el iPhone simulado de las pruebas no hay cámara: se usa un video. */
  NSString *prueba = NSProcessInfo.processInfo.environment[@"MODO_ACTOR_VIDEO"];
  if (prueba.length) {
    [self prenderArchivo:prueba repetir:YES];
    listo(nil);
    return;
  }
  const AVAuthorizationStatus st = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
  if (st == AVAuthorizationStatusNotDetermined) {
    [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo
                             completionHandler:^(BOOL) {
                               dispatch_async(dispatch_get_main_queue(), ^{
                                 [self prender:atras listo:listo];
                               });
                             }];
    return;
  }
  if (st != AVAuthorizationStatusAuthorized) {
    listo(@"Blender no tiene permiso para usar la cámara. Actívalo en Ajustes del iPhone → Blender → Cámara.");
    return;
  }
  [self apagar];
  [self empezar];
  if (!atras && ARFaceTrackingConfiguration.isSupported) {
    _fuente = AMFuenteFaceID;
    [self seguirMovimiento];
    _ar = [ARSession new];
    _ar.delegate = self;
    _ar.delegateQueue = _entrada;
    [_ar runWithConfiguration:[self configuracion] options:ARSessionRunOptionResetTracking | ARSessionRunOptionRemoveExistingAnchors];
    listo(nil);
    return;
  }
  _fuente = atras ? AMFuenteAtras : AMFuenteAdelante;
  [self seguirMovimiento];
  NSString *error = [self prenderComun:atras];
  if (error) {
    [self apagar];
  }
  listo(error);
}

- (ARFaceTrackingConfiguration *)configuracion
{
  ARFaceTrackingConfiguration *c = [ARFaceTrackingConfiguration new];
  c.worldAlignment = ARWorldAlignmentGravity;
  c.maximumNumberOfTrackedFaces = 1;
  c.lightEstimationEnabled = NO;
  /* 30 por segundo alcanza y calienta menos; de esas, la imagen más grande que no pase de 1920. */
  ARVideoFormat *mejor = nil;
  for (ARVideoFormat *f in ARFaceTrackingConfiguration.supportedVideoFormats) {
    if (f.imageResolution.width > 1930) {
      continue;
    }
    const bool a = f.framesPerSecond <= 30, b = mejor.framesPerSecond <= 30;
    if (!mejor || (a && !b) || (a == b && f.imageResolution.width * f.imageResolution.height > mejor.imageResolution.width * mejor.imageResolution.height)) {
      mejor = f;
    }
  }
  if (mejor) {
    c.videoFormat = mejor;
  }
  return c;
}

- (NSString *)prenderComun:(BOOL)atras
{
  AVCaptureDevice *d = [AVCaptureDevice defaultDeviceWithDeviceType:AVCaptureDeviceTypeBuiltInWideAngleCamera
                                                          mediaType:AVMediaTypeVideo
                                                           position:atras ? AVCaptureDevicePositionBack : AVCaptureDevicePositionFront];
  NSError *e = nil;
  AVCaptureDeviceInput *in = d ? [AVCaptureDeviceInput deviceInputWithDevice:d error:&e] : nil;
  if (!in) {
    return e.localizedDescription ?: @"No encontré la cámara.";
  }
  _av = [AVCaptureSession new];
  _av.automaticallyConfiguresApplicationAudioSession = NO;
  [_av beginConfiguration];
  _av.sessionPreset = AVCaptureSessionPreset1280x720;
  if (![_av canAddInput:in]) {
    return @"La cámara está ocupada por otra app.";
  }
  [_av addInput:in];
  _salida = [AVCaptureVideoDataOutput new];
  _salida.alwaysDiscardsLateVideoFrames = YES;
  _salida.videoSettings = @{(id)kCVPixelBufferPixelFormatTypeKey : @(kCVPixelFormatType_32BGRA)};
  [_salida setSampleBufferDelegate:self queue:_entrada];
  if ([_av canAddOutput:_salida]) {
    [_av addOutput:_salida];
  }
  AVCaptureConnection *con = [_salida connectionWithMediaType:AVMediaTypeVideo];
  con.automaticallyAdjustsVideoMirroring = NO;
  if (con.isVideoMirroringSupported) {
    con.videoMirrored = NO;
  }
  [_av commitConfiguration];
  if ([d lockForConfiguration:nil]) {
    d.activeVideoMinFrameDuration = CMTimeMake(1, 30);
    d.activeVideoMaxFrameDuration = CMTimeMake(1, 30);
    [d unlockForConfiguration];
  }
  _focoAv = 0.5f / tanf(d.activeFormat.videoFieldOfView * float(M_PI) / 360.0f); /* por cada píxel de ancho */
  AVCaptureSession *av = _av;
  dispatch_async(_entrada, ^{
    [av startRunning];
  });
  return nil;
}

- (void)empezar
{
  _turno++;
  _corre = true;
  _ocupado = false;
  _seguro = false;
  _volteado = [AMAjuste(@"volteado") boolValue];
  _bien = _mal = 0;
  _giro = 0;
  _tAnterior = 0;
  _ritmo = 0;
  _lecturas = 0;
  _suma = 0;
  _decidido = false;
  _finoVivo = true; /* se prueba el lector fino; si va lento, se cambia solo */
}

- (void)seguirMovimiento
{
  _mov = _mov ?: [CMMotionManager new];
  _mov.deviceMotionUpdateInterval = 1.0 / 30;
  if (_mov.deviceMotionAvailable) {
    [_mov startDeviceMotionUpdates];
  }
}

- (void)apagar
{
  _turno++;
  _corre = false;
  [_ar pause];
  _ar.delegate = nil;
  _ar = nil;
  [_salida setSampleBufferDelegate:nil queue:nil];
  _salida = nil;
  AVCaptureSession *av = _av;
  _av = nil;
  if (av) {
    dispatch_async(_entrada, ^{
      [av stopRunning];
    });
  }
  [_mov stopDeviceMotionUpdates];
  const int turno = _turno;
  dispatch_async(_trabajo, ^{
    if (turno == self->_turno) {
      [self.lector soltar]; /* de verdad se cerró, no es un cambio de cámara */
    }
  });
  std::lock_guard<std::mutex> g(_llave);
  _ultima.cuadro = 0;
}

- (BOOL)ultima:(ActorLectura *)l desde:(uint32_t)cuadro
{
  std::lock_guard<std::mutex> g(_llave);
  if (_ultima.cuadro == 0 || _ultima.cuadro == cuadro) {
    return NO;
  }
  *l = _ultima;
  return YES;
}

#pragma mark - llegan imágenes

- (simd_float3)gravedadDelTelefono:(BOOL)atras hay:(bool *)hay
{
  CMDeviceMotion *m = _mov.deviceMotion;
  *hay = m != nil;
  const CMAcceleration g = m.gravity;
  return atras ? simd_make_float3(-g.y, -g.x, -g.z) : simd_make_float3(-g.y, g.x, g.z);
}

- (void)session:(ARSession *)s didUpdateFrame:(ARFrame *)f
{
  if (!_corre || _ocupado || ![self tocaYa:f.timestamp]) {
    return;
  }
  Vista v;
  const simd_float4x4 T = f.camera.transform;
  v.foco = f.camera.intrinsics.columns[0][0];
  /* Hacia dónde cae: lo dice ARKit con su propia cámara; el sensor del teléfono lo confirma. */
  const simd_float3 ar = simd_make_float3(-T.columns[0].y, T.columns[1].y, T.columns[2].y);
  bool hay = false;
  const simd_float3 tel = [self gravedadDelTelefono:NO hay:&hay];
  const simd_float3 tel2 = simd_make_float3(-tel.x, -tel.y, tel.z);
  if (!hay || simd_dot(ar, tel) > 0.8f || simd_dot(ar, tel2) > 0.8f) {
    v.gravedad = ar;
  }
  else {
    v.gravedad = tel;
  }
  v.hay_gravedad = simd_length(v.gravedad) > 0.5f;
  for (ARAnchor *a in f.anchors) {
    ARFaceAnchor *c = (ARFaceAnchor *)a;
    if (![a isKindOfClass:ARFaceAnchor.class] || !c.isTracked) {
      continue;
    }
    NSDictionary<ARBlendShapeLocation, NSNumber *> *b = c.blendShapes;
    for (int i = 0; i < 52; i++) {
      v.cara[i] = b[_lugares[i]].floatValue;
    }
    const simd_float4x4 M = simd_mul(simd_inverse(T), c.transform);
    v.cabeza = simd_matrix(simd_normalize(M.columns[0].xyz), simd_normalize(M.columns[1].xyz), simd_normalize(M.columns[2].xyz));
    v.hay_cara = v.hay_cabeza = true;
    break;
  }
  [self leer:f.capturedImage vista:v t:f.timestamp];
}

- (void)session:(ARSession *)s didFailWithError:(NSError *)error
{
  NSLog(@"[Modo Actor] ARKit: %@", error);
  dispatch_async(dispatch_get_main_queue(), ^{
    /* Sin Face ID también se puede: la cámara normal de adelante. */
    if (self->_ar == s && self->_corre) {
      [self apagar];
      [self empezar];
      self->_fuente = AMFuenteAdelante;
      [self seguirMovimiento];
      if ([self prenderComun:NO]) {
        [self apagar];
        [NSNotificationCenter.defaultCenter postNotificationName:@"AMCamaraApagada" object:nil];
      }
    }
  });
}

- (void)captureOutput:(AVCaptureOutput *)o didOutputSampleBuffer:(CMSampleBufferRef)m fromConnection:(AVCaptureConnection *)c
{
  const double t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(m));
  CVPixelBufferRef b = CMSampleBufferGetImageBuffer(m);
  if (!b || !_corre || _ocupado || ![self tocaYa:t]) {
    return;
  }
  Vista v;
  v.foco = _focoAv * MAX(CVPixelBufferGetWidth(b), CVPixelBufferGetHeight(b));
  bool hay = false;
  v.gravedad = [self gravedadDelTelefono:_fuente == AMFuenteAtras hay:&hay];
  v.hay_gravedad = hay;
  [self leer:b vista:v t:t];
}

- (BOOL)tocaYa:(double)t
{
  const NSProcessInfoThermalState calor = NSProcessInfo.processInfo.thermalState;
  double espera = AMSi(@"ligero") ? 1.0 / 14 : 1.0 / 32;
  if (calor >= NSProcessInfoThermalStateSerious) {
    espera = 1.0 / 10;
  }
  if (self.descanso && !self.fino) {
    espera = 0.5;
  }
  return t - _tAnterior >= espera || t < _tAnterior;
}

static simd_float3 girar_z(simd_float3 v, int k)
{
  return k == 90 ? simd_make_float3(-v.y, v.x, v.z) : k == 180 ? simd_make_float3(-v.x, -v.y, v.z) : k == 270 ? simd_make_float3(v.y, -v.x, v.z) : v;
}

/* Qué giro deja la imagen con el piso abajo. Cambia solo si el nuevo es claramente mejor. */
- (int)giroPara:(simd_float3)g
{
  int mejor = _giro;
  float m = girar_z(g, _giro).y + 0.25f;
  for (int k = 0; k < 360; k += 90) {
    const float y = girar_z(g, k).y;
    if (y > m) {
      m = y;
      mejor = k;
    }
  }
  return mejor;
}

- (void)leer:(CVPixelBufferRef)imagen vista:(Vista)v t:(double)t
{
  _ocupado = true;
  const double pasado = t - _tAnterior;
  _tAnterior = t;
  if (pasado > 0 && pasado < 2) {
    _ritmo = _ritmo > 0 ? _ritmo * 0.9 + 0.1 / pasado : 1 / pasado;
  }
  const int turno = _turno;
  CVPixelBufferRetain(imagen);
  dispatch_async(_trabajo, ^{
    if (turno == self->_turno) {
      [self procesar:imagen vista:v t:t];
    }
    CVPixelBufferRelease(imagen);
    self->_ocupado = false;
  });
}

- (void)procesar:(CVPixelBufferRef)imagen vista:(const Vista &)v t:(double)t
{
  @autoreleasepool {
    simd_float3 g = v.gravedad;
    if (_volteado && _fuente != AMFuenteArchivo) {
      g = simd_make_float3(-g.x, -g.y, g.z);
    }
    if (v.hay_gravedad) {
      _giro = [self giroPara:g];
    }
    ActorLectura l;
    memset(&l, 0, sizeof(l));
    l.version = ACTOR_VERSION;
    l.t = t;
    l.fuente = int(_fuente);
    l.foco = v.foco;
    if (v.hay_gravedad) {
      const simd_float3 q = girar_z(g, _giro);
      l.gravedad[0] = q.x;
      l.gravedad[1] = q.y;
      l.gravedad[2] = q.z;
      l.hay_gravedad = 1;
    }
    self.lector.manos = AMSi(@"manos");
    self.lector.cara = AMSi(@"cara");
    if (v.hay_cara && self.lector.cara) {
      memcpy(l.cara, v.cara, sizeof(l.cara));
      l.hay_cara = 1;
    }
    if (v.hay_cabeza) {
      /* Los ejes de la cámara giran junto con la imagen (aquí y es hacia arriba); si la imagen venía al
       * revés, la cabeza se voltea igual que la gravedad. */
      const float s = _volteado && _fuente != AMFuenteArchivo ? -1 : 1;
      for (int c = 0; c < 3; c++) {
        const simd_float3 a = v.cabeza.columns[c];
        const simd_float3 b = girar_z(simd_make_float3(s * a.x, -s * a.y, a.z), _giro);
        l.cabeza[c] = b.x;
        l.cabeza[3 + c] = -b.y;
        l.cabeza[6 + c] = b.z;
      }
      l.hay_cabeza = 1;
    }
    const bool fino = self.fino || (_finoVivo && !AMSi(@"ligero"));
    const double t0 = CACurrentMediaTime();
    [self.lector leer:imagen giro:_giro t:t salida:&l quieto:fino];
    const double ms = (CACurrentMediaTime() - t0) * 1000;
    _ms = _ms > 0 && ms < 400 ? _ms * 0.9 + ms * 0.1 : ms;
    _ultimoFino = fino;
    [self medir:ms fino:fino];
    [self revisarDerecho:l];
    std::lock_guard<std::mutex> s(_llave);
    l.cuadro = ++_cuadro ?: ++_cuadro;
    _ultima = l;
  }
}

/* El lector fino es más exacto pero más pesado: se queda solo si el iPhone lo aguanta. */
- (void)medir:(double)ms fino:(bool)fino
{
  if (_decidido || !fino || self.fino) {
    return;
  }
  if (++_lecturas <= 4) {
    return; /* las primeras incluyen la carga */
  }
  _suma += ms;
  if (_lecturas == 24) {
    _decidido = true;
    _finoVivo = _suma / 20 < 48;
    NSLog(@"[Modo Actor] lector fino: %.0f ms → %@", _suma / 20, _finoVivo ? @"se queda" : @"se cambia al rápido");
  }
}

/* Si las personas salen de cabeza, la imagen viene al revés de lo esperado: se corrige y se recuerda. */
- (void)revisarDerecho:(const ActorLectura &)l
{
  if (_seguro || !l.hay_cuerpo || !l.hay_gravedad || _fuente == AMFuenteArchivo) {
    return;
  }
  const float hombros = (l.cuerpo2d[23] + l.cuerpo2d[25]) / 2, caderas = (l.cuerpo2d[47] + l.cuerpo2d[49]) / 2;
  const float nariz = l.cuerpo2d[1];
  if (nariz < hombros && (hombros < caderas || l.cuerpo[23 * 4 + 3] < 0.4f)) {
    _mal = 0;
    if (++_bien > 12) {
      _seguro = true;
    }
  }
  else if (nariz > hombros) {
    _bien = 0;
    if (++_mal > 8) {
      _mal = 0;
      _volteado = !_volteado;
      AMPoner(@"volteado", @(_volteado));
    }
  }
}

#pragma mark - un video como si fuera la cámara (pruebas)

- (void)prenderArchivo:(NSString *)ruta repetir:(BOOL)repetir
{
  [self apagar];
  [self empezar];
  _fuente = AMFuenteArchivo;
  const int turno = _turno;
  /* Al lado del video puede haber un .json con el foco y la inclinación. */
  NSData *d = [NSData dataWithContentsOfFile:[ruta.stringByDeletingPathExtension stringByAppendingPathExtension:@"json"]];
  NSDictionary *j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    double base = 0;
    do {
      AVURLAsset *a = [AVURLAsset assetWithURL:[NSURL fileURLWithPath:ruta]];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
      AVAssetTrack *p = [a tracksWithMediaType:AVMediaTypeVideo].firstObject;
#pragma clang diagnostic pop
      AVAssetReader *r = p ? [AVAssetReader assetReaderWithAsset:a error:nil] : nil;
      if (!r) {
        NSLog(@"[Modo Actor] no se pudo abrir %@", ruta);
        return;
      }
      AVAssetReaderTrackOutput *o = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:p
                                                                              outputSettings:@{(id)kCVPixelBufferPixelFormatTypeKey : @(kCVPixelFormatType_32BGRA)}];
      [r addOutput:o];
      [r startReading];
      const double inicio = CACurrentMediaTime();
      double t = 0;
      while (turno == self->_turno) {
        CMSampleBufferRef m = [o copyNextSampleBuffer];
        if (!m) {
          break;
        }
        t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(m));
        const double falta = inicio + t - CACurrentMediaTime();
        if (falta > 0) {
          [NSThread sleepForTimeInterval:falta];
        }
        CVPixelBufferRef b = CMSampleBufferGetImageBuffer(m);
        if (b && !self->_ocupado && [self tocaYa:base + t + 1]) {
          Vista v;
          const float lado = MAX(CVPixelBufferGetWidth(b), CVPixelBufferGetHeight(b));
          v.foco = j[@"foco"] ? [j[@"foco"] floatValue] * lado / [j[@"ancho"] floatValue] : 0.78f * lado;
          NSArray *g = j[@"gravedad"];
          v.gravedad = g.count == 3 ? simd_make_float3([g[0] floatValue], [g[1] floatValue], [g[2] floatValue]) : simd_make_float3(0, 1, 0);
          v.hay_gravedad = true;
          [self leer:b vista:v t:base + t + 1];
        }
        CFRelease(m);
      }
      base += t + 1;
    } while (repetir && turno == self->_turno);
  });
}

@end
