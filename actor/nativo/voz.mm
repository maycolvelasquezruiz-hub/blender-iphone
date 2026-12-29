/* SPDX-License-Identifier: GPL-2.0-or-later
 * Modo Actor: avisos con voz y órdenes habladas («pose», «graba», «corte», «sigue», «calibra»), para cuando
 * estás lejos del iPhone. La voz se reconoce dentro del iPhone cuando el sistema lo permite. */
#import "interno.h"
#import <Speech/Speech.h>

@interface AMVoz () <AVSpeechSynthesizerDelegate>
@end

@implementation AMVoz {
  AVSpeechSynthesizer *_habla;
  AVAudioEngine *_motor;
  SFSpeechRecognizer *_rec;
  SFSpeechAudioBufferRecognitionRequest *_pedido;
  SFSpeechRecognitionTask *_tarea;
  NSUInteger _hechas; /* cuántas palabras ya se atendieron */
  double _callarHasta;
  int _turno;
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
  if (!_habla) {
    _habla = [AVSpeechSynthesizer new];
    _habla.delegate = self;
  }
  if (!_escuchando) {
    [self sesion:NO];
  }
  [_habla stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
  AVSpeechUtterance *u = [AVSpeechUtterance speechUtteranceWithString:texto];
  u.voice = [AVSpeechSynthesisVoice voiceWithLanguage:@"es-MX"] ?: [AVSpeechSynthesisVoice voiceWithLanguage:@"es-ES"];
  u.rate = AVSpeechUtteranceDefaultSpeechRate * 1.05f;
  _callarHasta = CACurrentMediaTime() + 0.9 + texto.length * 0.085; /* que no se obedezca a sí misma */
  [_habla speakUtterance:u];
}

- (void)speechSynthesizer:(AVSpeechSynthesizer *)s didFinishSpeechUtterance:(AVSpeechUtterance *)u
{
  _callarHasta = CACurrentMediaTime() + 0.5;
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

/* El micrófono puede quejarse con una excepción (por ejemplo, si cambian los audífonos): que no cierre Blender. */
- (void)abrir
{
  @try {
    [self abrirMicrofono];
  }
  @catch (NSException *e) {
    NSLog(@"[Modo Actor] micrófono: %@", e.reason);
    @try {
      [self parar];
    }
    @catch (NSException *) {
      _motor = nil;
    }
    AMAvisar(@"No te puedo escuchar", @"El micrófono está ocupado por otra app.");
  }
}

- (void)abrirMicrofono
{
  SFSpeechRecognizer *r = [self reconocedor];
  if (!r.isAvailable) {
    AMAvisar(@"No te puedo escuchar", @"El reconocimiento de voz en español no está disponible ahora.");
    return;
  }
  [_habla stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
  [self parar];
  [self sesion:YES];
  _motor = [AVAudioEngine new];
  AVAudioInputNode *in = _motor.inputNode;
  AVAudioFormat *f = [in outputFormatForBus:0];
  if (f.sampleRate <= 0 || f.channelCount == 0) {
    _motor = nil;
    AMAvisar(@"No te puedo escuchar", @"El micrófono está ocupado por otra app.");
    return;
  }
  [self nuevoPedido];
  __weak AMVoz *yo = self;
  [in installTapOnBus:0
           bufferSize:2048
               format:f
                block:^(AVAudioPCMBuffer *b, AVAudioTime *) {
                  AMVoz *y = yo;
                  if (y) {
                    [y->_pedido appendAudioPCMBuffer:b];
                  }
                }];
  NSError *e = nil;
  if (![_motor startAndReturnError:&e]) {
    NSLog(@"[Modo Actor] micrófono: %@", e);
    [self parar];
    return;
  }
  _escuchando = YES;
}

- (void)nuevoPedido
{
  const int turno = ++_turno;
  [_tarea cancel];
  [_pedido endAudio];
  _hechas = 0;
  SFSpeechAudioBufferRecognitionRequest *p = [SFSpeechAudioBufferRecognitionRequest new];
  p.shouldReportPartialResults = YES;
  if (_rec.supportsOnDeviceRecognition) {
    p.requiresOnDeviceRecognition = YES;
  }
  if (!_dictado) {
    p.contextualStrings = @[ @"pose", @"graba", @"corte", @"sigue", @"calibra", @"acción" ];
  }
  _pedido = p;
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
  _escuchando = NO;
  if (_motor) {
    [_motor.inputNode removeTapOnBus:0];
    [_motor stop];
    _motor = nil;
  }
  [_pedido endAudio];
  _pedido = nil;
  [_tarea cancel];
  _tarea = nil;
}

@end
