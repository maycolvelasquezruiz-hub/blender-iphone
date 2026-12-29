/* SPDX-License-Identifier: GPL-2.0-or-later — Modo Actor: lo que comparten las piezas nativas. */
#pragma once

#import <ARKit/ARKit.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMotion/CoreMotion.h>
#import <UIKit/UIKit.h>

#import "actor.h"

NS_ASSUME_NONNULL_BEGIN

/* --- ajustes.mm: ajustes, llavero y mensajes con Python --- */
FOUNDATION_EXTERN NSString *AMCarpeta(void); /* Library/Application Support/jairo/actor */
FOUNDATION_EXTERN id _Nullable AMAjuste(NSString *clave);
FOUNDATION_EXTERN BOOL AMSi(NSString *clave);
FOUNDATION_EXTERN void AMPoner(NSString *clave, id valor);
FOUNDATION_EXTERN NSString *AMClave(NSString *nombre);
FOUNDATION_EXTERN void AMGuardarClave(NSString *nombre, NSString *valor);
FOUNDATION_EXTERN void AMOrden(NSDictionary *orden); /* de los botones a Python */
FOUNDATION_EXTERN UIViewController *_Nullable AMArriba(void);
FOUNDATION_EXTERN UIWindow *_Nullable AMVentana(void);
FOUNDATION_EXTERN void AMAvisar(NSString *titulo, NSString *mensaje);

/* --- lector.mm: de una imagen a cuerpo, manos y cara --- */
@interface AMLector : NSObject
/** `cara`: 52 gestos ya leídos por ARKit (o NULL). Rellena lo que falta de `l`. */
- (void)leer:(CVPixelBufferRef)imagen
        giro:(int)grados
           t:(double)t
       salida:(ActorLectura *)l
        quieto:(BOOL)foto;
- (void)soltar; /* libera la memoria de los lectores */
@property(nonatomic) BOOL manos, cara;
@property(nonatomic, readonly) NSString *problema;
/** La última imagen derecha, chica, para la vista previa. */
@property(nonatomic, copy, nullable) void (^alVer)(CGImageRef imagen, const ActorLectura *l);
@end

/* --- camara.mm --- */
typedef NS_ENUM(NSInteger, AMFuente) { AMFuenteFaceID = 0, AMFuenteAdelante = 1, AMFuenteAtras = 2, AMFuenteArchivo = 3 };

@interface AMCamara : NSObject
+ (instancetype)una;
- (void)prender:(BOOL)atras listo:(void (^)(NSString *_Nullable error))listo;
- (void)prenderArchivo:(NSString *)ruta repetir:(BOOL)repetir;
- (void)apagar;
@property(nonatomic, readonly) BOOL prendida;
@property(nonatomic, readonly) AMFuente fuente;
@property(nonatomic, readonly) AMLector *lector;
@property(nonatomic, readonly) double porSegundo; /* lecturas por segundo */
@property(nonatomic, readonly) NSString *resumen; /* cómo va la lectura, para los ajustes */
@property(atomic) BOOL fino; /* leer con el lector más exacto (al capturar una pose) */
@property(atomic) BOOL descanso; /* el personaje está quieto: dos lecturas por segundo bastan */
- (BOOL)ultima:(ActorLectura *)l desde:(uint32_t)cuadro;
@end

/* --- voz.mm: hablar y escuchar --- */
@interface AMVoz : NSObject
+ (instancetype)una;
- (void)decir:(NSString *)texto;
- (void)escuchar:(BOOL)si; /* órdenes: «pose», «graba», «corte»… */
/** Escribe lo que dices hasta que te callas. Al final llama con texto nil y fin = YES. */
- (void)dictar:(void (^)(NSString *_Nullable texto, BOOL fin))alTexto;
- (void)terminarDictado;
@property(nonatomic, readonly) BOOL escuchando;
@property(nonatomic, copy, nullable) void (^alOir)(NSString *orden); /* pose, graba, para, sigue, calibra */
@end

/* --- panel.mm, chat.mm, hoja.mm --- */
@interface AMPanel : NSObject
+ (instancetype)uno;
- (void)instalar;
- (void)recibir:(NSDictionary *)aviso; /* de Python */
- (void)abrir;
- (void)cerrar;
@property(nonatomic, readonly) BOOL abierto;
@property(nonatomic, readonly) NSArray<NSString *> *personajes;
@end

@interface AMChat : UIView
@property(nonatomic, copy, nullable) void (^alCerrar)(void);
@property(nonatomic) BOOL trabajando; /* la IA está con un pedido */
- (void)recibir:(NSDictionary *)aviso;
- (void)enfocar;
@end

FOUNDATION_EXTERN void AMMostrarHoja(void); /* ajustes del Modo Actor */

/* --- estilo.mm: el mismo cristal de los botones de la app --- */
FOUNDATION_EXTERN UIView *AMCristal(CGFloat radio, UIView *_Nonnull *_Nonnull contenido);
FOUNDATION_EXTERN UIButton *AMBoton(NSString *simbolo, NSString *nombre, void (^_Nullable accion)(UIButton *b));
FOUNDATION_EXTERN UILabel *AMTexto(CGFloat tam, UIFontWeight peso, UIColor *_Nullable color);
FOUNDATION_EXTERN void AMToque(BOOL fuerte);

NS_ASSUME_NONNULL_END
