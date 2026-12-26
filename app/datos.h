#import <UIKit/UIKit.h>

/// Pantalla que junta las partes de los datos («CSMoE-parte-1-de-5.zip»…) guardadas en la carpeta de la app.
@interface Datos : UIViewController
- (instancetype)initConDocumentos:(NSString *)documentos destino:(NSString *)destino final:(void (^)(void))final;
+ (BOOL)completos:(NSString *)destino;
@end
