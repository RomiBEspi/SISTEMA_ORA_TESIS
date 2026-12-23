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

int contador = 0;
int exitosos = 0;
int fallidos = 0;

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
  mostrar("NODO TRANSMISOR", "Iniciando radio...");

  delay(2000);
  Serial.println("Iniciando SX1262...");

  SPI.begin(LORA_SCK, LORA_MISO, LORA_MOSI, LORA_NSS);

  int state = radio.begin(915.0, 125.0, 9, 7,
                          RADIOLIB_SX126X_SYNC_WORD_PRIVATE, 10, 8, 1.8);

  if (state != RADIOLIB_ERR_NONE) {
    Serial.print("Error al iniciar SX1262, codigo: ");
    Serial.println(state);
    char err[24];
    snprintf(err, sizeof(err), "Codigo: %d", state);
    mostrar("NODO TRANSMISOR", "ERROR de radio", err);
    while (true) {
      delay(1000);
    }
  }

  Serial.println("SX1262 OK: radio inicializada");
  mostrar("NODO TRANSMISOR", "Radio OK", "Listo para enviar");
  delay(1500);
}

void loop() {
  String mensaje = "Hola LoRa #" + String(contador);

  Serial.print("Enviando: ");
  Serial.print(mensaje);
  Serial.print(" ... ");

  // Pantalla: aviso antes de transmitir
  char l2[32], l3[32], l4[32];
  snprintf(l2, sizeof(l2), "%s", mensaje.c_str());
  mostrar("NODO TRANSMISOR", l2, "Enviando...");

  digitalWrite(LED_BUILTIN, HIGH);
  int state = radio.transmit(mensaje);
  digitalWrite(LED_BUILTIN, LOW);

  if (state == RADIOLIB_ERR_NONE) {
    exitosos++;
    unsigned long ms = (unsigned long)(radio.getTimeOnAir(mensaje.length()) / 1000);

    Serial.print("OK (tiempo en el aire: ");
    Serial.print(ms);
    Serial.println(" ms)");

    snprintf(l3, sizeof(l3), "OK  aire: %lu ms", ms);
    snprintf(l4, sizeof(l4), "Enviados: %d", exitosos);
    mostrar("NODO TRANSMISOR", l2, l3, l4);
  } else {
    fallidos++;
    Serial.print("ERROR, codigo: ");
    Serial.println(state);

    snprintf(l3, sizeof(l3), "ERROR codigo: %d", state);
    snprintf(l4, sizeof(l4), "Fallidos: %d", fallidos);
    mostrar("NODO TRANSMISOR", l2, l3, l4);
  }

  contador++;
  delay(5000);
}