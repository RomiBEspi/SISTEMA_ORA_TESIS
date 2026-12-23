#pragma once
#include <Arduino.h>
#include "mbedtls/gcm.h"

#define PKT_VERSION        1
#define PKT_LARGO_CABECERA 7
#define PKT_LARGO_DATOS    8
#define PKT_LARGO_TAG      16
#define PKT_LARGO_TOTAL    31

// Arma el paquete cifrado (AES-128-GCM) en out. El ESP32-S3 es little-endian,
// igual que el formato "<" del lado Python.
inline bool paquete_cifrar(const uint8_t clave[16], uint16_t id_lora, uint32_t contador,
                           uint32_t ml, uint8_t valvula, uint16_t bateria_mv, uint8_t fw,
                           uint8_t out[PKT_LARGO_TOTAL]) {
  uint8_t datos[PKT_LARGO_DATOS];

  out[0] = PKT_VERSION;
  memcpy(out + 1, &id_lora, 2);
  memcpy(out + 3, &contador, 4);

  memcpy(datos, &ml, 4);
  datos[4] = valvula;
  memcpy(datos + 5, &bateria_mv, 2);
  datos[7] = fw;

  uint8_t nonce[12] = {0};
  memcpy(nonce, out + 1, 6);  // id_lora + contador; el resto en ceros

  mbedtls_gcm_context ctx;
  mbedtls_gcm_init(&ctx);
  int rc = mbedtls_gcm_setkey(&ctx, MBEDTLS_CIPHER_ID_AES, clave, 128);
  if (rc == 0) {
    rc = mbedtls_gcm_crypt_and_tag(&ctx, MBEDTLS_GCM_ENCRYPT, PKT_LARGO_DATOS,
                                   nonce, 12, out, PKT_LARGO_CABECERA,
                                   datos, out + PKT_LARGO_CABECERA,
                                   PKT_LARGO_TAG,
                                   out + PKT_LARGO_CABECERA + PKT_LARGO_DATOS);
  }
  mbedtls_gcm_free(&ctx);
  return rc == 0;
}