//  Este es el código para el ESP32 del módulo principal
//
//  Las direcciones I2C de los slots o módulos demsontables son:
//    Modulo 1 -> direccion I2C 0x08
//    Modulo 2 -> direccion I2C 0x09
//    Modulo 3 -> direccion I2C 0x0A
//    Modulo 4 -> direccion I2C 0x0B
//
//  Los modulos desmontables pueden ser tipo DI, DO o AI.

// Se importan las librerías

#include <Wire.h>
#include <Adafruit_GFX.h>
#include <Adafruit_SH110X.h>
#include "BluetoothSerial.h"

#if !defined(CONFIG_BT_ENABLED) || !defined(CONFIG_BLUEDROID_ENABLED)
#error Bluetooth no esta habilitado en las configuraciones del ESP32
#endif

BluetoothSerial SerialBT;

// Nombre con el que aparce el ESP32 en BLuetooth

#define NOMBRE_BT          "MODULO-PATO"

#define NUM_MODULOS        4
#define PINES_POR_MODULO   4
#define ID_I2C            0x08       // Número de módulo o slot que usa
#define FRAME_LEN          10
#define VREF_AI            5.0f       // Voltaje de referencia para el ADC
#define POLL_MS            60         // Periodo de lectura de los esclavos
#define MAX_FALLOS          3         // Lecturas fallidas antes de dar de baja

// Tiempo sin recibir nada de la app (con latido activo) antes de
// cerrar el enlace. La app envia PING cada 2 s.

#define LATIDO_TIMEOUT_MS  8000

// Tiempo que se muestra el logo al encender

#define LOGO_MS            1500

// Variables que usa el OLED

#define i2c_Address        0x3c
#define SCREEN_WIDTH       128
#define SCREEN_HEIGHT      64
#define OLED_RESET         -1

Adafruit_SH1106G display = Adafruit_SH1106G(SCREEN_WIDTH, SCREEN_HEIGHT, &Wire, OLED_RESET);
bool oledOk = false;
bool OLED_Desactualizado = true;
bool btClienteAnterior = false;

// Todo esto es el logo de PATO que aparece al inicio

const unsigned char logoDragon[] PROGMEM = {
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x0C, 0x00, 0x30, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x70, 0x00, 0xE0, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xE0, 0x03, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03, 0x80, 0x1F, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x0F, 0x00, 0x7E, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1E, 0x03, 0xFC, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x3C, 0x1F, 0xF8, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x78, 0xFF, 0xF0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xE0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0xFF, 0xFF, 0xC7, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x07, 0xFF, 0xFF, 0x9F, 0xFC, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x0F, 0xFF, 0xFF, 0x9F, 0xFF, 0x80, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1F, 0xFF, 0xFF, 0xF3, 0xFF, 0xE0, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x7F, 0xFF, 0xFE, 0x00, 0xFC, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x03, 0xFF, 0xFF, 0xF0, 0x7E, 0x7E, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x07, 0xFF, 0xFF, 0xE3, 0xFF, 0xFF, 0xC0, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x0F, 0xFF, 0xFF, 0x8F, 0xFF, 0xFF, 0xF0, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x1F, 0xFF, 0x7F, 0xBF, 0xFF, 0xFF, 0xFC, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x3F, 0xFE, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xFC, 0xFF, 0xFF, 0xC7, 0xFF, 0xFF, 0x80, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x01, 0xFF, 0xF9, 0xFF, 0xFC, 0x1F, 0xFF, 0xFF, 0xE0, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x03, 0xFF, 0xE7, 0xFF, 0xF0, 0xFF, 0xFF, 0xFE, 0x30, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x01, 0xFF, 0x8F, 0xFF, 0xC3, 0xFF, 0xF0, 0x1F, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x01, 0xFC, 0x0F, 0xFF, 0x8F, 0xFF, 0xFC, 0x07, 0x80, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x01, 0xF0, 0x1F, 0xFF, 0x1F, 0xFF, 0xFF, 0x03, 0xC0, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x03, 0xC0, 0x3F, 0xFE, 0x3F, 0xFF, 0xFF, 0x81, 0xE0, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x07, 0x9F, 0xFF, 0xFE, 0x7F, 0xFF, 0xFF, 0xC0, 0xF0, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x0F, 0x3F, 0xFE, 0x3F, 0xFF, 0xFF, 0xFF, 0xE0, 0xF8, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x3E, 0x7F, 0xF8, 0x3F, 0xFF, 0xFF, 0xFF, 0xF0, 0x7C, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x7D, 0xFC, 0xC0, 0x3F, 0xF9, 0xFF, 0xFF, 0xF0, 0x7C, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x03, 0xFB, 0xC0, 0x00, 0x3F, 0xCF, 0xFF, 0x87, 0xF8, 0x7E, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x0F, 0xF7, 0x80, 0x00, 0x7E, 0x3F, 0xFF, 0xF0, 0x7C, 0x27, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x3F, 0xFF, 0x00, 0x00, 0xFC, 0xFF, 0xFF, 0xFE, 0x1C, 0x23, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x01, 0xFF, 0xFF, 0x00, 0x01, 0xF1, 0xFF, 0xFF, 0xFF, 0x8C, 0x30, 0x80, 0x00, 0x00,
  0x00, 0x00, 0x00, 0xFF, 0xFF, 0x00, 0x07, 0xE0, 0x3F, 0xFF, 0xFF, 0xE6, 0x10, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x7F, 0xFD, 0x00, 0x3F, 0xE0, 0x0F, 0xFF, 0xFF, 0xF2, 0x10, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x7F, 0xF8, 0x00, 0xFF, 0xE0, 0x07, 0xFF, 0xFF, 0xF0, 0x18, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x1F, 0xC8, 0x1B, 0xFF, 0xF0, 0x07, 0xFF, 0xFF, 0xF0, 0x18, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x0C, 0x08, 0x1F, 0xE1, 0xF8, 0x03, 0xFE, 0x7F, 0xF0, 0x18, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x0C, 0x00, 0x1E, 0x00, 0x18, 0x03, 0xF8, 0x1F, 0xF0, 0x18, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x04, 0x02, 0x78, 0x00, 0x00, 0x03, 0xE0, 0x07, 0xF0, 0x78, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x03, 0xF0, 0x00, 0x00, 0x03, 0x8F, 0xE3, 0xF0, 0x78, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x01, 0xC0, 0x00, 0x00, 0x03, 0x3F, 0xF8, 0xF0, 0x58, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x03, 0x80, 0x00, 0x00, 0x00, 0xFF, 0xFE, 0xE0, 0x48, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00, 0x03, 0xFF, 0xFF, 0x60, 0x48, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x02, 0x5E, 0x00, 0x00, 0x00, 0x07, 0xFF, 0xFF, 0x60, 0x80, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x01, 0xFC, 0x00, 0x00, 0x00, 0x07, 0xFF, 0xFE, 0x00, 0x80, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0xFC, 0x00, 0x00, 0x00, 0x0F, 0xFF, 0xFC, 0x00, 0x80, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x7C, 0x00, 0x00, 0x00, 0x1F, 0xFF, 0xFC, 0x01, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x3E, 0x00, 0x00, 0x00, 0x3F, 0x1F, 0xF8, 0x09, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x0E, 0x00, 0x00, 0x00, 0x00, 0x01, 0xF0, 0x1B, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x7F, 0xFC, 0xF0, 0x3A, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0xFF, 0xFC, 0xE0, 0x6C, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03, 0xFF, 0xF9, 0x80, 0xCC, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x0F, 0xFF, 0xE3, 0x21, 0x88, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1F, 0xFF, 0x80, 0xC3, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x7F, 0xFF, 0x03, 0xC6, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0xFF, 0xFC, 0x0F, 0x58, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x07, 0xFF, 0xF2, 0x3C, 0x70, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x3F, 0xFF, 0x84, 0xE0, 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0xFF, 0xFC, 0x1F, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x1F, 0xFF, 0x80, 0x3C, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x3F, 0xC0, 0x00, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
};

// Control del latido con la app

unsigned long ultimoMensajeApp = 0;   // Ultima vez que llego algo de la app
bool appUsaLatido = false;            // TRUE tras recibir el primer PING

// Se define una enumeración para detectar el tipo de módulo conectado

enum TipoModulo : uint8_t { TIPO_NINGUNO = 0, TIPO_DI, TIPO_DO, TIPO_AI };

// Struct creado para almacenar la información de los módulos (por ejemplo que es y donde esta)

struct Modulo {
  TipoModulo tipo = TIPO_NINGUNO;               // Almacena el tipo de módulo
  uint8_t fallos = 0;                           // Cuenta los fallos hasta dar por muerto o desconectado el módulo
  uint8_t mascara = 0;                          // Para DI y DO, almacena el estado de sus puertos
  uint16_t analogico[PINES_POR_MODULO] = {0};   // Lo mismo que lo anterior pero para AI
  int16_t analogicoEnviado[PINES_POR_MODULO] = {-1000, -1000, -1000, -1000};  // Se compara los valores antes de enviar, cosa que no manda lo mismo a cada rato
};

Modulo modulos[NUM_MODULOS];
unsigned long ultimoPoll = 0;

void procesarComandoBluetooth(String msg);              // Procesa los comandos de Bluetooth
bool leerTrama(uint8_t addr, uint8_t *buf);             // Manda solicitud de estado a los modulos desmontables
void sondearModulo(int idx);                            // Consulta toda la información de un módulo conectado
void enviarModulo(int idx);                             // Envía a la aplicación la información del módulo conectado
void enviarPinesModulo(int idx);                        // Envía a la app, el estado de los puertos
void enviarPin(int idx, int pin, const String &valor);  // Lo mismo pero solo para un puerto
void enviarBT(const String &linea);
const char *nombreTipo(TipoModulo t);
void dibujarPantalla();                                 // Actualiza la información mostrada en el OLED
void mostrarLogo();                                     // Muestra el logo
void imprimirCentrado(const String &texto, int y);      // Centra el texto del OLED adecuadamente

void setup() {


  Serial.begin(115200);
  Wire.begin();                                         // Inicializa el bus de comunicación I2C del ESP32.
  Wire.setClock(100000);
  Wire.setTimeOut(30);
  SerialBT.begin(NOMBRE_BT);                            // Inicializa el Bluetooth del ESP32.
  SerialBT.setTimeout(50);
  Serial.println("Bluetooth listo: " NOMBRE_BT);
  oledOk = display.begin(i2c_Address, true);            // Inicia el display en el OLED

  // Comprueba si la pantalla OLED fue inicializada correctamente.
  if (!oledOk) {

    Serial.println("OLED no encontrada, se continua sin pantalla");

  } else {

    display.setRotation(2);       // Gira la pantalla OLED 180 grados.
    mostrarLogo();                // Muestra el logotipo de PATO.
    delay(LOGO_MS);
  }
}

void loop() {

  // Comprueba si hay información disponible para leer desde la conexión Bluetooth.
  if (SerialBT.available()) {

    ultimoMensajeApp = millis();                          // Guarda cuando llegóe el mensaje
    String mensaje = SerialBT.readStringUntil('\n');      // Guarda lo que llegó
    mensaje.trim();

    // Comprueba que el mensaje no esté vacío.
    if (mensaje.length() > 0) {
      procesarComandoBluetooth(mensaje);                  // Manda a procesar lo que se recibió
    }
  }

  // Comprueba si han transcurrido al menos 60 ms desde la última consulta a los módulos.
  if (millis() - ultimoPoll >= POLL_MS) {

    ultimoPoll = millis();                      // Actualiza el instante de la última consulta.

    // Recorre los cuatro slots disponibles para consultar cada uno.
    for (int i = 0; i < NUM_MODULOS; i++) {

      sondearModulo(i);
    }
  }

  static unsigned long ultimoEnvioAI = 0;

  // Comprueba si han transcurrido 500 ms desde el último envío.
  if (millis() - ultimoEnvioAI >= 500) {

    ultimoEnvioAI = millis();

    for (int i = 0; i < NUM_MODULOS; i++) {

      // Comprueba si el módulo conectado es de entradas analógicas, si es asi envía el valor de sus puertos.
      if (modulos[i].tipo == TIPO_AI) {

        enviarPinesModulo(i);
      }
    }
  }

  // Comprueba si actualmente existe un dispositivo conectado al Bluetooth del ESP32.
  bool btCliente = SerialBT.hasClient();

  // Comprueba si se desconectó o no
  if (btCliente != btClienteAnterior) {

    btClienteAnterior = btCliente;    // Vuelve a estar disponible
    OLED_Desactualizado = true;                 // Indica que la pantalla OLED necesita actualizarse.
    ultimoMensajeApp = millis();
    appUsaLatido = false;
  }


  // Comprueba tres condiciones:
  //
  // 1. Existe un dispositivo conectado por Bluetooth.
  // 2. La aplicación ya ha enviado al menos un PING.
  // 3. Han transcurrido más de 8000 ms sin recibir mensajes.
  //
  // Si se cumplen las tres condiciones, se considera que la app ha perdido la comunicación, y deja de intentar recoenctarse.

  if (btCliente && appUsaLatido &&
      millis() - ultimoMensajeApp > LATIDO_TIMEOUT_MS) {

    Serial.println("Sin latido de la app: se cierra el enlace Bluetooth");
    SerialBT.disconnect();                                                    // Desconecta el enlace Bluetooth.
    appUsaLatido = false;
  }


  // Comprueba si existe algún cambio que requiera actualizar el OLED
  if (OLED_Desactualizado) {

    // Indica que la pantalla ya no tiene actualizaciones pendientes, por lo que envía lo mismo.
    OLED_Desactualizado = false;
    dibujarPantalla();
  }
}

bool leerTrama(uint8_t addr, uint8_t *buf) {

  uint8_t n = Wire.requestFrom(addr, (uint8_t)FRAME_LEN);     // Solicita 10 bytes al dispositivo esclavo.

  if (n != FRAME_LEN) {                                       // Comprueba que se hayan recibido exactamente 10 bytes, sino se descartan.

    while (Wire.available()) Wire.read();
    return false;
  }

  uint8_t chk = 0;

  for (int i = 0; i < FRAME_LEN; i++) {                       // Recorre los 10 bytes recibidos y los almacena

    buf[i] = Wire.read();

    if (i < FRAME_LEN - 1) {
      chk ^= buf[i];
    }
  }

  return (chk == buf[FRAME_LEN - 1]);
}

void sondearModulo(int idx) {

  Modulo &m = modulos[idx];

  // Calcula la dirección I2C correspondiente al slot.
  //
  // idx = 0 -> 0x08
  // idx = 1 -> 0x09
  // idx = 2 -> 0x0A
  // idx = 3 -> 0x0B

  uint8_t addr = ID_I2C + idx;

  uint8_t buf[FRAME_LEN];

  bool ok = leerTrama(addr, buf);         // Solicita la información al módulo y comprueba que la trama llegara bien.

  // Si la lectura no fue correcta:
  if (!ok) {

    // Comprueba si anteriormente había un módulo reconocido.
    if (m.tipo != TIPO_NINGUNO) {

      m.fallos++;

      // Si se alcanzan tres errores consecutivos, se considera que el módulo ha sido desconectado.
      if (m.fallos >= MAX_FALLOS) {

        m.tipo = TIPO_NINGUNO;
        m.fallos = 0;
        enviarModulo(idx);                // Informa a la aplicación que el módulo está desconectado.
        OLED_Desactualizado = true;       // Solicita actualizar la pantalla OLED.
      }
    }
    return;
  }

  m.fallos = 0;

  TipoModulo nuevoTipo = TIPO_NINGUNO;            // Inicialmente se considera que el tipo es desconocido.
  if (buf[0] == 'D') nuevoTipo = TIPO_DI;         // Si el primer byte es 'D', es un módulo DI.
  else if (buf[0] == 'O') nuevoTipo = TIPO_DO;    // Si el primer byte es 'O', es un módulo DO.
  else if (buf[0] == 'A') nuevoTipo = TIPO_AI;    // Si el primer byte es 'A', es un módulo AI.
  else return;

  // Compara el tipo recibido con el tipo que estaba registrado.
  //
  // Si son diferentes, significa que:
  // - Se ha conectado un módulo nuevo.
  // - Se ha cambiado el módulo conectado.
  // - Se ha identificado por primera vez el módulo.
  // 
  // Por lo que todo se actualiza

  if (nuevoTipo != m.tipo) {

    m.tipo = nuevoTipo;
    m.mascara = 0;

    for (int p = 0; p < PINES_POR_MODULO; p++) {

      m.analogico[p] = 0;
      m.analogicoEnviado[p] = -1000;
    }


    // Si el módulo detectado es de entradas analógicas
    if (m.tipo == TIPO_AI) {

      for (int p = 0; p < PINES_POR_MODULO; p++) {

        m.analogico[p] =
          buf[1 + 2 * p] | (buf[2 + 2 * p] << 8);
      }

    } else {

      // Si el módulo es DI o DO
      m.mascara = buf[1] & 0x0F;
    }

    enviarModulo(idx);            // Informa a la app del nuevo módulo detectado.
    enviarPinesModulo(idx);       // Envía los valores iniciales de sus cuatro pines.
    OLED_Desactualizado = true;   // Solicita actualizar la pantalla OLED.
    return;
  }


  // Comprueba si el módulo es de entradas o salidas digitales.
  if (m.tipo == TIPO_DI || m.tipo == TIPO_DO) {

    // Obtiene los cuatro estados digitales actuales.
    uint8_t nueva = buf[1] & 0x0F;

    // Compara la máscara nueva con la anterior, para saber que cambió
    uint8_t cambios = nueva ^ m.mascara;

    // Si existe al menos un cambio, se actualizan los bits que cambiaron

    if (cambios) {

      m.mascara = nueva;

      for (int p = 0; p < PINES_POR_MODULO; p++) {

        if (cambios & (1 << p)) {

          enviarPin(idx, p + 1, String((nueva >> p) & 1));
        }
      }
    }
  }


  // Actualización de datos del módulo AI

  else if (m.tipo == TIPO_AI) {

    for (int p = 0; p < PINES_POR_MODULO; p++) {

      // Reconstruye el valor ADC utilizando dos bytes.
      uint16_t raw =
        buf[1 + 2 * p] | (buf[2 + 2 * p] << 8);

      if (raw > 1023) raw = 1023;

      m.analogico[p] = raw;                                       // Actualiza el valor analógico almacenado.

      // Compara la lectura actual con la última lectura enviada, si la diferencia es igual o superior a 4 unidades, se cambia el valor.
      if (abs((int)raw - (int)m.analogicoEnviado[p]) >= 4) {

        m.analogicoEnviado[p] = raw;

        float volt = raw * VREF_AI / 1023.0f;

        enviarPin(idx, p + 1, String(volt, 2));
      }
    }
  }
}

// Enviar información por Bluetooth a la app
void enviarBT(const String &linea) {

  if (SerialBT.hasClient()) {         // Comprueba si existe un dispositivo conectado

    SerialBT.print(linea + "\n");     // Envía el mensaje
  }
  Serial.println(linea);
}


// Conversión de tipo de módulo a texto para enviar
const char *nombreTipo(TipoModulo t) {

  switch (t) {

    case TIPO_DI: return "DI";
    case TIPO_DO: return "DO";
    case TIPO_AI: return "AI";
    default: return "OFF";
  }
}


// Envío del slot del módulo en base a su ID

void enviarModulo(int idx) {

  Modulo &m = modulos[idx];

  if (m.tipo == TIPO_NINGUNO) {

    enviarBT("MODULE:" + String(idx + 1) + ":OFF");

  } else {

    enviarBT(
      "MODULE:" + String(idx + 1) + ":" +
      nombreTipo(m.tipo) + ":" +
      String(PINES_POR_MODULO)
    );
  }
}


// Enviar el estado de los pines

void enviarPin(int idx, int pin, const String &valor) {

  enviarBT(
    "PIN:" + String(idx + 1) + ":" +
    String(pin) + ":" + valor
  );
}


// Enviar el estado de los 4 pines de un módulo

void enviarPinesModulo(int idx) {

  Modulo &m = modulos[idx];

  for (int p = 0; p < PINES_POR_MODULO; p++) {

    // Si es un módulo digital DI o DO:
    if (m.tipo == TIPO_DI || m.tipo == TIPO_DO) {
      enviarPin(idx, p + 1, String((m.mascara >> p) & 1));

    }

    // Si es un módulo analógico AI:
    else if (m.tipo == TIPO_AI) {

      float volt = m.analogico[p] * VREF_AI / 1023.0f;    // Convierte el valor ADC a voltios.
      m.analogicoEnviado[p] = m.analogico[p];
      enviarPin(idx, p + 1, String(volt, 2));             // Envía el voltaje con dos decimales.
    }
  }
}

// Interpreta los mensajes recibidos
void procesarComandoBluetooth(String msg) {

  msg.trim();
  msg.toUpperCase();        // Convierte todos los caracteres a mayúsculas.

  // Comprueba si el mensaje recibido es PING, para mantener el contacto con la app
  if (msg == "PING") {

    appUsaLatido = true;

    if (SerialBT.hasClient()) {
      SerialBT.print("PONG\n");     // Responde a la aplicación con PONG.
    }
    return;
  }

  // Comprueba si la aplicación solicita información de todos los módulos conectados.
  if (msg == "GET_MODULES") {

    for (int i = 0; i < NUM_MODULOS; i++) {

      enviarModulo(i);                            // Envía la identificación del módulo.

      if (modulos[i].tipo != TIPO_NINGUNO) {

        enviarPinesModulo(i);                     // Envía los valores actuales de sus cuatro pines.
      }
    }
    return;
  }


  // Comprueba si el mensaje comienza con SET: (Solo para DO)
  if (msg.startsWith("SET:")) {

    // Variables que almacenarán:
    // mod -> Número del módulo.
    // pin -> Número del pin.
    // val -> Estado que se desea establecer (0 o 1).
  
    int mod = 0, pin = 0, val = 0;

    // Interpreta el mensaje recibido utilizando sscanf.
    //
    // Formato esperado:
    // SET:modulo:pin:valor
    //
    // Ejemplo:
    // SET:2:3:1
    //
    // Significa activar el pin 3 del módulo 2.

    if (sscanf(msg.c_str(), "SET:%d:%d:%d", &mod, &pin, &val) != 3) {

      enviarBT("ERR:FORMATO");    // Si el formato es incorrecto, envía un error.
      return;
    }

    // Comprueba que el módulo y el pin existan, y si no, envia error
    if (mod < 1 || mod > NUM_MODULOS ||
        pin < 1 || pin > PINES_POR_MODULO) {

      enviarBT("ERR:RANGO");
      return;
    }

    int idx = mod - 1;
    Modulo &m = modulos[idx];

    // Comprueba que el módulo seleccionado sea de salidas digitales, sino se anula.
    if (m.tipo != TIPO_DO) {

      enviarBT("ERR:MODULO_" + String(mod) + "_NO_ES_DO");
      return;
    }

    uint8_t nueva = m.mascara;

    if (val) {

      nueva |= (1 << (pin - 1));

    } else {

      nueva &= ~(1 << (pin - 1));
    }

    // Inicia una transmisión I2C hacia el módulo seleccionado.
    Wire.beginTransmission((uint8_t)(ID_I2C + idx));
    Wire.write(nueva);                                        // Envía la orden al esclavo DO
    uint8_t res = Wire.endTransmission();

    // Si la transmisión se realizó correctamente, se actualiza en la app:
    if (res == 0) {

      m.mascara = nueva;
      enviarPin(idx, pin, String(val ? 1 : 0));

    } else {

      enviarBT("ERR:I2C_MODULO_" + String(mod));
    }

    return;
  }
}

// Su nombre lo dice, muestra el logo
void mostrarLogo() {

  display.drawBitmap(
    0, 0,
    logoDragon,
    SCREEN_WIDTH,
    SCREEN_HEIGHT,
    SH110X_WHITE
  );

  display.display();
}


// Centra el texto del OLED
void imprimirCentrado(const String &texto, int y) {

  int16_t x1, y1;
  uint16_t w, h;

  display.getTextBounds(texto, 0, y, &x1, &y1, &w, &h);
  display.setCursor((SCREEN_WIDTH - w) / 2, y);
  display.print(texto);
}


// Hace que el OLED imprima todos los datos
void dibujarPantalla() {

  if (!oledOk) return;
  display.clearDisplay();
  display.setRotation(2);             // Mantiene la pantalla girada 180 grados (nuestro OLED se colocó al reves)
  display.setTextSize(1);
  display.setTextColor(SH110X_WHITE); // Letra color blanco


  const int yInicio = 8;
  String titulo = "P.A.T.O: ";                                      // Crea el título de la pantalla.
  titulo += SerialBT.hasClient() ? "conectado" : "esperando";       // Comprueba si hay un dispositivo conectado por Bluetooth.
  imprimirCentrado(titulo, yInicio);                                // Imprime el título centrado.


  // Muestra la información de los 4 módulos desmontables
  for (int i = 0; i < NUM_MODULOS; i++) {

    // Si no hay módulo conectado, muestra "---".
    // Si existe un módulo, muestra DI, DO o AI.
    String tipo =
      (modulos[i].tipo == TIPO_NINGUNO)
      ? "---"
      : nombreTipo(modulos[i].tipo);

    while (tipo.length() < 3) tipo += " ";

    String linea =
      "M" + String(i + 1) +
      " 0x0" + String(ID_I2C + i, HEX) +
      ": " + tipo;

    linea.toUpperCase();
    linea.replace("0X", "0x");
    imprimirCentrado(linea, yInicio + 16 + i * 8);
  }
  display.display();
}
