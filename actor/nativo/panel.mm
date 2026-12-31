/* SPDX-License-Identifier: GPL-2.0-or-later
 * Modo Actor: el botón flotante, la ventanita de la cámara, la barra y las cuentas regresivas. */
#import "interno.h"
#import <AudioToolbox/AudioToolbox.h>

/* Deja pasar los toques a Blender donde no hay ningún botón. */
@interface AMCapa : UIView
@end
@implementation AMCapa
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e
{
  UIView *v = [super hitTest:p withEvent:e];
  return v == self ? nil : v;
}
@end

@interface AMPrevia : UIView
- (void)ver:(id)imagen lectura:(const ActorLectura &)l espejo:(BOOL)espejo;
- (void)decir:(NSString *)texto color:(UIColor *)color;
@end

@implementation AMPrevia {
  CALayer *_giro, *_foto;
  CAShapeLayer *_huesos, *_puntos;
  UILabel *_texto;
  UIView *_dentro;
  CGFloat _aspecto;
}

- (instancetype)init
{
  if ((self = [super initWithFrame:CGRectMake(0, 0, 208, 180)])) {
    UIView *c;
    UIView *v = AMCristal(16, &c);
    v.frame = self.bounds;
    v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:v];
    _dentro = [[UIView alloc] initWithFrame:CGRectMake(4, 4, 200, 150)];
    _dentro.backgroundColor = UIColor.blackColor;
    _dentro.layer.cornerRadius = 12;
    _dentro.layer.cornerCurve = kCACornerCurveContinuous;
    _dentro.clipsToBounds = YES;
    [c addSubview:_dentro];
    _giro = [CALayer layer];
    _foto = [CALayer layer];
    _foto.contentsGravity = kCAGravityResize;
    [_giro addSublayer:_foto];
    _huesos = [CAShapeLayer layer];
    _huesos.strokeColor = [UIColor colorWithRed:0.35 green:0.95 blue:0.65 alpha:0.95].CGColor;
    _huesos.fillColor = nil;
    _huesos.lineWidth = 2;
    _huesos.lineCap = kCALineCapRound;
    [_giro addSublayer:_huesos];
    _puntos = [CAShapeLayer layer];
    _puntos.fillColor = UIColor.whiteColor.CGColor;
    [_giro addSublayer:_puntos];
    [_dentro.layer addSublayer:_giro];
    _texto = AMTexto(11.5, UIFontWeightSemibold, nil);
    _texto.translatesAutoresizingMaskIntoConstraints = YES;
    _texto.textAlignment = NSTextAlignmentCenter;
    _texto.numberOfLines = 1;
    _texto.adjustsFontSizeToFitWidth = YES;
    _texto.minimumScaleFactor = 0.7;
    _texto.frame = CGRectMake(8, 156, 192, 20);
    [c addSubview:_texto];
    _aspecto = 4.0 / 3;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = @"Lo que ve la cámara";
  }
  return self;
}

- (void)decir:(NSString *)t color:(UIColor *)c
{
  if (![_texto.text isEqualToString:t]) {
    _texto.text = t;
  }
  _texto.textColor = c;
}

- (void)ver:(id)imagen lectura:(const ActorLectura &)l espejo:(BOOL)espejo
{
  const CGFloat a = l.ancho / CGFloat(MAX(1, l.alto));
  if (fabs(a - _aspecto) > 0.02) {
    _aspecto = a;
    const CGFloat w = a > 1 ? 200 : 150 * a * 1.2, h = w / a;
    CGRect f = self.frame;
    f.size = CGSizeMake(w + 8, h + 30);
    self.frame = f;
    _dentro.frame = CGRectMake(4, 4, w, h);
    _texto.frame = CGRectMake(6, h + 6, w - 4, 20);
  }
  const CGSize s = _dentro.bounds.size;
  UIBezierPath *h = [UIBezierPath bezierPath], *p = [UIBezierPath bezierPath];
  if (l.hay_cuerpo) {
    static const int U[][2] = {{11, 12}, {11, 23}, {12, 24}, {23, 24}, {11, 13}, {13, 15}, {12, 14}, {14, 16}, {23, 25},
                               {25, 27}, {27, 31}, {24, 26}, {26, 28}, {28, 32}, {15, 19}, {16, 20}};
    auto pt = [&](int i) { return CGPointMake(l.cuerpo2d[i * 2] / l.ancho * s.width, l.cuerpo2d[i * 2 + 1] / l.alto * s.height); };
    for (const auto &u : U) {
      if (l.cuerpo[u[0] * 4 + 3] > 0.4f && l.cuerpo[u[1] * 4 + 3] > 0.4f) {
        [h moveToPoint:pt(u[0])];
        [h addLineToPoint:pt(u[1])];
      }
    }
    for (int i : {0, 11, 12, 13, 14, 15, 16, 23, 24, 25, 26, 27, 28}) {
      if (l.cuerpo[i * 4 + 3] > 0.4f) {
        const CGPoint q = pt(i);
        [p appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(q.x - 2, q.y - 2, 4, 4)]];
      }
    }
  }
  [CATransaction begin];
  [CATransaction setDisableActions:YES];
  _giro.transform = CATransform3DIdentity;
  _giro.frame = _dentro.bounds;
  _foto.frame = _giro.bounds;
  _giro.transform = CATransform3DMakeScale(espejo ? -1 : 1, 1, 1);
  _foto.contents = imagen;
  _huesos.path = h.CGPath;
  _puntos.path = p.CGPath;
  [CATransaction commit];
}

@end

/* ------------------------------------------------------------------------------------------------ */

@implementation AMPanel {
  AMCapa *_capa;
  UIView *_flotante, *_barra, *_toast, *_elegir;
  UILabel *_toastTexto, *_cuenta, *_tiempo;
  UIStackView *_fila;
  AMPrevia *_previa;
  AMChat *_chat;
  UIButton *_bPersonaje, *_bPose, *_bGrabar, *_bIA, *_bCamara;
  NSDictionary *_estado;
  NSTimer *_vigia, *_reloj;
  int _turnoCuenta, _turnoToast, _turnoVer;
  BOOL _contando;
  double _grabandoDesde;
  double _ultimaBuena;
  BOOL _despierto, _dormiaAntes;
  BOOL _conChat; /* con el chat abierto la ventanita se esconde: ese lado queda para ver la escena */
}

+ (instancetype)uno
{
  static AMPanel *p;
  static dispatch_once_t u;
  dispatch_once(&u, ^{
    p = [AMPanel new];
  });
  return p;
}

#pragma mark - armar

- (void)instalar
{
  if (_vigia) {
    return;
  }
  AMCarpeta();
  _vigia = [NSTimer timerWithTimeInterval:1
                                  repeats:YES
                                    block:^(NSTimer *) {
                                      [self cuidar];
                                    }];
  [NSRunLoop.mainRunLoop addTimer:_vigia forMode:NSRunLoopCommonModes];
  [NSNotificationCenter.defaultCenter addObserverForName:@"AMCamaraApagada"
                                                  object:nil
                                                   queue:NSOperationQueue.mainQueue
                                              usingBlock:^(NSNotification *) {
                                                if (self->_abierto) {
                                                  [self cerrar];
                                                }
                                              }];
  [self cuidarPruebas];
  [self cuidar];
}

/* Python deja una nota «probando_…» mientras prueba algo que en algún iPhone podría cerrar la app. Si al abrir la nota
 * sigue ahí, es que se cerró en ese momento: esa opción queda apagada. Al salir de la app se borra, para no confundirse. */
- (void)cuidarPruebas
{
  NSString *nota = [AMCarpeta() stringByAppendingPathComponent:@"probando_luces"];
  if ([NSFileManager.defaultManager fileExistsAtPath:nota]) {
    [NSFileManager.defaultManager removeItemAtPath:nota error:nil];
    AMPoner(@"ver_luces", @NO);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
      AMAvisar(@"Luces apagadas en la vista", @"La última vez, Blender se cerró mientras mostraba las luces en la pantalla, así que apagué esa parte. Todo lo "
                                              @"demás funciona igual. Puedes volver a prenderla en los Ajustes del Modo Actor.");
    });
  }
  [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification
                                                  object:nil
                                                   queue:NSOperationQueue.mainQueue
                                              usingBlock:^(NSNotification *) {
                                                [NSFileManager.defaultManager removeItemAtPath:nota error:nil];
                                              }];
}

/* Mientras actúas nadie toca la pantalla: que no se apague sola. Lo mismo mientras la IA hace una foto o un video. */
- (void)cuidarPantalla
{
  UIApplication *a = UIApplication.sharedApplication;
  if (_abierto || _chat.trabajando) {
    if (!_despierto) {
      _despierto = YES;
      _dormiaAntes = !a.idleTimerDisabled;
    }
    if (!a.idleTimerDisabled) {
      a.idleTimerDisabled = YES;
    }
  }
  else if (_despierto) {
    _despierto = NO;
    if (_dormiaAntes) {
      a.idleTimerDisabled = NO;
    }
  }
}

/* La capa vive en la ventana de Blender; si Blender cambia de ventana, se muda con él. */
- (void)cuidar
{
  [self cuidarPantalla];
  UIWindow *w = AMVentana();
  if (!w) {
    return;
  }
  if (!_capa) {
    _capa = [[AMCapa alloc] initWithFrame:w.bounds];
    _capa.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _capa.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [self ponerFlotante];
  }
  if (_capa.superview != w) {
    _capa.frame = w.bounds;
    [w addSubview:_capa];
  }
  /* Si hay una hoja o un aviso abierto, los botones quedan debajo. */
  UIView *presentada = w.rootViewController.presentedViewController.view;
  UIView *raiz = w.rootViewController.view;
  if (!presentada && raiz.superview == w && [w.subviews indexOfObject:_capa] < [w.subviews indexOfObject:raiz]) {
    [w bringSubviewToFront:_capa];
  }
}

- (void)ponerFlotante
{
  UIView *c;
  _flotante = AMCristal(26, &c);
  _flotante.frame = CGRectMake(0, 0, 52, 52);
  UIButton *b = AMBoton(@"figure.arms.open", @"", ^(UIButton *) {
    [self abrir];
  });
  b.translatesAutoresizingMaskIntoConstraints = YES;
  b.frame = _flotante.bounds;
  b.accessibilityLabel = @"Modo Actor";
  [c addSubview:b];
  [_capa addSubview:_flotante];
  [_flotante addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(moverFlotante:)]];
  [self acomodarFlotante:NO];
}

- (void)acomodarFlotante:(BOOL)animado
{
  const UIEdgeInsets s = AMVentana().safeAreaInsets;
  const CGSize t = _capa.bounds.size;
  const BOOL izq = [AMAjuste(@"boton_izq") boolValue];
  const CGFloat y = MIN(MAX([AMAjuste(@"boton_y") doubleValue], 0.12), 0.88) * t.height;
  const CGPoint c = CGPointMake(izq ? MAX(s.left, 8) + 41 : t.width - MAX(s.right, 8) - 41, y); /* en fila con los botones de la app */
  if (animado) {
    [UIView animateWithDuration:0.35
                          delay:0
         usingSpringWithDamping:0.8
          initialSpringVelocity:0
                        options:0
                     animations:^{
                       self->_flotante.center = c;
                     }
                     completion:nil];
  }
  else {
    _flotante.center = c;
  }
}

- (void)moverFlotante:(UIPanGestureRecognizer *)g
{
  const CGPoint d = [g translationInView:_capa];
  _flotante.center = CGPointMake(_flotante.center.x + d.x, _flotante.center.y + d.y);
  [g setTranslation:CGPointZero inView:_capa];
  if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) {
    AMPoner(@"boton_izq", @(_flotante.center.x < _capa.bounds.size.width / 2));
    AMPoner(@"boton_y", @(_flotante.center.y / _capa.bounds.size.height));
    [self acomodarFlotante:YES];
  }
}

- (void)armarBarra
{
  if (_barra || !_capa) {
    return;
  }
  UIView *c;
  _barra = AMCristal(20, &c);
  _barra.translatesAutoresizingMaskIntoConstraints = NO;
  [_capa addSubview:_barra];
  __weak AMPanel *yo = self;
  _bPersonaje = AMBoton(@"person.crop.circle", @"Personaje", nil);
  _bPersonaje.showsMenuAsPrimaryAction = YES;
  UIButton *cal = AMBoton(@"figure.stand", @"Calibrar", ^(UIButton *) {
    [yo calibrar];
  });
  _bPose = AMBoton(@"camera.viewfinder", @"Pose", ^(UIButton *) {
    [yo pose];
  });
  _bGrabar = AMBoton(@"record.circle", @"Grabar", ^(UIButton *) {
    [yo grabar];
  });
  _bIA = AMBoton(@"sparkles", @"IA", ^(UIButton *) {
    [yo alternarChat];
  });
  _bCamara = AMBoton(@"arrow.triangle.2.circlepath.camera", @"Cámara", ^(UIButton *) {
    AMPoner(@"atras", @(!AMSi(@"atras")));
    [yo prenderCamara];
  });
  UIButton *aj = AMBoton(@"gearshape", @"Ajustes", ^(UIButton *) {
    [yo mostrarAjustes];
  });
  UIButton *x = AMBoton(@"xmark", @"Salir", ^(UIButton *) {
    [yo cerrar];
  });
  _fila = [[UIStackView alloc] initWithArrangedSubviews:@[ _bPersonaje, cal, _bPose, _bGrabar, _bIA, _bCamara, aj, x ]];
  _fila.translatesAutoresizingMaskIntoConstraints = NO;
  _fila.distribution = UIStackViewDistributionFillEqually;
  [c addSubview:_fila];
  UILayoutGuide *g = _capa.safeAreaLayoutGuide;
  [NSLayoutConstraint activateConstraints:@[
    [_fila.topAnchor constraintEqualToAnchor:c.topAnchor constant:2],
    [_fila.bottomAnchor constraintEqualToAnchor:c.bottomAnchor constant:-2],
    [_fila.leadingAnchor constraintEqualToAnchor:c.leadingAnchor constant:6],
    [_fila.trailingAnchor constraintEqualToAnchor:c.trailingAnchor constant:-6],
    [_fila.heightAnchor constraintEqualToConstant:52],
    [_bPose.widthAnchor constraintEqualToConstant:66],
    [_barra.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-6],
    [_barra.centerXAnchor constraintEqualToAnchor:g.centerXAnchor],
  ]];

  _previa = [AMPrevia new];
  NSArray *lugar = AMAjuste(@"previa_lugar");
  const UIEdgeInsets s = AMVentana().safeAreaInsets;
  _previa.frame = CGRectOffset(_previa.bounds, lugar.count == 2 ? [lugar[0] doubleValue] : MAX(s.left, 8) + 108,
                               lugar.count == 2 ? [lugar[1] doubleValue] : 44);
  [_previa addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(moverPrevia:)]];
  [_capa addSubview:_previa];
  _barra.hidden = _previa.hidden = YES; /* hasta que se abra: un aviso puede llegar antes */

  _cuenta = AMTexto(190, UIFontWeightBold, UIColor.whiteColor);
  _cuenta.textAlignment = NSTextAlignmentCenter;
  _cuenta.layer.shadowOpacity = 0.6;
  _cuenta.layer.shadowRadius = 18;
  _cuenta.layer.shadowOffset = CGSizeZero;
  _cuenta.userInteractionEnabled = NO;
  _cuenta.hidden = YES;
  [_capa addSubview:_cuenta];

  _tiempo = AMTexto(22, UIFontWeightBold, UIColor.systemRedColor);
  _tiempo.font = [UIFont monospacedDigitSystemFontOfSize:22 weight:UIFontWeightBold];
  _tiempo.layer.shadowOpacity = 0.7;
  _tiempo.layer.shadowRadius = 4;
  _tiempo.layer.shadowOffset = CGSizeZero;
  _tiempo.hidden = YES;
  [_capa addSubview:_tiempo];

  UIView *t;
  _toast = AMCristal(16, &t);
  _toast.translatesAutoresizingMaskIntoConstraints = NO;
  _toast.userInteractionEnabled = NO;
  _toast.hidden = YES;
  _toastTexto = AMTexto(15, UIFontWeightSemibold, nil);
  _toastTexto.textAlignment = NSTextAlignmentCenter;
  [t addSubview:_toastTexto];
  [_capa addSubview:_toast];
  [NSLayoutConstraint activateConstraints:@[
    [_cuenta.centerXAnchor constraintEqualToAnchor:_capa.centerXAnchor],
    [_cuenta.centerYAnchor constraintEqualToAnchor:_capa.centerYAnchor constant:-10],
    [_tiempo.centerXAnchor constraintEqualToAnchor:_capa.centerXAnchor],
    [_tiempo.bottomAnchor constraintEqualToAnchor:_barra.topAnchor constant:-6],
    [_toastTexto.topAnchor constraintEqualToAnchor:t.topAnchor constant:10],
    [_toastTexto.bottomAnchor constraintEqualToAnchor:t.bottomAnchor constant:-10],
    [_toastTexto.leadingAnchor constraintEqualToAnchor:t.leadingAnchor constant:16],
    [_toastTexto.trailingAnchor constraintEqualToAnchor:t.trailingAnchor constant:-16],
    [_toast.topAnchor constraintEqualToAnchor:g.topAnchor constant:52],
    [_toast.centerXAnchor constraintEqualToAnchor:g.centerXAnchor],
    [_toast.widthAnchor constraintLessThanOrEqualToConstant:460],
  ]];
}

- (void)moverPrevia:(UIPanGestureRecognizer *)g
{
  const CGPoint d = [g translationInView:_capa];
  const CGSize t = _capa.bounds.size, m = _previa.bounds.size;
  CGPoint o = CGPointMake(_previa.frame.origin.x + d.x, _previa.frame.origin.y + d.y);
  o.x = MIN(MAX(o.x, 4), t.width - m.width - 4);
  o.y = MIN(MAX(o.y, 4), t.height - m.height - 4);
  _previa.frame = CGRectMake(o.x, o.y, m.width, m.height);
  [g setTranslation:CGPointZero inView:_capa];
  if (g.state == UIGestureRecognizerStateEnded) {
    AMPoner(@"previa_lugar", @[ @(o.x), @(o.y) ]);
  }
}

#pragma mark - abrir y cerrar

- (void)abrir
{
  if (_abierto) {
    return;
  }
  [self cuidar];
  if (!_capa.window) {
    NSLog(@"[Modo Actor] todavía no hay ventana");
    return;
  }
  [self armarBarra];
  _abierto = YES;
  _flotante.hidden = YES;
  for (UIView *v in @[ _barra, _previa ]) {
    v.hidden = NO;
    v.alpha = 0;
    [UIView animateWithDuration:0.25
                     animations:^{
                       v.alpha = 1;
                     }];
  }
  _previa.hidden = !AMSi(@"previa") || _conChat;
  [_previa decir:@"Abriendo la cámara…" color:UIColor.whiteColor];
  AMOrden(@{@"que" : @"abrir"});
  [self prenderCamara];
  if (AMSi(@"oir")) {
    [[AMVoz una] escuchar:YES];
  }
  __weak AMPanel *yo = self;
  [AMVoz una].alOir = ^(NSString *o) {
    [yo orden:o];
  };
  if (![AMAjuste(@"visto") boolValue]) {
    AMPoner(@"visto", @YES);
    AMAvisar(@"Modo Actor",
             @"1. Apoya el iPhone de lado, a la altura de tu cintura, y aléjate unos dos metros y medio hasta que se te vea completo.\n"
             @"2. Toca Calibrar y quédate derecho un momento.\n"
             @"3. Muévete: tu personaje te copia como un espejo.\n\n"
             @"Pose guarda una pose. Grabar guarda el movimiento. Lo que ve tu cámara no se guarda ni sale del iPhone.");
  }
}

- (void)cerrar
{
  if (!_abierto) {
    return;
  }
  _abierto = NO;
  _turnoCuenta++;
  _contando = NO;
  _cuenta.hidden = _tiempo.hidden = YES;
  [_reloj invalidate];
  _reloj = nil;
  [[AMCamara una] apagar];
  [[AMVoz una] escuchar:NO];
  AMOrden(@{@"que" : @"cerrar"});
  [self quitarElegir];
  _chat.hidden = YES;
  _conChat = NO;
  [_chat endEditing:YES];
  [self marcar:_bIA si:NO];
  for (UIView *v in @[ _barra, _previa ]) {
    [UIView animateWithDuration:0.2
        animations:^{
          v.alpha = 0;
        }
        completion:^(BOOL) {
          v.hidden = !self->_abierto;
        }];
  }
  _flotante.hidden = NO;
}

- (void)prenderCamara
{
  const BOOL atras = AMSi(@"atras");
  const int turno = ++_turnoVer;
  _ultimaBuena = 0;
  AMCamara *cam = [AMCamara una];
  __weak AMPanel *yo = self;
  cam.lector.alVer = ^(CGImageRef img, const ActorLectura *l) {
    const ActorLectura copia = *l;
    id foto = (__bridge id)img;
    dispatch_async(dispatch_get_main_queue(), ^{
      AMPanel *y = yo;
      if (y && y->_abierto && turno == y->_turnoVer) {
        [y verLectura:copia foto:foto];
      }
    });
  };
  [cam prender:atras
         listo:^(NSString *error) {
           if (error) {
             [yo.previaVista decir:@"Sin cámara" color:UIColor.systemOrangeColor];
             AMAvisar(@"Cámara", error);
           }
         }];
}

- (AMPrevia *)previaVista { return _previa; }

- (void)verLectura:(const ActorLectura &)l foto:(id)foto
{
  _previa.hidden = !AMSi(@"previa") || _conChat;
  [_previa ver:foto lectura:l espejo:l.fuente != AMFuenteAtras];
  /* Qué se ve, en palabras. */
  NSString *t;
  UIColor *c = UIColor.systemGreenColor;
  AMLector *lec = [AMCamara una].lector;
  if (!l.hay_cuerpo && !l.hay_cara) {
    t = lec.problema ?: @"No te veo: ponte frente al iPhone";
    c = UIColor.systemOrangeColor;
  }
  else {
    const bool hombros = l.hay_cuerpo && MIN(l.cuerpo[11 * 4 + 3], l.cuerpo[12 * 4 + 3]) > 0.5f;
    const bool pies = l.hay_cuerpo && MIN(l.cuerpo[27 * 4 + 3], l.cuerpo[28 * 4 + 3]) > 0.45f &&
                      MAX(l.cuerpo2d[27 * 2 + 1], l.cuerpo2d[28 * 2 + 1]) < l.alto;
    const int manos = l.hay_mano_i + l.hay_mano_d;
    NSMutableArray *v = [NSMutableArray array];
    [v addObject:pies ? @"cuerpo entero" : hombros ? @"medio cuerpo" : @"solo cara"];
    if (manos) {
      [v addObject:manos == 2 ? @"2 manos" : @"1 mano"];
    }
    if (l.hay_cara && (pies || hombros)) {
      [v addObject:@"cara"];
    }
    t = [NSString stringWithFormat:@"Veo: %@ · %.0f/s", [v componentsJoinedByString:@", "], [AMCamara una].porSegundo];
    if (!pies && hombros) {
      c = UIColor.systemYellowColor;
    }
  }
  [_previa decir:t color:c];
}

#pragma mark - acciones

- (void)orden:(NSString *)o
{
  if (!_abierto) {
    return;
  }
  if ([o isEqualToString:@"pose"]) {
    [self contar:MIN(3, [AMAjuste(@"espera") intValue]) fino:YES al:@{@"que" : @"pose"}];
  }
  else if ([o isEqualToString:@"graba"] && ![self grabando]) {
    [self contar:MIN(3, [AMAjuste(@"espera") intValue]) fino:NO al:@{@"que" : @"grabar"}];
  }
  else if ([o isEqualToString:@"para"]) {
    if (_contando) {
      [self cancelarCuenta];
    }
    else if ([self grabando]) {
      AMOrden(@{@"que" : @"parar", @"por" : @"voz"});
    }
  }
  else if ([o isEqualToString:@"sigue"]) {
    AMOrden(@{@"que" : @"seguir"});
  }
  else if ([o isEqualToString:@"calibra"]) {
    [self calibrar:3];
  }
}

- (NSArray<NSString *> *)personajes { return _estado[@"personajes"] ?: @[]; }
- (BOOL)grabando { return [_estado[@"modo"] isEqual:@"grabando"]; }
- (BOOL)quieto { return [_estado[@"modo"] isEqual:@"quieto"]; }

- (void)calibrar { [self calibrar:MAX(3, [AMAjuste(@"espera") intValue])]; }

- (void)calibrar:(int)segundos
{
  if (_contando) {
    [self cancelarCuenta];
    return;
  }
  [self toast:@"Párate derecho, brazos sueltos, mirando al iPhone y con la cara tranquila" segundos:4];
  [[AMVoz una] decir:@"Párate derecho, mirando al iPhone, con la cara tranquila"];
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, int64_t((AMSi(@"hablar") ? 2.6 : 0.4) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
    if (self->_abierto) {
      [self contar:segundos fino:YES al:@{@"que" : @"calibrar"}];
    }
  });
}

- (void)pose
{
  if (_contando) {
    [self cancelarCuenta];
  }
  else if ([self quieto]) {
    AMOrden(@{@"que" : @"seguir"});
  }
  else {
    [self contar:[AMAjuste(@"espera") intValue] fino:YES al:@{@"que" : @"pose"}];
  }
}

- (void)grabar
{
  if (_contando) {
    [self cancelarCuenta];
  }
  else if ([self grabando]) {
    AMOrden(@{@"que" : @"parar", @"por" : @"boton"});
  }
  else {
    [self contar:[AMAjuste(@"espera") intValue] fino:NO al:@{@"que" : @"grabar"}];
  }
}

- (void)cancelarCuenta
{
  _turnoCuenta++;
  _contando = NO;
  _cuenta.hidden = YES;
  [AMCamara una].fino = NO;
  [self pintarBotones];
}

/* 3, 2, 1… con número grande, sonido y vibración; al final manda la orden a Blender. */
- (void)contar:(int)n fino:(BOOL)fino al:(NSDictionary *)orden
{
  if (_contando) {
    return;
  }
  if ([self quieto] && ![orden[@"que"] isEqual:@"seguir"]) {
    AMOrden(@{@"que" : @"seguir"}); /* que vuelva a copiarte mientras te acomodas */
  }
  _contando = YES;
  [AMCamara una].descanso = NO;
  [AMCamara una].fino = fino;
  [self pintarBotones];
  [self paso:MAX(n, 0) turno:++_turnoCuenta orden:orden];
}

- (void)paso:(int)n turno:(int)turno orden:(NSDictionary *)orden
{
  if (turno != _turnoCuenta || !_abierto) {
    return;
  }
  if (n <= 0) {
    _contando = NO;
    _cuenta.hidden = YES;
    AMOrden(orden);
    if ([orden[@"que"] isEqual:@"pose"]) {
      AudioServicesPlaySystemSound(1108); /* el clic de la cámara */
      AMToque(YES);
      UIView *f = [[UIView alloc] initWithFrame:_capa.bounds];
      f.backgroundColor = UIColor.whiteColor;
      f.userInteractionEnabled = NO;
      [_capa addSubview:f];
      [UIView animateWithDuration:0.35
          animations:^{
            f.alpha = 0;
          }
          completion:^(BOOL) {
            [f removeFromSuperview];
          }];
    }
    else if ([orden[@"que"] isEqual:@"grabar"]) {
      AudioServicesPlaySystemSound(1117);
      AMToque(YES);
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, int64_t(1.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      if (!self->_contando) {
        [AMCamara una].fino = NO;
      }
    });
    [self pintarBotones];
    return;
  }
  _cuenta.text = @(n).stringValue;
  _cuenta.hidden = NO;
  _cuenta.transform = CGAffineTransformMakeScale(1.25, 1.25);
  _cuenta.alpha = 1;
  [UIView animateWithDuration:0.8
                   animations:^{
                     self->_cuenta.transform = CGAffineTransformMakeScale(0.85, 0.85);
                     self->_cuenta.alpha = 0.55;
                   }];
  AMToque(NO);
  if (n <= 3) {
    AudioServicesPlaySystemSound(1103);
  }
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
    [self paso:n - 1 turno:turno orden:orden];
  });
}

- (void)mostrarAjustes { AMMostrarHoja(); }
- (UIViewController *)raiz { return _capa.window.rootViewController; }

- (void)alternarChat
{
  if (!_chat && _barra) {
    _chat = [[AMChat alloc] initWithFrame:CGRectZero];
    _chat.translatesAutoresizingMaskIntoConstraints = NO;
    [_capa addSubview:_chat];
    UILayoutGuide *g = _capa.safeAreaLayoutGuide;
    NSLayoutConstraint *ancho = [_chat.widthAnchor constraintEqualToConstant:348];
    [NSLayoutConstraint activateConstraints:@[
      ancho,
      [_chat.topAnchor constraintEqualToAnchor:_capa.topAnchor constant:8],
      [_chat.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-4],
      [_chat.bottomAnchor constraintLessThanOrEqualToAnchor:_capa.keyboardLayoutGuide.topAnchor constant:-6],
    ]];
    NSLayoutConstraint *bajo = [_chat.bottomAnchor constraintEqualToAnchor:_barra.topAnchor constant:-8];
    bajo.priority = UILayoutPriorityDefaultHigh;
    bajo.active = YES;
    _chat.hidden = YES;
    __weak AMPanel *yo = self;
    _chat.alCerrar = ^{
      [yo alternarChat];
    };
  }
  const BOOL ver = _chat.hidden;
  _conChat = ver;
  _previa.hidden = !AMSi(@"previa") || ver || !_abierto;
  _chat.hidden = NO;
  [_capa bringSubviewToFront:_chat];
  _chat.alpha = ver ? 0 : 1;
  [UIView animateWithDuration:0.22
      animations:^{
        self->_chat.alpha = ver ? 1 : 0;
      }
      completion:^(BOOL) {
        self->_chat.hidden = !ver;
      }];
  if (!ver) {
    [_chat endEditing:YES];
  }
  [self marcar:_bIA si:ver];
  AMOrden(@{@"que" : @"panel_ia", @"abierto" : @(ver)}); /* el personaje se corre para que el chat no lo tape */
}

#pragma mark - mostrar

- (void)marcar:(UIButton *)b si:(BOOL)si
{
  UIButtonConfiguration *c = b.configuration;
  c.baseForegroundColor = si ? UIColor.systemOrangeColor : UIColor.whiteColor;
  b.configuration = c;
}

- (void)boton:(UIButton *)b simbolo:(NSString *)s nombre:(NSString *)n color:(UIColor *)color
{
  UIButtonConfiguration *c = b.configuration;
  c.image = [UIImage systemImageNamed:s];
  c.attributedTitle = [[NSAttributedString alloc] initWithString:n attributes:@{NSFontAttributeName : [UIFont systemFontOfSize:10.5 weight:UIFontWeightMedium]}];
  c.titleLineBreakMode = NSLineBreakByTruncatingTail;
  c.baseForegroundColor = color;
  b.configuration = c;
  b.accessibilityLabel = n;
}

- (void)pintarBotones
{
  const BOOL g = [self grabando], q = [self quieto];
  if (_contando) {
    [self boton:_bPose simbolo:@"xmark.circle" nombre:@"Cancelar" color:UIColor.systemOrangeColor];
  }
  else if (q) {
    [self boton:_bPose simbolo:@"play.circle" nombre:@"Seguir" color:UIColor.systemGreenColor];
  }
  else {
    [self boton:_bPose simbolo:@"camera.viewfinder" nombre:@"Pose" color:UIColor.whiteColor];
  }
  [self boton:_bGrabar simbolo:g ? @"stop.circle.fill" : @"record.circle" nombre:g ? @"Parar" : @"Grabar" color:g ? UIColor.systemRedColor : UIColor.whiteColor];
  NSString *nombre = [_estado[@"personaje"] isKindOfClass:NSString.class] ? _estado[@"personaje"] : @"Personaje";
  [self boton:_bPersonaje simbolo:@"person.crop.circle" nombre:nombre color:UIColor.whiteColor];
  _tiempo.hidden = !g;
}

- (void)armarMenu
{
  NSMutableArray *hijos = [NSMutableArray array], *traer = [NSMutableArray array];
  for (NSString *n in _estado[@"personajes"]) {
    UIAction *a = [UIAction actionWithTitle:n
                                      image:[UIImage systemImageNamed:@"person.fill"]
                                 identifier:nil
                                    handler:^(UIAction *) {
                                      AMOrden(@{@"que" : @"personaje", @"nombre" : n});
                                    }];
    a.state = [n isEqual:_estado[@"personaje"]] ? UIMenuElementStateOn : UIMenuElementStateOff;
    [hijos addObject:a];
  }
  for (NSDictionary *d in _estado[@"traer"]) {
    [traer addObject:[UIAction actionWithTitle:[@"Traer a " stringByAppendingString:d[@"titulo"]]
                                         image:[UIImage systemImageNamed:@"person.badge.plus"]
                                    identifier:nil
                                       handler:^(UIAction *) {
                                         AMOrden(@{@"que" : @"traer", @"cual" : d[@"id"]});
                                       }]];
  }
  UIMenu *t = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:traer];
  [hijos addObject:t];
  if ([_estado[@"personajes"] count]) {
    UIAction *f = [UIAction actionWithTitle:@"Verlo de frente"
                                      image:[UIImage systemImageNamed:@"person.fill.viewfinder"]
                                 identifier:nil
                                    handler:^(UIAction *) {
                                      AMOrden(@{@"que" : @"de_frente"});
                                    }];
    [hijos addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[ f ]]];
  }
  _bPersonaje.menu = [UIMenu menuWithTitle:@"¿A quién mueves?" children:hijos];
}

/* Si en la escena no hay ningún personaje que sirva, se ofrecen los que vienen incluidos. */
- (void)ofrecer
{
  if ([_estado[@"personajes"] count] || !_abierto || _elegir) {
    return;
  }
  UIView *c;
  _elegir = AMCristal(22, &c);
  _elegir.translatesAutoresizingMaskIntoConstraints = NO;
  [_capa addSubview:_elegir];
  UILabel *t = AMTexto(17, UIFontWeightBold, nil);
  t.text = @"¿Con quién actúas?";
  t.textAlignment = NSTextAlignmentCenter;
  UIStackView *f = [UIStackView new];
  f.spacing = 10;
  f.distribution = UIStackViewDistributionFillEqually;
  for (NSDictionary *d in _estado[@"traer"]) {
    UIButtonConfiguration *k = [UIButtonConfiguration filledButtonConfiguration];
    k.title = d[@"titulo"];
    k.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    k.baseBackgroundColor = UIColor.systemOrangeColor;
    k.contentInsets = NSDirectionalEdgeInsetsMake(10, 22, 10, 22);
    __weak AMPanel *yo = self;
    [f addArrangedSubview:[UIButton buttonWithConfiguration:k
                                              primaryAction:[UIAction actionWithHandler:^(UIAction *) {
                                                AMToque(NO);
                                                AMOrden(@{@"que" : @"traer", @"cual" : d[@"id"]});
                                                [yo quitarElegir];
                                              }]]];
  }
  UIStackView *v = [[UIStackView alloc] initWithArrangedSubviews:@[ t, f ]];
  v.axis = UILayoutConstraintAxisVertical;
  v.spacing = 14;
  v.translatesAutoresizingMaskIntoConstraints = NO;
  [c addSubview:v];
  [NSLayoutConstraint activateConstraints:@[
    [v.topAnchor constraintEqualToAnchor:c.topAnchor constant:18],
    [v.bottomAnchor constraintEqualToAnchor:c.bottomAnchor constant:-18],
    [v.leadingAnchor constraintEqualToAnchor:c.leadingAnchor constant:22],
    [v.trailingAnchor constraintEqualToAnchor:c.trailingAnchor constant:-22],
    [_elegir.centerXAnchor constraintEqualToAnchor:_capa.centerXAnchor],
    [_elegir.centerYAnchor constraintEqualToAnchor:_capa.centerYAnchor],
  ]];
}

- (void)quitarElegir
{
  [_elegir removeFromSuperview];
  _elegir = nil;
}

- (void)toast:(NSString *)t segundos:(double)s
{
  if (!_toast) {
    return;
  }
  const int turno = ++_turnoToast;
  _toastTexto.text = t;
  _toast.hidden = NO;
  _toast.alpha = 1;
  [_capa bringSubviewToFront:_toast];
  UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, t);
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, int64_t(s * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
    if (turno == self->_turnoToast) {
      [UIView animateWithDuration:0.3
          animations:^{
            self->_toast.alpha = 0;
          }
          completion:^(BOOL) {
            if (turno == self->_turnoToast) {
              self->_toast.hidden = YES;
            }
          }];
    }
  });
}

/* Un tropiezo en la pantalla nunca debe cerrar Blender con el trabajo sin guardar. */
- (void)recibir:(NSDictionary *)a
{
  @try {
    [self atenderAviso:a];
  }
  @catch (NSException *e) {
    NSLog(@"[Modo Actor] %@: %@", e.name, e.reason);
  }
}

- (void)atenderAviso:(NSDictionary *)a
{
  NSString *que = a[@"que"];
  if ([que isEqual:@"estado"]) {
    const BOOL antes = [self grabando];
    _estado = a;
    [AMCamara una].descanso = [self quieto] && !_contando;
    if (!_barra) {
      return;
    }
    [self pintarBotones];
    [self armarMenu];
    if ([a[@"personajes"] count]) {
      [self quitarElegir];
    }
    else {
      [self ofrecer];
    }
    if ([self grabando] && !antes) {
      _grabandoDesde = CACurrentMediaTime();
      __weak AMPanel *yo = self;
      [_reloj invalidate];
      _reloj = [NSTimer scheduledTimerWithTimeInterval:0.1
                                               repeats:YES
                                                 block:^(NSTimer *t) {
                                                   [yo cronometro:t];
                                                 }];
    }
  }
  else if ([que isEqual:@"aviso"]) {
    [self armarBarra];
    [self toast:a[@"texto"] segundos:MAX(2.4, [a[@"texto"] length] * 0.06)];
    if ([a[@"voz"] isKindOfClass:NSString.class]) {
      [[AMVoz una] decir:a[@"voz"]];
    }
  }
  else if ([que isEqual:@"guardar_en_fotos"]) {
    actor_a_fotos([a[@"ruta"] UTF8String], [a[@"video"] boolValue]);
  }
  else {
    [NSNotificationCenter.defaultCenter postNotificationName:@"AMAviso" object:nil userInfo:a];
    if ([que isEqual:@"chat"]) {
      if (!_chat) {
        [self armarBarra];
        [self alternarChat];
      }
      [_chat recibir:a];
    }
  }
}

- (void)cronometro:(NSTimer *)t
{
  if (![self grabando]) {
    [t invalidate];
    return;
  }
  const double s = CACurrentMediaTime() - _grabandoDesde;
  _tiempo.text = [NSString stringWithFormat:@"● %d:%04.1f", int(s) / 60, fmod(s, 60)];
  const int tope = [AMAjuste(@"duracion") intValue];
  if (tope > 0 && s >= tope) {
    [t invalidate];
    AMOrden(@{@"que" : @"parar"});
  }
}

@end
