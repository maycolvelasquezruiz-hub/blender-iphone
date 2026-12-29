/* SPDX-License-Identifier: GPL-2.0-or-later
 * Modo Actor: avisos con voz y órdenes habladas («pose», «graba», «corte», «sigue», «calibra»), para cuando
 * estás lejos del iPhone. La voz se reconoce dentro del iPhone cuando el sistema lo permite.
 * Preparar la voz o el micrófono puede tardar (a veces mucho): se hace en una cola aparte, nunca en el hilo que
 * dibuja a Blender. Lo demás (el estado y los avisos) vive en el hilo principal. */
#import "interno.h"
#import <Speech/Speech.h>

@interface AMVoz () <AVSpeechSynthesizerDelegate>
@property(atomic, strong) SFSpeechAudioBufferRecognitionRequest *pedido; /* el micrófono lo llena desde su hilo */
@end

@implementation AMVoz {
  dispatch_queue_t _cola;
  AVSpeechSynthesizer *_habla; /* solo desde la cola */
  AVAudioEngine *_motor;
  SFSpeechRecognizer *_rec;
  SFSpeechRecognitionTask *_tarea;
  NSUInteger _hechas; /* cuántas palabras ya se atendieron */
  double _callarHasta;
  int _turno, _intento;
  BOOL _quiereOir; /* desde que se pide el micrófono, aunque todavía se esté abriendo */
  void (^_dictado)(NSString *texto, BOOL fin);
  NSTimer *_silencio;
}

+ (instancetype)una
{
  static AMVoz *v;
  static dispatch_once_t u;
  dispatch_once(&u, ^{
    v = [AMVoz new];
  });
  return v;
}

- (instancetype)init
{
  if ((self = [super init])) {
    _cola = dispatch_queue_create("modoactor.voz", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
  }
  return self;
}

/* Desde la cola. */
- (void)sesion:(BOOL)microfono
{
  AVAudioSession *s = AVAudioSession.sharedInstance;
  NSError *e = nil;
  if (microfono) {
    [s setCategory:AVAudioSessionCategoryPlayAndRecord
              mode:AVAudioSessionModeDefault
           options:AVAudioSessionCategoryOptionDefaultToSpeaker | AVAudioSessionCategoryOptionMixWithOthers | AVAudioSessionCategoryOptionAllowBluetoothA2DP
             error:&e];
  }
  else {
    [s setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeDefault options:AVAudioSessionCategoryOptionMixWithOthers error:&e];
  }
  [s setActive:YES error:&e];
}

- (void)decir:(NSString *)texto
{
  if (!AMSi(@"hablar") || !texto.length) {
    return;
  }
  _callarHasta = CACurrentMediaTime() + 0.9 + texto.length * 0.085; /* que no se obedezca a sí misma */
  const double pedida = CACurrentMediaTime();
  const BOOL oyendo = _quiereOir;
  dispatch_async(_cola, ^{
    if (CACurrentMediaTime() - pedida > 2.5) {
      return; /* la voz tardó en estar lista: ya no viene al caso */
    }
    @try {
      if (!self->_habla) {
        self->_habla = [AVSpeechSynthesizer new];
        self->_habla.delegate = self;
      }
      if (!oyendo) {
        [self sesion:NO];
      }
      AVSpeechUtterance *u = [AVSpeechUtterance speechUtteranceWithString:texto];
      u.voice = [AVSpeechSynthesisVoice voiceWithLanguage:@"es-MX"] ?: [AVSpeechSynthesisVoice voiceWithLanguage:@"es-ES"];
      u.rate = AVSpeechUtteranceDefaultSpeechRate * 1.05f;
      if (CACurrentMediaTime() - pedida > 2.5) {
        return;
      }
      [self->_habla stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
      [self->_habla speakUtterance:u];
    }
    @catch (NSException *e) {
      NSLog(@"[Modo Actor] voz: %@", e.reason);
    }
  });
}

- (void)speechSynthesizer:(AVSpeechSynthesizer *)s didFinishSpeechUtterance:(AVSpeechUtterance *)u
{
  dispatch_async(dispatch_get_main_queue(), ^{
    self->_callarHasta = CACurrentMediaTime() + 0.5;
  });
}

#pragma mark - escuchar

- (void)permiso:(void (^)(NSString *error))listo
{
  [SFSpeechRecognizer requestAuthorization:^(SFSpeechRecognizerAuthorizationStatus st) {
    [AVAudioSession.sharedInstance requestRecordPermission:^(BOOL si) {
      dispatch_async(dispatch_get_main_queue(), ^{
        listo(st != SFSpeechRecognizerAuthorizationStatusAuthorized ? @"Falta el permiso de reconocimiento de voz (Ajustes del iPhone → Blender)." :
              !si                                                   ? @"Falta el permiso del micrófono (Ajustes del iPhone → Blender)." :
                                                                      nil);
      });
    }];
  }];
}

- (SFSpeechRecognizer *)reconocedor
{
  if (!_rec) {
    NSSet<NSLocale *> *hay = SFSpeechRecognizer.supportedLocales;
    NSMutableSet *ids = [NSMutableSet set];
    for (NSLocale *l in hay) {
      [ids addObject:[l.localeIdentifier stringByReplacingOccurrencesOfString:@"_" withString:@"-"]];
    }
    for (NSString *i in @[ @"es-PE", @"es-419", @"es-MX", @"es-US", @"es-ES" ]) {
      if ([ids containsObject:i]) {
        SFSpeechRecognizer *r = [[SFSpeechRecognizer alloc] initWithLocale:[NSLocale localeWithLocaleIdentifier:i]];
        if (r && (!_rec || (r.supportsOnDeviceRecognition && !_rec.supportsOnDeviceRecognition))) {
          _rec = r;
        }
        if (_rec.supportsOnDeviceRecognition) {
          break;
        }
      }
    }
  }
  return _rec;
}

- (void)escuchar:(BOOL)si
{
  _dictado = nil;
  if (!si) {
    [self parar];
    return;
  }
  [self permiso:^(NSString *error) {
    if (error) {
      AMAvisar(@"No te puedo escuchar", error);
      AMPoner(@"oir", @NO);
      return;
    }
    [self abrir];
  }];
}

- (void)dictar:(void (^)(NSString *texto, BOOL fin))alTexto
{
  [self permiso:^(NSString *error) {
    if (error) {
      AMAvisar(@"No te puedo escuchar", error);
      alTexto(@"", YES);
      return;
    }
    [self parar];
    self->_dictado = alTexto;
    [self abrir];
    [self esperarSilencio:6];
  }];
}

- (void)esperarSilencio:(double)seg
{
  [_silencio invalidate];
  __weak AMVoz *yo = self;
  _silencio = [NSTimer scheduledTimerWithTimeInterval:seg
                                              repeats:NO
                                                block:^(NSTimer *) {
                                                  [yo terminarDictado];
                                                }];
}

- (void)terminarDictado
{
  void (^d)(NSString *, BOOL) = _dictado;
  _dictado = nil;
  [_silencio invalidate];
  _silencio = nil;
  [self parar];
  if (d) {
    d(nil, YES);
  }
  if (AMSi(@"oir") && [AMPanel uno].abierto) {
    [self escuchar:YES];
  }
}

- (void)abrir
{
  [self parar];
  _quiereOir = YES;
  const int intento = _intento;
  dispatch_async(_cola, ^{
    NSString *error = nil;
    AVAudioEngine *m = nil;
    @try { /* el micrófono puede quejarse con una excepción (si cambian los audífonos, por ejemplo): que no cierre Blender */
      if (![self reconocedor].isAvailable) {
        error = @"El reconocimiento de voz en español no está disponible ahora.";
      }
      else {
        [self->_habla stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
        [self sesion:YES];
        m = [AVAudioEngine new];
        AVAudioInputNode *in = m.inputNode;
        AVAudioFormat *f = [in outputFormatForBus:0];
        if (f.sampleRate <= 0 || f.channelCount == 0) {
          error = @"El micrófono está ocupado por otra app.";
        }
        else {
          __weak AMVoz *yo = self;
          [in installTapOnBus:0
                   bufferSize:2048
                       format:f
                        block:^(AVAudioPCMBuffer *b, AVAudioTime *) {
                          [yo.pedido appendAudioPCMBuffer:b];
                        }];
          NSError *e = nil;
          if (![m startAndReturnError:&e]) {
            NSLog(@"[Modo Actor] micrófono: %@", e);
            error = @"No pude prender el micrófono.";
          }
        }
      }
    }
    @catch (NSException *e) {
      NSLog(@"[Modo Actor] micrófono: %@", e.reason);
      error = @"El micrófono está ocupado por otra app.";
    }
    dispatch_async(dispatch_get_main_queue(), ^{
      if (intento != self->_intento || error) {
        [self cerrar:m];
      }
      if (intento != self->_intento) {
        return; /* se pidió otra cosa mientras se abría */
      }
      if (error) {
        self->_quiereOir = NO;
        AMAvisar(@"No te puedo escuchar", error);
        if (self->_dictado) {
          [self terminarDictado];
        }
        return;
      }
      self->_motor = m;
      self->_escuchando = YES;
      [self nuevoPedido];
    });
  });
}

- (void)cerrar:(AVAudioEngine *)m
{
  if (!m) {
    return;
  }
  dispatch_async(_cola, ^{
    @try {
      [m.inputNode removeTapOnBus:0];
      [m stop];
    }
    @catch (NSException *e) {
      NSLog(@"[Modo Actor] micrófono: %@", e.reason);
    }
  });
}

- (void)nuevoPedido
{
  const int turno = ++_turno;
  [_tarea cancel];
  [self.pedido endAudio];
  _hechas = 0;
  SFSpeechAudioBufferRecognitionRequest *p = [SFSpeechAudioBufferRecognitionRequest new];
  p.shouldReportPartialResults = YES;
  if (_rec.supportsOnDeviceRecognition) {
    p.requiresOnDeviceRecognition = YES;
  }
  if (!_dictado) {
    p.contextualStrings = @[ @"pose", @"graba", @"corte", @"sigue", @"calibra", @"acción" ];
  }
  self.pedido = p;
  __weak AMVoz *yo = self;
  _tarea = [_rec recognitionTaskWithRequest:p
                              resultHandler:^(SFSpeechRecognitionResult *res, NSError *error) {
                                dispatch_async(dispatch_get_main_queue(), ^{
                                  AMVoz *y = yo;
                                  if (!y || turno != y->_turno || !y->_motor) {
                                    return;
                                  }
                                  if (res) {
                                    [y oido:res.bestTranscription.formattedString fin:res.isFinal];
                                  }
                                  if ((error || res.isFinal) && !y->_dictado) {
                                    /* Cada tanto el sistema corta: se vuelve a empezar. */
                                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, int64_t((error ? 0.8 : 0.1) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                      if (turno == y->_turno && y->_motor) {
                                        [y nuevoPedido];
                                      }
                                    });
                                  }
                                });
                              }];
}

- (void)oido:(NSString *)texto fin:(BOOL)fin
{
  if (_dictado) {
    _dictado(texto, NO);
    [self esperarSilencio:1.8];
    return;
  }
  NSArray<NSString *> *p = [[texto.lowercaseString stringByFoldingWithOptions:NSDiacriticInsensitiveSearch locale:nil]
      componentsSeparatedByCharactersInSet:NSCharacterSet.letterCharacterSet.invertedSet];
  p = [p filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
  if (CACurrentMediaTime() < _callarHasta) {
    _hechas = p.count;
    return;
  }
  static NSDictionary *ordenes = @{
    @"pose" : @"pose", @"poses" : @"pose", @"foto" : @"pose", @"posa" : @"pose",
    @"graba" : @"graba", @"grabar" : @"graba", @"accion" : @"graba",
    @"corte" : @"para", @"corta" : @"para", @"para" : @"para", @"alto" : @"para",
    @"sigue" : @"sigue", @"seguir" : @"sigue",
    @"calibra" : @"calibra", @"calibrar" : @"calibra",
  };
  for (NSUInteger i = MIN(_hechas, p.count); i < p.count; i++) {
    NSString *o = ordenes[p[i]];
    if (o) {
      _hechas = p.count;
      if (self.alOir) {
        self.alOir(o);
      }
      return;
    }
  }
}

- (void)parar
{
  _turno++;
  _intento++;
  _escuchando = _quiereOir = NO;
  [self cerrar:_motor];
  _motor = nil;
  [self.pedido endAudio];
  self.pedido = nil;
  [_tarea cancel];
  _tarea = nil;
}

@end
