/* SPDX-License-Identifier: GPL-2.0-or-later — Modo Actor: la hoja de ajustes. */
#import "interno.h"

@interface AMFila : NSObject
@property NSString *titulo, *detalle, *clave, *ia; /* ia: de quién es la clave */
@property NSArray *nombres, *valores;
@property void (^accion)(UIView *);
@property int tipo; /* 0 interruptor, 1 elegir, 2 botón, 3 clave secreta */
@end
@implementation AMFila
@end

static AMFila *fila(int tipo, NSString *titulo, NSString *clave)
{
  AMFila *f = [AMFila new];
  f.tipo = tipo;
  f.titulo = titulo;
  f.clave = clave;
  return f;
}

@interface AMHoja : UITableViewController
@end

@implementation AMHoja {
  NSArray<NSArray *> *_sec; /* @[titulo, pie, filas] */
  NSMutableDictionary<NSString *, NSString *> *_estado;
  NSArray<NSDictionary *> *_modelos;
}

- (instancetype)init
{
  if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
    self.title = @"Modo Actor";
    _estado = [NSMutableDictionary dictionary];
  }
  return self;
}

- (void)viewDidLoad
{
  [super viewDidLoad];
  self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(listo)];
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(aviso:) name:@"AMAviso" object:nil];
  [self armar];
  if (AMClave(@"venice").length) {
    AMOrden(@{@"que" : @"modelos"});
  }
}

- (void)listo { [self.presentingViewController dismissViewControllerAnimated:YES completion:nil]; }

- (void)aviso:(NSNotification *)n
{
  NSDictionary *a = n.userInfo;
  if ([a[@"que"] isEqual:@"modelos"]) {
    _modelos = a[@"lista"];
    if ([a[@"elegido"] length] && ![AMAjuste(@"modelo") length]) {
      _estado[@"modelo"] = a[@"elegido"];
    }
    [self armar];
  }
  else if ([a[@"que"] isEqual:@"probado"]) {
    _estado[a[@"ia"]] = a[@"texto"];
    [self armar];
  }
}

- (AMFila *)secreta:(NSString *)titulo ia:(NSString *)ia
{
  AMFila *f = fila(3, titulo, nil);
  f.ia = ia;
  return f;
}

- (AMFila *)elegir:(NSString *)titulo clave:(NSString *)clave nombres:(NSArray *)n valores:(NSArray *)v
{
  AMFila *f = fila(1, titulo, clave);
  f.nombres = n;
  f.valores = v;
  return f;
}

- (AMFila *)enlace:(NSString *)titulo url:(NSString *)url
{
  AMFila *f = fila(2, titulo, nil);
  f.accion = ^(UIView *) {
    [UIApplication.sharedApplication openURL:[NSURL URLWithString:url] options:@{} completionHandler:nil];
  };
  return f;
}

- (void)armar
{
  NSMutableArray *ids = [NSMutableArray arrayWithObject:@""], *nom = [NSMutableArray arrayWithObject:@"Automático"];
  for (NSDictionary *m in _modelos) {
    [ids addObject:m[@"id"]];
    [nom addObject:m[@"nombre"]];
  }
  NSString *actual = AMAjuste(@"modelo");
  if (actual.length && ![ids containsObject:actual]) {
    [ids addObject:actual];
    [nom addObject:actual];
  }
  AMFila *lectura = fila(2, @"Cómo va la lectura", nil);
  lectura.detalle = [AMCamara una].resumen;
  AMFila *limpiar = fila(2, @"Volver a verlo derecho", nil);
  limpiar.detalle = @"Si te lee de cabeza";
  limpiar.accion = ^(UIView *) {
    AMPoner(@"volteado", @(!AMSi(@"volteado")));
    AMPoner(@"atras", AMAjuste(@"atras"));
    [[AMPanel uno] cerrar];
    [self listo];
  };
  _sec = @[
    @[
      @"La IA que te ayuda", @"Entiende lo que le pides y maneja Blender. En «Automático» usa un modelo sin censura, rápido y barato; si algo se le complica, pasa al más listo. Gasta los créditos de API de tu cuenta de Venice. Los modelos con 👁 también ven la escena. La clave se queda en este iPhone.",
      @[
        [self secreta:@"Clave de Venice" ia:@"venice"], [self elegir:@"Modelo" clave:@"modelo" nombres:nom valores:ids],
        fila(0, @"Puede programar en Blender", @"programar"), fila(0, @"Mostrar las luces en la vista", @"ver_luces"), [self enlace:@"Sacar mi clave de Venice" url:@"https://venice.ai/settings/api"]
      ]
    ],
    @[
      @"Fotos y videos realistas",
      @"Las fotos salen con Nano Banana, de Google; los videos, con Kling, por fal. Reciben la imagen de tu personaje en Blender, nunca lo que ve tu cámara. Antes de gastar siempre te digo cuánto cuesta.",
      @[
        [self secreta:@"Clave de Google (fotos)" ia:@"gemini"], [self secreta:@"Clave de fal (videos)" ia:@"fal"],
        [self elegir:@"Tamaño de las fotos" clave:@"tamano" nombres:@[ @"1K", @"2K", @"4K" ] valores:@[ @"1K", @"2K", @"4K" ]],
        [self enlace:@"Sacar mi clave de Google" url:@"https://aistudio.google.com/apikey"], [self enlace:@"Sacar mi clave de fal" url:@"https://fal.ai/dashboard/keys"]
      ]
    ],
    @[
      @"Cómo te copia", @"Espejo: si levantas la mano derecha, tu personaje levanta la que queda del mismo lado en la pantalla.",
      @[
        fila(0, @"Espejo", @"espejo"), fila(0, @"Manos y dedos", @"manos"), fila(0, @"Cara", @"cara"), fila(0, @"Caminar por el lugar", @"caminar"),
        fila(0, @"La cara va al revés que el cuerpo", @"cara_reves"),
        [self elegir:@"Fuerza de los gestos" clave:@"gestos" nombres:@[ @"Suave", @"Normal", @"Exagerada" ] valores:@[ @0.75, @1.0, @1.35 ]]
      ]
    ],
    @[
      @"Capturar", @"Con «Obedecer mi voz» puedes decir desde lejos: pose, graba, corte, sigue o calibra.",
      @[
        [self elegir:@"Cuenta regresiva" clave:@"espera" nombres:@[ @"3 segundos", @"5 segundos", @"10 segundos" ] valores:@[ @3, @5, @10 ]],
        [self elegir:@"Grabar" clave:@"duracion" nombres:@[ @"Hasta que yo pare", @"5 segundos", @"10 segundos", @"20 segundos" ] valores:@[ @0, @5, @10, @20 ]],
        fila(0, @"Obedecer mi voz", @"oir"), fila(0, @"Avisarme hablando", @"hablar"), fila(0, @"Ver la ventanita de la cámara", @"previa"),
        fila(0, @"Modo ligero (calienta menos)", @"ligero"), limpiar, lectura
      ]
    ],
  ];
  if (self.isViewLoaded) {
    [self.tableView reloadData];
  }
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return _sec.count; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return [_sec[s][2] count]; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return _sec[s][0]; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s { return _sec[s][1]; }

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip
{
  AMFila *f = _sec[ip.section][2][ip.row];
  UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
  UIListContentConfiguration *k = [UIListContentConfiguration valueCellConfiguration];
  k.text = f.titulo;
  c.selectionStyle = UITableViewCellSelectionStyleNone;
  if (f.tipo == 0) {
    UISwitch *s = [UISwitch new];
    s.on = AMSi(f.clave);
    s.onTintColor = UIColor.systemOrangeColor;
    NSString *clave = f.clave;
    [s addAction:[UIAction actionWithHandler:^(UIAction *a) {
         const BOOL si = ((UISwitch *)a.sender).on;
         AMPoner(clave, @(si));
         if ([clave isEqualToString:@"oir"] && [AMPanel uno].abierto) {
           [[AMVoz una] escuchar:si];
         }
       }]
        forControlEvents:UIControlEventValueChanged];
    s.accessibilityLabel = f.titulo;
    c.accessoryView = s;
  }
  else if (f.tipo == 1) {
    UIButtonConfiguration *b = [UIButtonConfiguration plainButtonConfiguration];
    b.baseForegroundColor = UIColor.secondaryLabelColor;
    b.contentInsets = NSDirectionalEdgeInsetsZero;
    b.indicator = UIButtonConfigurationIndicatorPopup;
    NSUInteger i = [f.valores indexOfObject:AMAjuste(f.clave)];
    b.title = i == NSNotFound ? f.nombres.firstObject : f.nombres[i];
    b.titleLineBreakMode = NSLineBreakByTruncatingTail;
    UIButton *v = [UIButton buttonWithConfiguration:b primaryAction:nil];
    NSMutableArray *m = [NSMutableArray array];
    for (NSUInteger j = 0; j < f.nombres.count; j++) {
      UIAction *a = [UIAction actionWithTitle:f.nombres[j]
                                        image:nil
                                   identifier:nil
                                      handler:^(UIAction *) {
                                        AMPoner(f.clave, f.valores[j]);
                                        [self.tableView reloadRowsAtIndexPaths:@[ ip ] withRowAnimation:UITableViewRowAnimationNone];
                                      }];
      a.state = j == i ? UIMenuElementStateOn : UIMenuElementStateOff;
      [m addObject:a];
    }
    v.menu = [UIMenu menuWithChildren:m];
    v.showsMenuAsPrimaryAction = YES;
    CGSize s = [v sizeThatFits:CGSizeMake(260, 40)];
    v.frame = CGRectMake(0, 0, MIN(s.width + 6, 250), 34);
    c.accessoryView = v;
  }
  else if (f.tipo == 2) {
    k.textProperties.color = f.accion ? UIColor.systemOrangeColor : UIColor.labelColor;
    k.secondaryText = f.detalle;
    c.selectionStyle = f.accion ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
  }
  else {
    const BOOL hay = AMClave(f.ia).length > 0;
    k.secondaryText = _estado[f.ia] ?: (hay ? @"Puesta" : @"Falta");
    k.secondaryTextProperties.color = hay ? UIColor.secondaryLabelColor : UIColor.systemOrangeColor;
    c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    c.selectionStyle = UITableViewCellSelectionStyleDefault;
  }
  c.contentConfiguration = k;
  return c;
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip
{
  [t deselectRowAtIndexPath:ip animated:YES];
  AMFila *f = _sec[ip.section][2][ip.row];
  if (f.tipo == 2 && f.accion) {
    f.accion([t cellForRowAtIndexPath:ip]);
  }
  else if (f.tipo == 3) {
    [self pedir:f];
  }
}

- (void)pedir:(AMFila *)f
{
  const BOOL hay = AMClave(f.ia).length > 0;
  UIAlertController *a = [UIAlertController alertControllerWithTitle:f.titulo
                                                             message:@"Cópiala de la página y pégala aquí. Se queda guardada solo en este iPhone; no se la pases a nadie, tampoco en un chat."
                                                      preferredStyle:UIAlertControllerStyleAlert];
  [a addTextFieldWithConfigurationHandler:^(UITextField *c) {
    c.secureTextEntry = YES;
    c.placeholder = hay ? @"Ya hay una guardada" : @"Pega la clave";
    c.clearButtonMode = UITextFieldViewModeWhileEditing;
    c.autocorrectionType = UITextAutocorrectionTypeNo;
    c.autocapitalizationType = UITextAutocapitalizationTypeNone;
  }];
  __weak UIAlertController *w = a;
  [a addAction:[UIAlertAction actionWithTitle:@"Guardar y probar"
                                        style:UIAlertActionStyleDefault
                                      handler:^(UIAlertAction *) {
                                        NSString *v = w.textFields.firstObject.text;
                                        if (v.length) {
                                          AMGuardarClave(f.ia, v);
                                        }
                                        if (AMClave(f.ia).length) {
                                          self->_estado[f.ia] = @"Probando…";
                                          [self armar];
                                          AMOrden(@{@"que" : @"probar", @"ia" : f.ia});
                                        }
                                      }]];
  if (hay) {
    [a addAction:[UIAlertAction actionWithTitle:@"Borrarla"
                                          style:UIAlertActionStyleDestructive
                                        handler:^(UIAlertAction *) {
                                          AMGuardarClave(f.ia, @"");
                                          self->_estado[f.ia] = nil;
                                          [self armar];
                                        }]];
  }
  [a addAction:[UIAlertAction actionWithTitle:@"Cancelar" style:UIAlertActionStyleCancel handler:nil]];
  [self presentViewController:a animated:YES completion:nil];
}

@end

void AMMostrarHoja(void)
{
  UIViewController *arriba = AMArriba();
  if (!arriba || [arriba isKindOfClass:UINavigationController.class]) {
    return;
  }
  UINavigationController *n = [[UINavigationController alloc] initWithRootViewController:[AMHoja new]];
  n.modalPresentationStyle = UIModalPresentationFormSheet;
  n.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
  n.view.tintColor = UIColor.systemOrangeColor;
  [arriba presentViewController:n animated:YES completion:nil];
}
