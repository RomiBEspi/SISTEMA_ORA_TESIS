#pragma once
#include <stdint.h>
// Copia este archivo como secrets.h y completa los valores. secrets.h NO se sube a Git.
// Clave: 16 bytes aleatorios; se genera con: openssl rand -hex 16
#define ID_LORA 1
static const uint8_t CLAVE_LORA[16] = { 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
                                        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };
