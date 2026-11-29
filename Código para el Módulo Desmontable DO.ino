//  Código para el esclavo DO (4 salidas digitales) del ATmega328P hecho en Microchip Studio (C, avr-gcc).
//
//  Los puertos de la app corresponden a los siguientes pines del ATmega328P
//    Puerto 1 -> PD3  (pin físico 5)
//    Puerto 2 -> PD5  (pin físico 11) 
//    Puerto 3 -> PD6  (pin físico 12)  
//    Puerto 4 -> PB1  (pin físico 15) 
//
//  Cada pin maneja la compuerta de un MOSFET (resistencia de 220) y un LED indicador (resistencia de 330). Nivel alto = salida activada.
//
//  En este caso el ID de I2C está en Modulo 1, pero se debe cambiar para no hacer conflicto con otros modulos programados al mismo slot
//  0x08 = Módulo 1, 0x09 = Módulo 2, 0x0A = Módulo 3, 0x0B = Módulo 4

#define F_CPU 8000000UL   // 16000000UL si usa el cristal de 16MHz

// Se importan las librerías

#include <avr/io.h>           // Registros y pines del ATmega328P (PORTx, DDRx, PINx, TWI)
#include <avr/interrupt.h>    // Manejo de interrupciones (sei, ISR)
#include <stdint.h>           // Tipos de datos de tamaño fijo (uint8_t)

#define SLAVE_ADDRESS   0x08  // Dirección I2C de esta placa
#define TIPO_MODULO     'O'   // Letra con la que el módulo se identifica ante el maestro
#define FRAME_LEN       10    // Largo de la trama

// Estado actual de las 4 salidas. Es volatile porque se modifica dentro de la interrupción del I2C y se lee desde otras partes del programa.

static volatile uint8_t maskSalidas = 0;    // bit0..bit3 = puerto 1..4
static volatile uint8_t txIndex = 0;
static volatile uint8_t rxCount = 0;

// Enciende o apaga los pines físicos según la máscara recibida
static void aplicarSalidas(uint8_t m){

  m &= 0x0F;

  // Para cada puerto, si su bit vale 1 el pin se pone en alto, y si vale 0 se pone en bajo.
  if (m & (1 << 0)) PORTD |=  (1 << PD3); else PORTD &= ~(1 << PD3);  // Puerto 1
  if (m & (1 << 1)) PORTD |=  (1 << PD5); else PORTD &= ~(1 << PD5);  // Puerto 2
  if (m & (1 << 2)) PORTD |=  (1 << PD6); else PORTD &= ~(1 << PD6);  // Puerto 3
  if (m & (1 << 3)) PORTB |=  (1 << PB1); else PORTB &= ~(1 << PB1);  // Puerto 4

  maskSalidas = m;
}

// Devuelve el byte número i de la trama que se envía al maestro
static uint8_t byteTrama(uint8_t i){

  uint8_t m = maskSalidas; 

  if (i == 0) return TIPO_MODULO;                    // Byte 0: tipo de módulo ('O').
  if (i == 1) return m;                              // Byte 1: máscara de las 4 salidas.
  if (i == 9) return (uint8_t)(TIPO_MODULO ^ m);     // Byte 9: checksum (los bytes 2 a 8 valen 0, por eso no cambian el XOR).

  return 0x00;                                       // Bytes 2 a 8: siempre 0.
}

// Configura el módulo TWI (I2C) del ATmega328P como esclavo
static void TWI_Slave_Init(uint8_t address){

  TWAR = (address << 1);      // Guarda la dirección del esclavo (va desplazada un bit a la izquierda).

  // Activa el TWI (TWEN), el envío de ACK (TWEA), limpia la bandera (TWINT) y habilita la interrupción (TWIE).
  TWCR = (1 << TWEN) | (1 << TWEA) | (1 << TWINT) | (1 << TWIE);
}


// Interrupción del I2C: se ejecuta cada vez que ocurre un evento en el bus.
ISR(TWI_vect){

  switch (TWSR & 0xF8)  {

    case 0x60:  // SLA+W recibido
    case 0x70:
      rxCount = 0;
      break;

    // Llegó un dato del maestro. Solo el primer byte es válido (la máscara de salidas), y se aplica de inmediato a los pines.
    case 0x80:  // Dato recibido (ACK devuelto)
    case 0x90:

      if (rxCount == 0)
      {
        aplicarSalidas(TWDR);
      }

      rxCount++;
      break;

    // El maestro quiere leer: se prepara el primer byte de la trama.
    case 0xA8:  // SLA+R recibido: primer byte
    case 0xB0:
      txIndex = 0;
      TWDR = byteTrama(txIndex++);
      break;

    // El maestro recibió el byte anterior y pide otro: se carga el siguiente.
    case 0xB8: 
      TWDR = (txIndex < FRAME_LEN) ? byteTrama(txIndex) : 0xFF;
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

  // Configura los 4 pines como salidas.
  DDRD |= (1 << PD3) | (1 << PD5) | (1 << PD6);     // Puertos 1, 2 y 3
  DDRB |= (1 << PB1);                               // Puerto 4

  aplicarSalidas(0x00);                 // Todas las salidas apagadas al iniciar.

  TWI_Slave_Init(SLAVE_ADDRESS);        // Inicia el I2C como esclavo con su dirección.
  sei();                                // Habilita las interrupciones globales.

  while (1)
  {
      // No hace nada aquí: todo se atiende por interrupción. Divertido ver un while vacío no?
  }
  return 0;
}
