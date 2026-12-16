#ifndef CMULTITOUCH_H
#define CMULTITOUCH_H

#include <stdint.h>

// Layout reverso do MultitouchSupport.framework (privado), o mesmo usado por
// projetos como MiddleClick. 96 bytes por contato.
typedef struct { float x, y; } MMMTPoint;
typedef struct { MMMTPoint position, velocity; } MMMTVector;

typedef struct {
    int32_t frame;
    double timestamp;
    int32_t pathIndex;      // id estável do dedo durante o contato
    int32_t state;          // 1..7, ver MMTouchState no Swift
    int32_t fingerID;
    int32_t handID;
    MMMTVector normalized; // posição 0..1, origem no canto inferior esquerdo
    float zTotal;           // "tamanho" / pressão do contato
    int32_t field9;
    float angle;
    float majorAxis;
    float minorAxis;
    MMMTVector absolute;
    int32_t field14;
    int32_t field15;
    float zDensity;
} MMMTTouch;

/// Callback chamado em uma thread do framework a cada frame de toques.
/// `widthMM`/`heightMM` são as dimensões da superfície do dispositivo.
typedef void (*MMFrameCallback)(int deviceIndex,
                                 const MMMTTouch *touches,
                                 int count,
                                 double timestamp,
                                 float widthMM,
                                 float heightMM);

/// Carrega o framework. Retorna 0 em caso de sucesso.
int mm_mt_load(void);

/// Registra o callback em todos os trackpads e inicia a leitura.
/// Ignora superfícies pequenas (ex.: Magic Mouse). Retorna o número de
/// dispositivos iniciados, ou -1 se o framework não carregou.
int mm_mt_start(MMFrameCallback callback);

/// Para todos os dispositivos iniciados.
void mm_mt_stop(void);

#endif
