#include <Arduino.h>
#include <SPI.h>
#include <RadioLib.h>
#include <U8g2lib.h>

// Pines del SX1262 en la Heltec WiFi LoRa 32 V3
#define LORA_NSS   8
#define LORA_SCK   9
#define LORA_MOSI  10
#define LORA_MISO  11
#define LORA_RST   12
#define LORA_BUSY  13
#define LORA_DIO1  14

// Pines de la pantalla OLED
#define OLED_SDA   17
#define OLED_SCL   18
#define OLED_RST   21
#define VEXT_PIN   36   // LOW = enciende la alimentacion externa (pantalla)

SX1262 radio = new Module(LORA_NSS, LORA_DIO1, LORA_RST, LORA_BUSY);

// Constructor: rotacion, SCL, SDA, RST
U8G2_SSD1306_128X64_NONAME_F_SW_I2C display(U8G2_R0, OLED_SCL, OLED_SDA, OLED_RST);

unsigned long paquetes = 0;

// Dibuja una pantalla con titulo y hasta 3 lineas de detalle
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

  // Encender la alimentacion de la pantalla
  pinMode(VEXT_PIN, OUTPUT);
  digitalWrite(VEXT_PIN, LOW);
  delay(100);

  display.begin();
  mostrar("GATEWAY LoRa", "Iniciando radio...");

  delay(2000);
  Serial.println("# Iniciando gateway SX1262...");

  SPI.begin(LORA_SCK, LORA_MISO, LORA_MOSI, LORA_NSS);

  // Debe ser IGUAL a la configuracion del nodo transmisor
  int state = radio.begin(915.0, 125.0, 9, 7,
                          RADIOLIB_SX126X_SYNC_WORD_PRIVATE, 10, 8, 1.8);

  if (state != RADIOLIB_ERR_NONE) {
    Serial.printf("# ERROR iniciando SX1262, codigo: %d\n", state);
    char err[24];
    snprintf(err, sizeof(err), "Codigo: %d", state);
    mostrar("GATEWAY LoRa", "ERROR de radio", err);
    while (true) {
      delay(1000);
    }
  }

  Serial.println("# Gateway listo, escuchando...");
  mostrar("GATEWAY LoRa", "Gateway listo,", "escuchando...", "Paquetes: 0");
}

void loop() {
  uint8_t buf[255];
  int state = radio.receive(buf, sizeof(buf));

  if (state == RADIOLIB_ERR_NONE) {
    size_t len = radio.getPacketLength();
    paquetes++;

    digitalWrite(LED_BUILTIN, HIGH);
    Serial.printf("{\"rssi\":%.1f,\"snr\":%.1f,\"len\":%u,\"hex\":\"",
                  radio.getRSSI(), radio.getSNR(), (unsigned)len);
    for (size_t i = 0; i < len; i++) {
      Serial.printf("%02x", buf[i]);
    }
    Serial.println("\"}");
    digitalWrite(LED_BUILTIN, LOW);

    char l2[24], l3[24], l4[24];
    snprintf(l2, sizeof(l2), "RSSI: %.1f dBm", radio.getRSSI());
    snprintf(l3, sizeof(l3), "SNR: %.1f dB  %uB", radio.getSNR(), (unsigned)len);
    snprintf(l4, sizeof(l4), "Paquetes: %lu", paquetes);
    mostrar("PAQUETE RECIBIDO", l2, l3, l4);

  } else if (state == RADIOLIB_ERR_CRC_MISMATCH) {
    Serial.println("# paquete con CRC invalido, descartado");
  } else if (state != RADIOLIB_ERR_RX_TIMEOUT) {
    Serial.printf("# error de recepcion, codigo: %d\n", state);
  }
}