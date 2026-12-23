#include <Arduino.h>
#include <SPI.h>
#include <RadioLib.h>
#include <U8g2lib.h>
#include <Preferences.h>
#include "paquete.h"
#include "secrets.h"   // ID_LORA y CLAVE_LORA (no se sube a Git)

// Pines del SX1262 en la Heltec WiFi LoRa 32 V3
#define LORA_NSS   8
#define LORA_SCK   9
#define LORA_MOSI  10
#define LORA_MISO  11
#define LORA_RST   12
#define LORA_BUSY  13
#define LORA_DIO1  14

// Pantalla OLED
#define OLED_SDA   17
#define OLED_SCL   18
#define OLED_RST   21
#define VEXT_PIN   36

#define VERSION_FW 0x10   // 1.0
#define INTERVALO_MS 5000

SX1262 radio = new Module(LORA_NSS, LORA_DIO1, LORA_RST, LORA_BUSY);
U8G2_SSD1306_128X64_NONAME_F_SW_I2C display(U8G2_R0, OLED_SCL, OLED_SDA, OLED_RST);
Preferences prefs;

uint32_t contador = 0;   // se guarda en memoria no volatil: sobrevive a reinicios
uint32_t ml_acumulados = 0;

void mostrar(const char* l1, const char* l2 = "", const char* l3 = "", const char* l4 = "") {
  display.clearBuffer();
  display.setFont(u8g2_font_6x12_tf);
  display.drawStr(0, 12, l1);
  display.drawHLine(0, 16, 128);
  display.drawStr(0, 30, l2);
  display.drawStr(0, 44, l3);
  display.drawStr(0, 58, l4);
  display.sendBuffer();
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_BUILTIN, OUTPUT);
  pinMode(VEXT_PIN, OUTPUT);
  digitalWrite(VEXT_PIN, LOW);
  delay(100);

  display.begin();
  mostrar("NODO v1 (simulado)", "Iniciando radio...");
  delay(2000);

  prefs.begin("nodo", false);
  contador = prefs.getUInt("cnt", 0);
  ml_acumulados = prefs.getUInt("ml", 0);
  Serial.printf("Estado guardado: contador=%lu, ml=%lu\n",
                (unsigned long)contador, (unsigned long)ml_acumulados);

  SPI.begin(LORA_SCK, LORA_MISO, LORA_MOSI, LORA_NSS);
  int state = radio.begin(915.0, 125.0, 9, 7,
                          RADIOLIB_SX126X_SYNC_WORD_PRIVATE, 10, 8, 1.8);
  if (state != RADIOLIB_ERR_NONE) {
    Serial.printf("Error al iniciar SX1262, codigo: %d\n", state);
    char err[24];
    snprintf(err, sizeof(err), "Codigo: %d", state);
    mostrar("NODO v1", "ERROR de radio", err);
    while (true) delay(1000);
  }
  Serial.println("SX1262 OK");
}

void loop() {
  // Caudal simulado: entre 100 y 499 mL por intervalo
  ml_acumulados += 100 + (esp_random() % 400);
  contador++;
  prefs.putUInt("cnt", contador);   // guardar ANTES de transmitir: nunca se repite
  prefs.putUInt("ml", ml_acumulados);

  uint8_t pkt[PKT_LARGO_TOTAL];
  bool ok = paquete_cifrar(CLAVE_LORA, ID_LORA, contador, ml_acumulados,
                           1 /*valvula abierta*/, 3700 /*mV simulado*/,
                           VERSION_FW, pkt);

  char l2[28], l3[28], l4[28];
  snprintf(l2, sizeof(l2), "Cnt: %lu", (unsigned long)contador);
  snprintf(l3, sizeof(l3), "Litros: %.3f", ml_acumulados / 1000.0);

  if (!ok) {
    Serial.println("ERROR al cifrar");
    mostrar("NODO v1", l2, l3, "ERROR cifrado");
    delay(INTERVALO_MS);
    return;
  }

  digitalWrite(LED_BUILTIN, HIGH);
  int state = radio.transmit(pkt, PKT_LARGO_TOTAL);
  digitalWrite(LED_BUILTIN, LOW);

  if (state == RADIOLIB_ERR_NONE) {
    snprintf(l4, sizeof(l4), "TX OK (%d bytes)", PKT_LARGO_TOTAL);
    Serial.printf("TX OK cnt=%lu ml=%lu\n",
                  (unsigned long)contador, (unsigned long)ml_acumulados);
  } else {
    snprintf(l4, sizeof(l4), "TX ERROR %d", state);
    Serial.printf("TX ERROR %d\n", state);
  }
  mostrar("NODO v1 (simulado)", l2, l3, l4);
  delay(INTERVALO_MS);
}