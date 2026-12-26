#import "datos.h"
#import <stdatomic.h>
#import "sacar.h"

@interface Datos () <UIDocumentPickerDelegate>
@end

@implementation Datos {
    NSString *_docs, *_destino;
    void (^_final)(void);
    UILabel *_titulo, *_detalle, *_cifra;
    UIProgressView *_barra;
    UIButton *_boton;
    NSMutableDictionary<NSNumber *, NSURL *> *_elegidas;   // partes escogidas con el botón, se leen desde donde están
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
    [_boton setTitle:@"Elegir las partes" forState:UIControlStateNormal];
    [_boton addTarget:self action:@selector(elegir) forControlEvents:UIControlEventTouchUpInside];
    _elegidas = [NSMutableDictionary new];
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:@[_titulo, _detalle, _barra, _cifra, _boton]];
    s.axis = UILayoutConstraintAxisVertical; s.spacing = 18; s.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:s];
    [NSLayoutConstraint activateConstraints:@[[s.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor], [s.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [s.widthAnchor constraintEqualToAnchor:self.view.widthAnchor multiplier:.66], [_barra.heightAnchor constraintEqualToConstant:6]]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(revisar) name:UIApplicationDidBecomeActiveNotification object:nil];
    [self revisar];
}

/// Deja escoger los archivos en cualquier carpeta (Descargas, por ejemplo).
- (void)elegir {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    UIDocumentPickerViewController *e = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.zip-archive", @"public.data"] inMode:UIDocumentPickerModeOpen];
#pragma clang diagnostic pop
    e.allowsMultipleSelection = YES; e.delegate = self;
    [self presentViewController:e animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)e didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    for (NSURL *u in urls) {
        int n = [self numero:u.lastPathComponent];
        if (!n || _elegidas[@(n)]) continue;
        if ([u startAccessingSecurityScopedResource] || [NSFileManager.defaultManager isReadableFileAtPath:u.path]) _elegidas[@(n)] = u;
    }
    [self revisar];
}

/// Qué parte es, según su nombre; 0 si no es una. Acepta nombres como «CSMoE-parte-1-de-5 2.zip».
- (int)numero:(NSString *)n {
    NSRegularExpression *e = [NSRegularExpression regularExpressionWithPattern:@"parte[-_ ]?([0-9]+)[-_ ]?de[-_ ]?([0-9]+).*\\.zip$" options:NSRegularExpressionCaseInsensitive error:nil];
    NSTextCheckingResult *t = [e firstMatchInString:n options:0 range:NSMakeRange(0, n.length)];
    if (!t) return 0;
    _total = [n substringWithRange:[t rangeAtIndex:2]].intValue;
    return [n substringWithRange:[t rangeAtIndex:1]].intValue;
}

/// Busca las partes: {número: ruta}, las escogidas con el botón y las guardadas en la carpeta de la app.
- (NSDictionary<NSNumber *, NSString *> *)partes {
    NSMutableDictionary *r = [NSMutableDictionary new];
    for (NSString *x in [NSFileManager.defaultManager enumeratorAtPath:_docs]) {
        if ([x hasPrefix:@"CSMoE-Full/"] || [x hasPrefix:@"csmoe/"] || [x hasPrefix:@"cstrike/"] || [x hasPrefix:@"valve/"]) continue;
        int n = [self numero:x.lastPathComponent];
        if (n) r[@(n)] = [_docs stringByAppendingPathComponent:x];
    }
    for (NSNumber *n in _elegidas) { [self numero:_elegidas[n].lastPathComponent]; r[n] = _elegidas[n].path; }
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
        _detalle.text = [NSString stringWithFormat:@"Toca «Elegir las partes» y marca los %d archivos que descargaste (de CSMoE-parte-1-de-%d.zip a CSMoE-parte-%d-de-%d.zip). No hace falta descomprimirlos.\n\nTambién puedes guardarlos en Archivos › En mi iPhone › CSMoE.", total_, total_, total_, total_];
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
            if (e) { fallo = e == 2 ? @"No hay espacio suficiente. Libera unos 4 GB, cierra la app y vuelve a abrirla." : [NSString stringWithFormat:@"La parte %d está dañada. Vuelve a descargarla.", i]; break; }
            [@"3034" writeToFile:m atomically:YES encoding:NSUTF8StringEncoding error:nil];
            if ([z hasPrefix:self->_docs]) [f removeItemAtPath:z error:nil];     // ya no hace falta: así no ocupa doble
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [reloj invalidate]; UIApplication.sharedApplication.idleTimerDisabled = NO; self->_ocupado = NO;
            if (fallo) { self->_titulo.text = @"No se pudo terminar"; self->_detalle.text = fallo; self->_cifra.text = @""; self->_boton.hidden = NO; [self->_elegidas removeAllObjects]; return; }
            self->_barra.progress = 1; self->_cifra.text = @"Abriendo el juego…"; [NSNotificationCenter.defaultCenter removeObserver:self]; for (NSURL *u in self->_elegidas.allValues) [u stopAccessingSecurityScopedResource]; self->_final();
        });
    });
}
@end
