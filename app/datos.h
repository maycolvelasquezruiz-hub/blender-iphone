#import <UIKit/UIKit.h>
#define PARTES 4

/// Pantalla que junta las partes de los datos («CSMoE-datos-1.zip»…) guardadas en la carpeta de la app.
@interface Datos : UIViewController
- (instancetype)initConDocumentos:(NSString *)documentos destino:(NSString *)destino final:(void (^)(void))final;
+ (BOOL)completos:(NSString *)destino;
@end
