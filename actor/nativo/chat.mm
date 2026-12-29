/* SPDX-License-Identifier: GPL-2.0-or-later
 * Modo Actor: la conversación con la IA. Se le escribe o se le habla; muestra lo que va haciendo, lo que
 * cuesta antes de gastar, y las fotos y videos que salen. */
#import "interno.h"
#import <AVKit/AVKit.h>
#import <PhotosUI/PhotosUI.h>

/* --- ver una foto a pantalla completa --- */
@interface AMFoto : UIViewController <UIScrollViewDelegate>
@property(nonatomic) NSString *ruta;
@end

@implementation AMFoto {
  UIImageView *_v;
}

- (void)viewDidLoad
{
  [super viewDidLoad];
  self.view.backgroundColor = UIColor.blackColor;
  UIScrollView *s = [[UIScrollView alloc] initWithFrame:self.view.bounds];
  s.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  s.maximumZoomScale = 6;
  s.delegate = self;
  s.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
  [self.view addSubview:s];
  _v = [[UIImageView alloc] initWithImage:[UIImage imageWithContentsOfFile:self.ruta]];
  _v.contentMode = UIViewContentModeScaleAspectFit;
  _v.frame = s.bounds;
  _v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  [s addSubview:_v];
  __weak AMFoto *yo = self;
  UIButton *x = AMBoton(@"xmark", @"Cerrar", ^(UIButton *) {
    [yo dismissViewControllerAnimated:YES completion:nil];
  });
  UIButton *c = AMBoton(@"square.and.arrow.up", @"Compartir", ^(UIButton *b) {
    UIActivityViewController *a = [[UIActivityViewController alloc] initWithActivityItems:@[ [NSURL fileURLWithPath:yo.ruta] ] applicationActivities:nil];
    a.popoverPresentationController.sourceView = b;
    [yo presentViewController:a animated:YES completion:nil];
  });
  UIView *k;
  UIView *g = AMCristal(18, &k);
  g.translatesAutoresizingMaskIntoConstraints = NO;
  UIStackView *f = [[UIStackView alloc] initWithArrangedSubviews:@[ c, x ]];
  f.translatesAutoresizingMaskIntoConstraints = NO;
  f.distribution = UIStackViewDistributionFillEqually;
  [k addSubview:f];
  [self.view addSubview:g];
  [NSLayoutConstraint activateConstraints:@[
    [f.topAnchor constraintEqualToAnchor:k.topAnchor],
    [f.bottomAnchor constraintEqualToAnchor:k.bottomAnchor],
    [f.leadingAnchor constraintEqualToAnchor:k.leadingAnchor constant:4],
    [f.trailingAnchor constraintEqualToAnchor:k.trailingAnchor constant:-4],
    [f.widthAnchor constraintEqualToConstant:140],
    [f.heightAnchor constraintEqualToConstant:52],
    [g.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:10],
    [g.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-10],
  ]];
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)s { return _v; }
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }

@end

/* --- la conversación --- */
@interface AMChat () <UITextViewDelegate, PHPickerViewControllerDelegate>
@property(nonatomic) BOOL trabajando;
@end

@implementation AMChat {
  UIScrollView *_lista;
  UIStackView *_pila;
  UITextView *_campo;
  UILabel *_hueco;
  UIButton *_mandar, *_micro;
  UIView *_sugerencias;
  NSMutableDictionary<NSString *, UIView *> *_por;
  BOOL _dictando;
  UIActivityIndicatorView *_gira;
  NSString *_antesDeDictar, *_caraPara;
}

- (instancetype)initWithFrame:(CGRect)r
{
  if ((self = [super initWithFrame:r])) {
    _por = [NSMutableDictionary dictionary];
    UIView *c;
    UIView *v = AMCristal(22, &c);
    v.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:v];

    UILabel *t = AMTexto(16, UIFontWeightBold, nil);
    t.text = @"IA";
    _gira = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _gira.color = UIColor.systemOrangeColor;
    _gira.translatesAutoresizingMaskIntoConstraints = NO;
    __weak AMChat *yo = self;
    UIButton *nuevo = AMBoton(@"square.and.pencil", @"", ^(UIButton *) {
      [yo limpiar];
      AMOrden(@{@"que" : @"chat_nuevo"});
    });
    nuevo.accessibilityLabel = @"Conversación nueva";
    UIButton *cara = AMBoton(@"person.crop.rectangle.badge.plus", @"", ^(UIButton *b) {
      [yo pedirCara:b];
    });
    cara.accessibilityLabel = @"Cómo se ve tu personaje";
    UIButton *x = AMBoton(@"chevron.right", @"", ^(UIButton *) {
      if (yo.alCerrar) {
        yo.alCerrar();
      }
    });
    x.accessibilityLabel = @"Esconder";
    for (UIView *w in @[ t, _gira, cara, nuevo, x ]) {
      [c addSubview:w];
    }

    _lista = [UIScrollView new];
    _lista.translatesAutoresizingMaskIntoConstraints = NO;
    _lista.alwaysBounceVertical = YES;
    _lista.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    [c addSubview:_lista];
    _pila = [UIStackView new];
    _pila.axis = UILayoutConstraintAxisVertical;
    _pila.spacing = 8;
    _pila.translatesAutoresizingMaskIntoConstraints = NO;
    [_lista addSubview:_pila];

    UIView *caja = [UIView new];
    caja.translatesAutoresizingMaskIntoConstraints = NO;
    caja.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    caja.layer.cornerRadius = 19;
    caja.layer.cornerCurve = kCACornerCurveContinuous;
    [c addSubview:caja];
    _campo = [UITextView new];
    _campo.translatesAutoresizingMaskIntoConstraints = NO;
    _campo.backgroundColor = nil;
    _campo.textColor = UIColor.whiteColor;
    _campo.tintColor = UIColor.systemOrangeColor;
    _campo.font = [UIFont systemFontOfSize:15];
    _campo.textContainerInset = UIEdgeInsetsMake(9, 8, 9, 4);
    _campo.scrollEnabled = NO;
    _campo.returnKeyType = UIReturnKeySend;
    _campo.enablesReturnKeyAutomatically = YES;
    _campo.keyboardAppearance = UIKeyboardAppearanceDark;
    _campo.delegate = self;
    _campo.accessibilityLabel = @"Pídele algo a la IA";
    [caja addSubview:_campo];
    _hueco = AMTexto(15, UIFontWeightRegular, [UIColor colorWithWhite:1 alpha:0.5]);
    _hueco.text = @"Pídeme algo…";
    _hueco.userInteractionEnabled = NO;
    [caja addSubview:_hueco];
    _micro = AMBoton(@"mic", @"", ^(UIButton *) {
      [yo dictar];
    });
    _micro.accessibilityLabel = @"Dictar";
    _mandar = AMBoton(@"arrow.up.circle.fill", @"", ^(UIButton *) {
      [yo mandar];
    });
    _mandar.accessibilityLabel = @"Enviar";
    [caja addSubview:_micro];
    [caja addSubview:_mandar];

    NSLayoutConstraint *crece = [_campo.heightAnchor constraintLessThanOrEqualToConstant:92];
    [NSLayoutConstraint activateConstraints:@[
      [v.topAnchor constraintEqualToAnchor:self.topAnchor],
      [v.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
      [v.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
      [v.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
      [t.leadingAnchor constraintEqualToAnchor:c.leadingAnchor constant:16],
      [t.centerYAnchor constraintEqualToAnchor:c.topAnchor constant:23],
      [_gira.leadingAnchor constraintEqualToAnchor:t.trailingAnchor constant:8],
      [_gira.centerYAnchor constraintEqualToAnchor:t.centerYAnchor],
      [x.trailingAnchor constraintEqualToAnchor:c.trailingAnchor constant:-6],
      [x.centerYAnchor constraintEqualToAnchor:t.centerYAnchor],
      [x.widthAnchor constraintEqualToConstant:42],
      [x.heightAnchor constraintEqualToConstant:42],
      [nuevo.trailingAnchor constraintEqualToAnchor:x.leadingAnchor],
      [nuevo.centerYAnchor constraintEqualToAnchor:t.centerYAnchor],
      [nuevo.widthAnchor constraintEqualToConstant:42],
      [nuevo.heightAnchor constraintEqualToConstant:42],
      [cara.trailingAnchor constraintEqualToAnchor:nuevo.leadingAnchor],
      [cara.centerYAnchor constraintEqualToAnchor:t.centerYAnchor],
      [cara.widthAnchor constraintEqualToConstant:42],
      [cara.heightAnchor constraintEqualToConstant:42],
      [_lista.topAnchor constraintEqualToAnchor:c.topAnchor constant:44],
      [_lista.leadingAnchor constraintEqualToAnchor:c.leadingAnchor],
      [_lista.trailingAnchor constraintEqualToAnchor:c.trailingAnchor],
      [_lista.bottomAnchor constraintEqualToAnchor:caja.topAnchor constant:-8],
      [_pila.topAnchor constraintEqualToAnchor:_lista.contentLayoutGuide.topAnchor constant:4],
      [_pila.bottomAnchor constraintEqualToAnchor:_lista.contentLayoutGuide.bottomAnchor constant:-4],
      [_pila.leadingAnchor constraintEqualToAnchor:_lista.frameLayoutGuide.leadingAnchor constant:12],
      [_pila.trailingAnchor constraintEqualToAnchor:_lista.frameLayoutGuide.trailingAnchor constant:-12],
      [caja.leadingAnchor constraintEqualToAnchor:c.leadingAnchor constant:10],
      [caja.trailingAnchor constraintEqualToAnchor:c.trailingAnchor constant:-10],
      [caja.bottomAnchor constraintEqualToAnchor:c.bottomAnchor constant:-10],
      [_campo.topAnchor constraintEqualToAnchor:caja.topAnchor],
      [_campo.bottomAnchor constraintEqualToAnchor:caja.bottomAnchor],
      [_campo.leadingAnchor constraintEqualToAnchor:caja.leadingAnchor constant:4],
      [_campo.trailingAnchor constraintEqualToAnchor:_micro.leadingAnchor],
      [_campo.heightAnchor constraintGreaterThanOrEqualToConstant:38],
      crece,
      [_hueco.leadingAnchor constraintEqualToAnchor:_campo.leadingAnchor constant:13],
      [_hueco.centerYAnchor constraintEqualToAnchor:caja.centerYAnchor],
      [_micro.trailingAnchor constraintEqualToAnchor:_mandar.leadingAnchor],
      [_micro.bottomAnchor constraintEqualToAnchor:caja.bottomAnchor],
      [_micro.widthAnchor constraintEqualToConstant:36],
      [_micro.heightAnchor constraintEqualToConstant:38],
      [_mandar.trailingAnchor constraintEqualToAnchor:caja.trailingAnchor constant:-3],
      [_mandar.bottomAnchor constraintEqualToAnchor:caja.bottomAnchor],
      [_mandar.widthAnchor constraintEqualToConstant:38],
      [_mandar.heightAnchor constraintEqualToConstant:38],
    ]];
    [self limpiar];
    [self pintarMandar];
  }
  return self;
}

- (void)enfocar { [_campo becomeFirstResponder]; }

- (void)limpiar
{
  for (UIView *v in _pila.arrangedSubviews) {
    [v removeFromSuperview];
  }
  [_por removeAllObjects];
  UILabel *t = AMTexto(14, UIFontWeightRegular, [UIColor colorWithWhite:1 alpha:0.75]);
  t.text = @"Escríbeme o háblame. Muevo la cámara, las luces y a tus personajes, y te hago fotos y videos de lo que actuaste.";
  UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:@[ t ]];
  s.axis = UILayoutConstraintAxisVertical;
  s.spacing = 7;
  s.alignment = UIStackViewAlignmentLeading;
  __weak AMChat *yo = self;
  for (NSString *q in @[ @"Hazme una foto realista de esto", @"Haz un video de lo que grabé", @"Pon luz de atardecer", @"Acerca la cámara a la cara" ]) {
    UIButtonConfiguration *k = [UIButtonConfiguration grayButtonConfiguration];
    k.attributedTitle = [[NSAttributedString alloc] initWithString:q attributes:@{NSFontAttributeName : [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium]}];
    k.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    k.baseForegroundColor = UIColor.whiteColor;
    k.contentInsets = NSDirectionalEdgeInsetsMake(7, 13, 7, 13);
    [s addArrangedSubview:[UIButton buttonWithConfiguration:k
                                              primaryAction:[UIAction actionWithHandler:^(UIAction *) {
                                                AMToque(NO);
                                                [yo enviar:q];
                                              }]]];
  }
  _sugerencias = s;
  [_pila addArrangedSubview:s];
}

#pragma mark - escribir y dictar

- (void)textViewDidChange:(UITextView *)t
{
  _hueco.hidden = t.text.length > 0;
  t.scrollEnabled = [t sizeThatFits:CGSizeMake(t.bounds.size.width, CGFLOAT_MAX)].height > 92;
  [self pintarMandar];
}

- (BOOL)textView:(UITextView *)t shouldChangeTextInRange:(NSRange)r replacementText:(NSString *)n
{
  if ([n isEqualToString:@"\n"]) {
    [self mandar];
    return NO;
  }
  return YES;
}

- (void)pintarMandar
{
  UIButtonConfiguration *c = _mandar.configuration;
  c.image = [UIImage systemImageNamed:_trabajando ? @"stop.circle.fill" : @"arrow.up.circle.fill"];
  c.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightMedium];
  c.baseForegroundColor = _trabajando ? UIColor.systemRedColor : UIColor.systemOrangeColor;
  _mandar.configuration = c;
  _mandar.enabled = _trabajando || _campo.text.length > 0;
  _mandar.accessibilityLabel = _trabajando ? @"Parar" : @"Enviar";
  c = _micro.configuration;
  c.image = [UIImage systemImageNamed:_dictando ? @"mic.fill" : @"mic"];
  c.baseForegroundColor = _dictando ? UIColor.systemRedColor : UIColor.whiteColor;
  _micro.configuration = c;
}

- (void)mandar
{
  if (_trabajando) {
    AMOrden(@{@"que" : @"chat_parar"});
    return;
  }
  NSString *t = [_campo.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  if (!t.length) {
    return;
  }
  _campo.text = @"";
  [self textViewDidChange:_campo];
  [self enviar:t];
}

- (void)enviar:(NSString *)t
{
  if (_dictando) {
    [[AMVoz una] terminarDictado];
  }
  [_sugerencias removeFromSuperview];
  _sugerencias = nil;
  [self burbuja:t mia:YES id:nil];
  [_campo resignFirstResponder];
  self.trabajando = YES;
  AMOrden(@{@"que" : @"chat", @"texto" : t});
}

- (void)setTrabajando:(BOOL)si
{
  _trabajando = si;
  si ? [_gira startAnimating] : [_gira stopAnimating];
  [self pintarMandar];
}

- (void)dictar
{
  if (_dictando) {
    [[AMVoz una] terminarDictado];
    return;
  }
  _dictando = YES;
  _antesDeDictar = _campo.text.length ? [_campo.text stringByAppendingString:@" "] : @"";
  [_campo resignFirstResponder];
  _hueco.text = @"Te escucho…";
  [self pintarMandar];
  __weak AMChat *yo = self;
  [[AMVoz una] dictar:^(NSString *t, BOOL fin) {
    [yo dictado:t fin:fin];
  }];
}

- (void)dictado:(NSString *)t fin:(BOOL)fin
{
  if (t.length) {
    _campo.text = [_antesDeDictar stringByAppendingString:t];
    [self textViewDidChange:_campo];
  }
  if (fin) {
    _dictando = NO;
    _hueco.text = @"Pídeme algo…";
    [self pintarMandar];
  }
}

#pragma mark - la cara de tu personaje

/* Una imagen de cómo se ve cada personaje: así sale siempre igual en las fotos y los videos realistas. */
- (void)pedirCara:(UIButton *)b
{
  UIAlertController *a = [UIAlertController alertControllerWithTitle:@"¿Cómo se ve tu personaje?"
                                                             message:@"Elige una imagen suya, de frente y con buena luz. Las fotos y videos realistas usarán esa cara. "
                                                                     @"Pon a tu personaje inventado o a ti; a otra persona, solo con su permiso."
                                                      preferredStyle:UIAlertControllerStyleAlert];
  for (NSString *n in [AMPanel uno].personajes) {
    [a addAction:[UIAlertAction actionWithTitle:n
                                          style:UIAlertActionStyleDefault
                                        handler:^(UIAlertAction *) {
                                          self->_caraPara = n;
                                          PHPickerConfiguration *c = [PHPickerConfiguration new];
                                          c.filter = PHPickerFilter.imagesFilter;
                                          c.selectionLimit = 1;
                                          PHPickerViewController *p = [[PHPickerViewController alloc] initWithConfiguration:c];
                                          p.delegate = self;
                                          [AMArriba() presentViewController:p animated:YES completion:nil];
                                        }]];
  }
  [a addAction:[UIAlertAction actionWithTitle:@"Cancelar" style:UIAlertActionStyleCancel handler:nil]];
  [AMArriba() presentViewController:a animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)p didFinishPicking:(NSArray<PHPickerResult *> *)r
{
  [p dismissViewControllerAnimated:YES completion:nil];
  NSString *n = _caraPara;
  NSItemProvider *it = r.firstObject.itemProvider;
  if (!n || ![it canLoadObjectOfClass:UIImage.class]) {
    return;
  }
  [it loadObjectOfClass:UIImage.class
      completionHandler:^(id<NSItemProviderReading> o, NSError *) {
        UIImage *i = (UIImage *)o;
        if (![i isKindOfClass:UIImage.class]) {
          return;
        }
        const CGFloat e = MIN(1, 1536 / MAX(1, MAX(i.size.width, i.size.height)));
        const CGSize s = CGSizeMake(floor(i.size.width * e), floor(i.size.height * e));
        UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat];
        f.scale = 1;
        f.opaque = YES;
        NSData *d = [[[UIGraphicsImageRenderer alloc] initWithSize:s format:f] JPEGDataWithCompressionQuality:0.92
                                                                                                      actions:^(UIGraphicsImageRendererContext *) {
                                                                                                        [i drawInRect:CGRectMake(0, 0, s.width, s.height)];
                                                                                                      }];
        NSString *ruta = [NSTemporaryDirectory() stringByAppendingPathComponent:@"actor_cara.jpg"];
        if ([d writeToFile:ruta atomically:YES]) {
          AMOrden(@{@"que" : @"referencia", @"ruta" : ruta, @"personaje" : n});
        }
      }];
}

#pragma mark - mensajes

- (void)alFinal
{
  dispatch_async(dispatch_get_main_queue(), ^{
    [self layoutIfNeeded];
    const CGFloat y = self->_lista.contentSize.height - self->_lista.bounds.size.height;
    if (y > 0) {
      [self->_lista setContentOffset:CGPointMake(0, y) animated:YES];
    }
  });
}

- (UILabel *)burbuja:(NSString *)t mia:(BOOL)mia id:(NSString *)i
{
  UILabel *l = AMTexto(15, UIFontWeightRegular, nil);
  l.text = t;
  UIView *b = [UIView new];
  b.backgroundColor = mia ? [UIColor.systemOrangeColor colorWithAlphaComponent:0.55] : [UIColor colorWithWhite:1 alpha:0.13];
  b.layer.cornerRadius = 15;
  b.layer.cornerCurve = kCACornerCurveContinuous;
  b.translatesAutoresizingMaskIntoConstraints = NO;
  [b addSubview:l];
  UIView *f = [UIView new];
  [f addSubview:b];
  [NSLayoutConstraint activateConstraints:@[
    [l.topAnchor constraintEqualToAnchor:b.topAnchor constant:8],
    [l.bottomAnchor constraintEqualToAnchor:b.bottomAnchor constant:-8],
    [l.leadingAnchor constraintEqualToAnchor:b.leadingAnchor constant:12],
    [l.trailingAnchor constraintEqualToAnchor:b.trailingAnchor constant:-12],
    [b.topAnchor constraintEqualToAnchor:f.topAnchor],
    [b.bottomAnchor constraintEqualToAnchor:f.bottomAnchor],
    mia ? [b.trailingAnchor constraintEqualToAnchor:f.trailingAnchor] : [b.leadingAnchor constraintEqualToAnchor:f.leadingAnchor],
    [b.widthAnchor constraintLessThanOrEqualToAnchor:f.widthAnchor multiplier:0.88],
  ]];
  [_pila addArrangedSubview:f];
  if (i) {
    _por[i] = l;
  }
  [self alFinal];
  return l;
}

- (void)paso:(NSString *)t id:(NSString *)i
{
  UILabel *l = i ? (UILabel *)_por[i] : nil;
  if (!l) {
    l = AMTexto(12.5, UIFontWeightMedium, [UIColor colorWithWhite:1 alpha:0.62]);
    [_pila addArrangedSubview:l];
    if (i) {
      _por[i] = l;
    }
  }
  l.text = t;
  [self alFinal];
}

- (void)archivo:(NSString *)ruta video:(BOOL)video texto:(NSString *)texto
{
  UIImage *img = nil;
  if (video) {
    AVAssetImageGenerator *g = [AVAssetImageGenerator assetImageGeneratorWithAsset:[AVURLAsset assetWithURL:[NSURL fileURLWithPath:ruta]]];
    g.appliesPreferredTrackTransform = YES;
    g.maximumSize = CGSizeMake(960, 960);
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    CGImageRef c = [g copyCGImageAtTime:CMTimeMake(1, 10) actualTime:NULL error:nil];
#pragma clang diagnostic pop
    if (c) {
      img = [UIImage imageWithCGImage:c];
      CGImageRelease(c);
    }
  }
  else {
    UIImage *grande = [UIImage imageWithContentsOfFile:ruta];
    const CGFloat e = MIN(1, 960 / MAX(1, MAX(grande.size.width, grande.size.height)));
    img = [grande imageByPreparingThumbnailOfSize:CGSizeMake(grande.size.width * e, grande.size.height * e)];
  }
  UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
  [b setImage:img forState:UIControlStateNormal];
  b.imageView.contentMode = UIViewContentModeScaleAspectFill;
  b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentFill;
  b.contentVerticalAlignment = UIControlContentVerticalAlignmentFill;
  b.layer.cornerRadius = 14;
  b.layer.cornerCurve = kCACornerCurveContinuous;
  b.clipsToBounds = YES;
  b.translatesAutoresizingMaskIntoConstraints = NO;
  b.accessibilityLabel = video ? @"Ver el video" : @"Ver la foto";
  const CGFloat a = img ? img.size.height / MAX(1, img.size.width) : 0.6;
  [b.heightAnchor constraintEqualToAnchor:b.widthAnchor multiplier:MIN(a, 1.4)].active = YES;
  if (video) {
    UIImageView *p = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"play.circle.fill"
                                                                withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:44]]];
    p.tintColor = UIColor.whiteColor;
    p.translatesAutoresizingMaskIntoConstraints = NO;
    p.userInteractionEnabled = NO;
    [b addSubview:p];
    [p.centerXAnchor constraintEqualToAnchor:b.centerXAnchor].active = YES;
    [p.centerYAnchor constraintEqualToAnchor:b.centerYAnchor].active = YES;
  }
  [b addAction:[UIAction actionWithHandler:^(UIAction *) {
       if (video) {
         AVPlayerViewController *v = [AVPlayerViewController new];
         v.player = [AVPlayer playerWithURL:[NSURL fileURLWithPath:ruta]];
         [AMArriba() presentViewController:v
                                  animated:YES
                                completion:^{
                                  [v.player play];
                                }];
       }
       else {
         AMFoto *f = [AMFoto new];
         f.ruta = ruta;
         f.modalPresentationStyle = UIModalPresentationFullScreen;
         [AMArriba() presentViewController:f animated:YES completion:nil];
       }
     }]
      forControlEvents:UIControlEventTouchUpInside];
  [_pila addArrangedSubview:b];
  if (texto.length) {
    [self paso:texto id:nil];
  }
  [self alFinal];
}

/* Nada se gasta sin este «sí». */
- (void)costo:(NSDictionary *)a
{
  UIView *k = [UIView new];
  k.backgroundColor = [UIColor colorWithWhite:1 alpha:0.13];
  k.layer.cornerRadius = 16;
  k.layer.cornerCurve = kCACornerCurveContinuous;
  UILabel *t = AMTexto(15, UIFontWeightSemibold, nil);
  t.text = a[@"titulo"];
  UILabel *d = AMTexto(13, UIFontWeightRegular, [UIColor colorWithWhite:1 alpha:0.75]);
  d.text = a[@"texto"];
  UIStackView *f = [UIStackView new];
  f.spacing = 8;
  f.distribution = UIStackViewDistributionFillEqually;
  NSString *i = a[@"id"];
  __weak UIStackView *fila = f;
  __weak UILabel *det = d;
  void (^elegir)(BOOL) = ^(BOOL si) {
    AMToque(si);
    fila.hidden = YES;
    det.text = si ? @"Aprobado. Lo estoy haciendo…" : @"No se gastó nada.";
    AMOrden(@{@"que" : @"confirmar", @"id" : i ?: @"", @"si" : @(si)});
  };
  for (int n = 0; n < 2; n++) {
    UIButtonConfiguration *c = n ? [UIButtonConfiguration filledButtonConfiguration] : [UIButtonConfiguration grayButtonConfiguration];
    c.title = n ? (a[@"si"] ?: @"Hacerlo") : (a[@"no"] ?: @"No");
    c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    c.baseForegroundColor = UIColor.whiteColor;
    if (n) {
      c.baseBackgroundColor = UIColor.systemOrangeColor;
    }
    [f addArrangedSubview:[UIButton buttonWithConfiguration:c
                                              primaryAction:[UIAction actionWithHandler:^(UIAction *) {
                                                elegir(n == 1);
                                              }]]];
  }
  UIStackView *v = [[UIStackView alloc] initWithArrangedSubviews:@[ t, d, f ]];
  v.axis = UILayoutConstraintAxisVertical;
  v.spacing = 8;
  v.translatesAutoresizingMaskIntoConstraints = NO;
  [k addSubview:v];
  [NSLayoutConstraint activateConstraints:@[
    [v.topAnchor constraintEqualToAnchor:k.topAnchor constant:12],
    [v.bottomAnchor constraintEqualToAnchor:k.bottomAnchor constant:-12],
    [v.leadingAnchor constraintEqualToAnchor:k.leadingAnchor constant:14],
    [v.trailingAnchor constraintEqualToAnchor:k.trailingAnchor constant:-14],
  ]];
  [_pila addArrangedSubview:k];
  [self alFinal];
}

- (void)recibir:(NSDictionary *)a
{
  NSString *tipo = a[@"tipo"], *i = a[@"id"];
  [_sugerencias removeFromSuperview];
  _sugerencias = nil;
  if ([tipo isEqual:@"texto"]) {
    UILabel *l = (UILabel *)_por[i ?: @""];
    if (l) {
      l.text = a[@"texto"];
      [self alFinal];
    }
    else {
      [self burbuja:a[@"texto"] mia:NO id:i];
    }
  }
  else if ([tipo isEqual:@"yo"]) {
    [self burbuja:a[@"texto"] mia:YES id:nil];
  }
  else if ([tipo isEqual:@"paso"]) {
    [self paso:a[@"texto"] id:i];
  }
  else if ([tipo isEqual:@"error"]) {
    [self burbuja:a[@"texto"] mia:NO id:nil].textColor = UIColor.systemOrangeColor;
  }
  else if ([tipo isEqual:@"foto"] || [tipo isEqual:@"video"]) {
    [self archivo:a[@"ruta"] video:[tipo isEqual:@"video"] texto:a[@"texto"]];
  }
  else if ([tipo isEqual:@"costo"]) {
    [self costo:a];
  }
  if (a[@"trabajando"]) {
    self.trabajando = [a[@"trabajando"] boolValue];
  }
}

@end
