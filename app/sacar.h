#include <stdint.h>
/// Suma lo que ocupa por dentro un .zip; 0 si no está completo o no es un zip.
uint64_t zip_tamano(const char *zip);
/// Saca todo el .zip en la carpeta; va sumando lo hecho en «hecho». 0 = bien; 1 = zip dañado o a medias; 2 = no se pudo guardar.
int zip_sacar(const char *zip, const char *destino, _Atomic uint64_t *hecho);
