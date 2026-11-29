//  Código para el esclavo DI (4 entradas digitales) del ATmega328P en Microchip Studio (C, avr-gcc).
//
//  Los puertos de la app corresponden a los siguientes pines del ATmega328P:
//    Puerto 1 -> PD2  (pin físico 4)
//    Puerto 2 -> PD4  (pin físico 6)
//    Puerto 3 -> PD7  (pin físico 13)
//    Puerto 4 -> PB0  (pin físico 14)
//
//  Cada entrada pasa por un optoacoplador PC817 con pull-up de 10K a VCC:
//  cuando la entrada está ACTIVA, el transistor del opto conduce y el pin
//  del ATmega lee 0 (nivel bajo). Por eso la lectura se invierte.
//
//  Su ID para I2C en este caso es Modulo 1, pero se puede cambiar.
//  0x08 = Módulo 1, 0x09 = Módulo 2, 0x0A = Módulo 3, 0x0B = Módulo 4


#define F_CPU 8000000UL   // 16000000UL si usa el cristal de 16MHz

// Se importan las librerías

#include <avr/io.h>           // Registros y pines del ATmega328P (PORTx, DDRx, PINx, TWI)
#include <avr/interrupt.h>    // Manejo de interrupciones (sei, ISR)
#include <util/delay.h>       // Retardos (_delay_ms)
#include <stdint.h>           // Tipos de datos de tamaño fijo (uint8_t)

#define SLAVE_ADDRESS   0x08  // Dirección I2C de esta placa (cambiar según el slot)
#define TIPO_MODULO     'D'   // Letra con la que el módulo se identifica ante el maestro (Digital en este caso)
#define LARGO_TRAMA       10    // Largo de la trama

// Define cómo se interpreta el nivel del pin:
// 1 = la entrada se considera activa cuando el pin lee 0 (opto + pull-up)

#define DI_ACTIVO_EN_BAJO 1

// Estado de las 4 entradas
static volatile uint8_t maskEntradas = 0;   // bit0..bit3 = puerto 1..4
static volatile uint8_t txIndex = 0;
static uint8_t byteTrama(uint8_t i){

  uint8_t m = maskEntradas;     // Copia el estado actual de las entradas.

  if (i == 0) return TIPO_MODULO;                    // Byte 0: tipo de módulo ('D').
  if (i == 1) return m;                              // Byte 1: máscara de las 4 entradas.
  if (i == 9) return (uint8_t)(TIPO_MODULO ^ m);     // Byte 9: checksum (los bytes 2 a 8 valen 0, por eso no cambian el XOR).

  return 0x00;                                       // Bytes 2 a 8: siempre 0.
}

// Lee los 4 pines y los convierte en una máscara (cada bit vale 1 si la entrada está activa)
static uint8_t leerEntradas(void){

  uint8_t m = 0;

  // Comprueba el nivel de cada pin y, si está en alto, enciende su bit en la máscara.
  if (PIND & (1 << PD2)) m |= (1 << 0);   // Puerto 1
  if (PIND & (1 << PD4)) m |= (1 << 1);   // Puerto 2
  if (PIND & (1 << PD7)) m |= (1 << 2);   // Puerto 3
  if (PINB & (1 << PB0)) m |= (1 << 3);   // Puerto 4

  // Con el opto, una entrada activa lee 0, así que se invierte la máscara y se dejan solo los 4 bits que se usan.
#if DI_ACTIVO_EN_BAJO
    m = (~m) & 0x0F;
#endif

    return m;
}


// Configura el módulo TWI (I2C) del ATmega328P como esclavo
static void TWI_Slave_Init(uint8_t address){
  TWAR = (address << 1); 
  TWCR = (1 << TWEN) | (1 << TWEA) | (1 << TWINT) | (1 << TWIE);
}


// Interrupción del I2C: se ejecuta cada vez que ocurre un evento en el bus de datos.
ISR(TWI_vect){

  switch (TWSR & 0xF8){

    // El maestro quiere escribir. Como este módulo solo tiene entradas, todo lo que llegue se ignora.
    case 0x60:  // SLA+W recibido
    case 0x70:  // Llamada general (no se habilita en TWAR, se deja por si acaso)
    case 0x80:  // Dato recibido (se ignora)
    case 0x90:
      break;

    // El maestro quiere leer: se prepara el primer byte de la trama.
    case 0xA8:  // SLA+R recibido: primer byte
    case 0xB0:
      txIndex = 0;
      TWDR = byteTrama(txIndex++);
      break;

    // El maestro recibió el byte anterior y pide otro: se carga el siguiente, si ya se enviaron los 10 bytes, se manda 0xFF.
    case 0xB8: 
      TWDR = (txIndex < LARGO_TRAMA) ? byteTrama(txIndex) : 0xFF;
      txIndex++;
      break;

    // La lectura terminó (último byte enviado o STOP): no hay nada que hacer.
    case 0xC0:
    case 0xC8:
    case 0xA0:
    default:
      break;
  }

  // Deja el TWI listo para el siguiente evento: mantiene activo el TWI, la interrupción y el ACK, y limpia la bandera TWINT (escribiendo 1) para que el hardware continúe.
  TWCR = (1 << TWEN) | (1 << TWIE) | (1 << TWINT) | (1 << TWEA);
}


int main(void){

  // Configura los 4 pines como entradas
  DDRD  &= ~((1 << PD2) | (1 << PD4) | (1 << PD7));     // Puertos 1, 2 y 3 como entrada.
  PORTD |=  ((1 << PD2) | (1 << PD4) | (1 << PD7));     // Activa su pull-up interno.
  DDRB  &= ~(1 << PB0);                                 // Puerto 4 como entrada.
  PORTB |=  (1 << PB0);                                 // Activa su pull-up interno.

  maskEntradas = leerEntradas();        // Lee el estado inicial para que la primera trama ya sea válida.

  TWI_Slave_Init(SLAVE_ADDRESS);        // Inicia el I2C como esclavo con su dirección.
  sei();                                // Habilita las interrupciones globales.

  while (1){

    // Antirrebote simple: se leen las entradas dos veces con 2 ms de diferencia.
    uint8_t a = leerEntradas();
    _delay_ms(2);
    uint8_t b = leerEntradas();

    // Solo si las dos lecturas son iguales se actualiza la máscara que se envía al maestro.
    if (a == b)
    {
      maskEntradas = a;
    }
  }

  return 0;
}
