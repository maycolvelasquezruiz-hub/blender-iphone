#import "datos.h"
#import <stdatomic.h>
#import "sacar.h"

@implementation Datos {
    NSString *_docs, *_destino;
    void (^_final)(void);
    UILabel *_titulo, *_detalle, *_cifra;
    UIProgressView *_barra;
    UIButton *_boton;
    BOOL _ocupado;
    int _total;      // en cuántas partes vienen los datos: lo dice el nombre de cada archivo
    _Atomic uint64_t _hecho;
}

+ (NSString *)marca:(int)n en:(NSString *)d { return [d stringByAppendingPathComponent:[NSString stringWithFormat:@".parte-%d", n]]; }

+ (int)total:(NSString *)d { return [[NSString stringWithContentsOfFile:[d stringByAppendingPathComponent:@".partes"] encoding:NSUTF8StringEncoding error:nil] intValue]; }

+ (BOOL)completos:(NSString *)d {
    NSFileManager *f = NSFileManager.defaultManager;
    BOOL carpetas = YES, todas = YES; int n = [self total:d];
    for (NSString *x in @[@"csmoe", @"cstrike", @"valve"]) carpetas &= [f fileExistsAtPath:[[d stringByAppendingPathComponent:x] stringByAppendingPathComponent:@"liblist.gam"]];
    for (int i = 1; i <= n; i++) todas &= [f fileExistsAtPath:[self marca:i en:d]];
    return carpetas && todas;   // sin marcas: alguien puso la carpeta completa a mano
}

- (instancetype)initConDocumentos:(NSString *)docs destino:(NSString *)d final:(void (^)(void))f {
    if ((self = [super init])) { _docs = docs; _destino = d; _final = f; self.modalPresentationStyle = UIModalPresentationFullScreen; }
    return self;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
- (BOOL)prefersStatusBarHidden { return YES; }

- (UILabel *)texto:(CGFloat)t peso:(UIFontWeight)p color:(UIColor *)c {
    UILabel *l = [UILabel new];
    l.font = [UIFont monospacedDigitSystemFontOfSize:t weight:p]; l.textColor = c; l.textAlignment = NSTextAlignmentCenter; l.numberOfLines = 0;
    return l;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:.06 green:.07 blue:.08 alpha:1];
    UIColor *naranja = [UIColor colorWithRed:1 green:.63 blue:.16 alpha:1];
    _titulo = [self texto:26 peso:UIFontWeightBold color:UIColor.whiteColor];
    _detalle = [self texto:17 peso:UIFontWeightRegular color:[UIColor colorWithWhite:.78 alpha:1]];
    _cifra = [self texto:18 peso:UIFontWeightSemibold color:naranja];
    _barra = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    _barra.progressTintColor = naranja; _barra.trackTintColor = [UIColor colorWithWhite:.25 alpha:1];
    _boton = [UIButton buttonWithType:UIButtonTypeSystem]; _boton.tintColor = naranja;
    _boton.titleLabel.font = [UIFont systemFontOfSize:19 weight:UIFontWeightSemibold];
    [_boton setTitle:@"Ya las guardé" forState:UIControlStateNormal];
    [_boton addTarget:self action:@selector(revisar) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:@[_titulo, _detalle, _barra, _cifra, _boton]];
    s.axis = UILayoutConstraintAxisVertical; s.spacing = 18; s.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:s];
    [NSLayoutConstraint activateConstraints:@[[s.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor], [s.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [s.widthAnchor constraintEqualToAnchor:self.view.widthAnchor multiplier:.66], [_barra.heightAnchor constraintEqualToConstant:6]]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(revisar) name:UIApplicationDidBecomeActiveNotification object:nil];
    [self revisar];
}

/// Busca las partes guardadas: {número: ruta}. Acepta nombres como «CSMoE-parte-1-de-5 2.zip».
- (NSDictionary<NSNumber *, NSString *> *)partes {
    NSMutableDictionary *r = [NSMutableDictionary new];
    NSRegularExpression *e = [NSRegularExpression regularExpressionWithPattern:@"parte[-_ ]?([0-9]+)[-_ ]?de[-_ ]?([0-9]+).*\\.zip$" options:NSRegularExpressionCaseInsensitive error:nil];
    for (NSString *x in [NSFileManager.defaultManager enumeratorAtPath:_docs]) {
        if ([x hasPrefix:@"CSMoE-Full/"] || [x hasPrefix:@"csmoe/"] || [x hasPrefix:@"cstrike/"] || [x hasPrefix:@"valve/"]) continue;
        NSString *n = x.lastPathComponent; NSTextCheckingResult *t = [e firstMatchInString:n options:0 range:NSMakeRange(0, n.length)];
        if (!t) continue;
        r[@([n substringWithRange:[t rangeAtIndex:1]].intValue)] = [_docs stringByAppendingPathComponent:x]; _total = [n substringWithRange:[t rangeAtIndex:2]].intValue;
    }
    return r;
}

- (void)revisar {
    if (_ocupado) return;
    _total = [Datos total:_destino] ?: 5;
    NSDictionary *hay = [self partes]; int total_ = _total; NSFileManager *f = NSFileManager.defaultManager; NSMutableArray *faltan = [NSMutableArray new]; uint64_t total = 0;
    for (int i = 1; i <= total_; i++) {
        if ([f fileExistsAtPath:[Datos marca:i en:_destino]]) continue;
        uint64_t t = hay[@(i)] ? zip_tamano([hay[@(i)] fileSystemRepresentation]) : 0;
        if (t) total += t; else [faltan addObject:@(i)];
    }
    if (faltan.count) {
        _titulo.text = @"Faltan los datos del juego"; _barra.hidden = YES; _boton.hidden = NO;
        _detalle.text = [NSString stringWithFormat:@"Guarda las %d partes (de CSMoE-parte-1-de-%d.zip a CSMoE-parte-%d-de-%d.zip) en Archivos › En mi iPhone › CSMoE. No hace falta descomprimirlas.", total_, total_, total_, total_];
        _cifra.text = (int)faltan.count == total_ ? @"Todavía no encuentro ninguna" : [@"Falta: parte " stringByAppendingString:[faltan componentsJoinedByString:@", "]];
        return;
    }
    _ocupado = YES; _titulo.text = @"Preparando el juego"; _detalle.text = @"Solo pasa la primera vez. No cierres la app."; _barra.hidden = NO; _boton.hidden = YES; _cifra.text = @"0 %";
    UIApplication.sharedApplication.idleTimerDisabled = YES; atomic_store(&_hecho, 0);
    NSTimer *reloj = [NSTimer scheduledTimerWithTimeInterval:.2 repeats:YES block:^(NSTimer *q) {
        double p = total ? (double)atomic_load(&self->_hecho) / total : 1; self->_barra.progress = p; self->_cifra.text = [NSString stringWithFormat:@"%.0f %%", floor(p * 100)];
    }];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *fallo = nil;
        [f createDirectoryAtPath:self->_destino withIntermediateDirectories:YES attributes:nil error:nil];
        [[NSURL fileURLWithPath:self->_destino] setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
        [[NSString stringWithFormat:@"%d", total_] writeToFile:[self->_destino stringByAppendingPathComponent:@".partes"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        for (int i = 1; i <= total_ && !fallo; i++) {
            NSString *m = [Datos marca:i en:self->_destino], *z = hay[@(i)];
            if ([f fileExistsAtPath:m]) continue;
            int e = zip_sacar(z.fileSystemRepresentation, self->_destino.fileSystemRepresentation, &self->_hecho);
            if (e) { fallo = e == 2 ? @"No hay espacio suficiente. Libera unos 3 GB y toca el botón." : [NSString stringWithFormat:@"La parte %d está dañada. Vuelve a descargarla.", i]; break; }
            [@"3034" writeToFile:m atomically:YES encoding:NSUTF8StringEncoding error:nil];
            [f removeItemAtPath:z error:nil];     // ya no hace falta: así no ocupa doble
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [reloj invalidate]; UIApplication.sharedApplication.idleTimerDisabled = NO; self->_ocupado = NO;
            if (fallo) { self->_titulo.text = @"No se pudo terminar"; self->_detalle.text = fallo; self->_cifra.text = @""; self->_boton.hidden = NO; [self->_boton setTitle:@"Probar otra vez" forState:UIControlStateNormal]; return; }
            self->_barra.progress = 1; self->_cifra.text = @"Abriendo el juego…"; [NSNotificationCenter.defaultCenter removeObserver:self]; self->_final();
        });
    });
}
@end
