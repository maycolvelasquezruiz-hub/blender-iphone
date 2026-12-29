/* SPDX-License-Identifier: GPL-2.0-or-later — Modo Actor: vidrio, botones y textos. */
#import "interno.h"

UIView *AMCristal(CGFloat radio, UIView **contenido)
{
  UIVisualEffectView *v;
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 260000
  if (@available(iOS 26.0, *)) {
    UIGlassEffect *g = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
    g.tintColor = [UIColor colorWithWhite:0.08 alpha:0.45];
    v = [[UIVisualEffectView alloc] initWithEffect:g];
    v.cornerConfiguration = [UICornerConfiguration configurationWithUniformRadius:[UICornerRadius fixedRadius:radio]];
  }
  else
#endif
  {
    v = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialDark]];
    v.layer.cornerRadius = radio;
    v.layer.cornerCurve = kCACornerCurveContinuous;
    v.clipsToBounds = YES;
  }
  v.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
  *contenido = v.contentView;
  return v;
}

UIButton *AMBoton(NSString *simbolo, NSString *nombre, void (^accion)(UIButton *))
{
  UIButtonConfiguration *c = [UIButtonConfiguration plainButtonConfiguration];
  c.image = [UIImage systemImageNamed:simbolo];
  c.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightMedium];
  c.imagePlacement = NSDirectionalRectEdgeTop;
  c.imagePadding = 3;
  c.contentInsets = NSDirectionalEdgeInsetsMake(6, 6, 5, 6);
  c.baseForegroundColor = UIColor.whiteColor;
  if (nombre.length) {
    c.attributedTitle = [[NSAttributedString alloc] initWithString:nombre
                                                        attributes:@{NSFontAttributeName : [UIFont systemFontOfSize:10.5 weight:UIFontWeightMedium]}];
    c.titleLineBreakMode = NSLineBreakByTruncatingTail;
  }
  UIButton *b = [UIButton buttonWithConfiguration:c
                                    primaryAction:[UIAction actionWithHandler:^(UIAction *a) {
                                      AMToque(NO);
                                      @try { /* un tropiezo de un botón no debe cerrar Blender */
                                        if (accion) {
                                          accion((UIButton *)a.sender);
                                        }
                                      }
                                      @catch (NSException *e) {
                                        NSLog(@"[Modo Actor] botón: %@: %@", e.name, e.reason);
                                      }
                                    }]];
  b.accessibilityLabel = nombre.length ? nombre : simbolo;
  b.translatesAutoresizingMaskIntoConstraints = NO;
  return b;
}

UILabel *AMTexto(CGFloat tam, UIFontWeight peso, UIColor *color)
{
  UILabel *l = [UILabel new];
  l.font = [UIFont systemFontOfSize:tam weight:peso];
  l.textColor = color ?: UIColor.whiteColor;
  l.numberOfLines = 0;
  l.translatesAutoresizingMaskIntoConstraints = NO;
  return l;
}

void AMToque(BOOL fuerte)
{
  static UIImpactFeedbackGenerator *suave, *duro;
  static dispatch_once_t una;
  dispatch_once(&una, ^{
    suave = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    duro = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleHeavy];
  });
  [(fuerte ? duro : suave) impactOccurred];
}
