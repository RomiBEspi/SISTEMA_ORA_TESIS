#include <Arduino.h>
#include <SPI.h>
#include <RadioLib.h>

// Pines del SX1262 en la Heltec WiFi LoRa 32 V3
#define LORA_NSS   8
#define LORA_SCK   9
#define LORA_MOSI  10
#define LORA_MISO  11
#define LORA_RST   12
#define LORA_BUSY  13
#define LORA_DIO1  14

SX1262 radio = new Module(LORA_NSS, LORA_DIO1, LORA_RST, LORA_BUSY);

int contador = 0;

void setup() {
  Serial.begin(115200);
  pinMode(LED_BUILTIN, OUTPUT);
  delay(2000);
  Serial.println("Iniciando SX1262...");

  SPI.begin(LORA_SCK, LORA_MISO, LORA_MOSI, LORA_NSS);

  int state = radio.begin(915.0, 125.0, 9, 7,
                          RADIOLIB_SX126X_SYNC_WORD_PRIVATE, 10, 8, 1.8);

  if (state != RADIOLIB_ERR_NONE) {
    Serial.print("Error al iniciar SX1262, codigo: ");
    Serial.println(state);
    while (true) {
      delay(1000);
    }
  }

  Serial.println("SX1262 OK: radio inicializada");
}

void loop() {
  String mensaje = "Hola LoRa #" + String(contador);

  Serial.print("Enviando: ");
  Serial.print(mensaje);
  Serial.print(" ... ");

  digitalWrite(LED_BUILTIN, HIGH);
  int state = radio.transmit(mensaje);
  digitalWrite(LED_BUILTIN, LOW);

  if (state == RADIOLIB_ERR_NONE) {
    Serial.print("OK (tiempo en el aire: ");
    Serial.print((unsigned long)(radio.getTimeOnAir(mensaje.length()) / 1000));
    Serial.println(" ms)");
  } else {
    Serial.print("ERROR, codigo: ");
    Serial.println(state);
  }

  contador++;
  delay(5000);
}