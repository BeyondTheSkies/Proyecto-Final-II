//  Código para el esclavo AI (4 entradas analógicas) del ATmega328P hecho en Microchip Studio (C, avr-gcc).
//
//  Los puertos de la app corresponden a los siguientes pines del ATmega328P:
//    Puerto 1 -> PC0 / ADC0  (pin físico 23)
//    Puerto 2 -> PC1 / ADC1  (pin físico 24)
//    Puerto 3 -> PC2 / ADC2  (pin físico 25)
//    Puerto 4 -> PC3 / ADC3  (pin físico 26)
//
//  Cada entrada se lee con el ADC de 10 bits (valores de 0 a 1023) usando AVCC como referencia.
//  El módulo no convierte a voltios: solo manda el valor crudo y el ESP32 se encarga de la conversión.
//
//  Su ID para I2C en este caso es Modulo 3, pero se puede cambiar para no hacer conflicto con otros modulos programados al mismo slot.
//  0x08 = Módulo 1, 0x09 = Módulo 2, 0x0A = Módulo 3, 0x0B = Módulo 4
//
//  La trama que se envía al maestro (ESP32) es de 10 bytes:
//    Byte 0     -> 'A' (tipo de módulo)
//    Byte 1 y 2 -> Puerto 1 (ADC0): LSB, MSB
//    Byte 3 y 4 -> Puerto 2 (ADC1): LSB, MSB
//    Byte 5 y 6 -> Puerto 3 (ADC2): LSB, MSB
//    Byte 7 y 8 -> Puerto 4 (ADC3): LSB, MSB
//    Byte 9     -> Checksum (XOR de los bytes 0 a 8)

#ifndef F_CPU
#define F_CPU 16000000UL   // 8000000UL si no se usa el cristal de 16MHz
#endif

// Se importan las librerías

#include <avr/io.h>           // Registros y pines del ATmega328P (PORTx, DDRx, ADC, TWI)
#include <avr/interrupt.h>    // Manejo de interrupciones (sei, ISR)
#include <util/atomic.h>      // Bloques atómicos (ATOMIC_BLOCK) para proteger variables de 16 bits
#include <util/delay.h>       // Retardos (_delay_ms, _delay_us)
#include <stdint.h>           // Tipos de datos de tamaño fijo (uint8_t, uint16_t)

#define SLAVE_ADDRESS   0x0A  // Dirección I2C de esta placa (cambiar según el slot)
#define LARGO_TRAMA       10    // Largo de la trama
#define NUM_CANALES     4     // Cantidad de entradas analógicas del módulo
#define VREF_AI         5.0f  // Voltaje de referencia del ADC (no se usa aquí, la conversión a voltios la hace el ESP32)

// El ADC necesita un reloj entre 50 kHz y 200 kHz para ser preciso, por eso el prescaler cambia según la frecuencia del ATmega.
// Si se usa otra frecuencia distinta a estas tres, el compilador avisa con un error.

#if F_CPU == 16000000UL
#define ADC_PRESCALER ((1 << ADPS2) | (1 << ADPS1) | (1 << ADPS0))    // División entre 128
#elif F_CPU == 8000000UL
#define ADC_PRESCALER ((1 << ADPS2) | (1 << ADPS1))                   // División entre 64
#elif F_CPU == 1000000UL
#define ADC_PRESCALER ((1 << ADPS1) | (1 << ADPS0))                   // División entre 8
#else
#error "Configura el prescaler ADC para la frecuencia real del ATmega"
#endif

// Últimos valores leídos de cada puerto (0 a 1023). Es volatile y de 16 bits porque se escribe desde el programa principal y se lee desde la interrupción del I2C.
// valorADC[0] = Puerto 1 (PC0), [1] = Puerto 2 (PC1), [2] = Puerto 3 (PC2), [3] = Puerto 4 (PC3)

static volatile uint16_t valorADC[NUM_CANALES] = {0, 0, 0, 0};
static uint8_t tramaTX[LARGO_TRAMA];
static uint8_t txIndex = 0;     

// Configura el ADC del ATmega328P y los pines de entrada
static void ADC_Init(void){
	// Pone PC0 a PC3 como entradas y les quita el pull-up interno, para no alterar la señal de los potenciómetros.
	DDRC  &= ~((1 << PC0) | (1 << PC1) | (1 << PC2) | (1 << PC3));
	PORTC &= ~((1 << PC0) | (1 << PC1) | (1 << PC2) | (1 << PC3));
	DIDR0 |= (1 << ADC0D) | (1 << ADC1D) | (1 << ADC2D) | (1 << ADC3D);   // Desactiva la parte digital de los pines ADC0 a ADC3, así se reduce el ruido y el consumo.
	ADMUX  = (1 << REFS0);                                                // Referencia en AVCC (REFS0), resultado ajustado a la derecha y canal inicial ADC0.
	ADCSRA = (1 << ADEN) | ADC_PRESCALER;                                 // Activa el ADC (ADEN) con el prescaler elegido arriba.
	_delay_ms(2);                                                         // Espera inicial para que el ADC se estabilice.
}

// Lee un canal del ADC (0 a 3) y devuelve su valor de 10 bits
static uint16_t ADC_Leer(uint8_t canal){
	
	ADMUX = (1 << REFS0) | (canal & 0x0F);
	_delay_us(10);

	// La primera conversión después de cambiar de canal se descarta, para evitar que se mezcle la lectura del canal anterior
	ADCSRA |= (1 << ADSC);
	while (ADCSRA & (1 << ADSC)) { }

	// Segunda conversión: esta sí es la lectura válida.
	ADCSRA |= (1 << ADSC);
	while (ADCSRA & (1 << ADSC)) {
		// Mientras espera, las interrupciones del I2C siguen funcionando
	}
	return ADC;
}

// Arma la trama de 10 bytes con los valores más recientes
static void prepararTrama(void){
	uint16_t lectura[NUM_CANALES];

	for (uint8_t c = 0; c < NUM_CANALES; c++) {
		lectura[c] = valorADC[c];
	}

	// Limpia la trama antes de llenarla.
	for (uint8_t i = 0; i < LARGO_TRAMA; i++) {
		tramaTX[i] = 0;
	}

	tramaTX[0] = 'A';     // Byte 0: tipo de módulo ('A') osea AI porque no hay AO por ahora

	// Bytes 1 a 8: cada valor de 10 bits se divide en dos bytes (primero el menos significativo y luego el más significativo).
	for (uint8_t c = 0; c < NUM_CANALES; c++) {
		tramaTX[1 + 2 * c] = (uint8_t)(lectura[c] & 0xFF);    // LSB
		tramaTX[2 + 2 * c] = (uint8_t)(lectura[c] >> 8);      // MSB
	}

	// Byte 9: checksum, el XOR de los bytes 0 a 8.
	uint8_t checksum = 0;

	for (uint8_t i = 0; i < LARGO_TRAMA - 1; i++) {
		checksum ^= tramaTX[i];
	}

	tramaTX[9] = checksum;
}


// Configura el módulo TWI (I2C) del ATmega328P como esclavo
static void TWI_Init(uint8_t direccion){
	// Pone SDA (PC4) y SCL (PC5) como entradas sin pull-up interno, porque el bus ya trae sus pull-ups externos.
	DDRC  &= ~((1 << PC4) | (1 << PC5));
	PORTC &= ~((1 << PC4) | (1 << PC5));

	TWAR = (direccion << 1);      // Guarda la dirección del esclavo (va desplazada un bit a la izquierda).

	// Activa el TWI (TWEN), el envío de ACK (TWEA), limpia la bandera (TWINT) y habilita la interrupción (TWIE).
	TWCR = (1 << TWEN) | (1 << TWEA)
	     | (1 << TWINT) | (1 << TWIE);
}


// Interrupción del I2C: se ejecuta cada vez que ocurre un evento en el bus de datos.
ISR(TWI_vect){
	switch (TWSR & 0xF8){
		// El maestro quiere leer: se arma la trama con los valores actuales y se prepara el primer byte.
		case 0xA8:  // SLA+R recibido: primer byte
		case 0xB0:
		prepararTrama();
		txIndex = 0;
		TWDR = tramaTX[txIndex++];
		break;

		// El maestro recibió el byte anterior y pide otro: se carga el siguiente, si ya se enviaron los 10 bytes, se manda 0xFF.
		case 0xB8:  // Byte transmitido, el maestro devolvió ACK
		if (txIndex < LARGO_TRAMA) {
			TWDR = tramaTX[txIndex++];
		} else {
			TWDR = 0xFF;
		}
		break;

		// El maestro quiere escribir. Como este módulo solo tiene entradas, todo lo que llegue se ignora.
		case 0x80:  // Dato recibido (se ignora)
		case 0x90:
		(void)TWDR;
		break;

		// Error de bus: se libera el bus con la condición STOP para que el TWI se recupere solo.
		case 0x00:
		TWCR = (1 << TWEN) | (1 << TWIE)
		     | (1 << TWINT) | (1 << TWEA)
		     | (1 << TWSTO);
		return;

		// Eventos que no requieren ninguna acción.
		case 0x60:  // SLA+W recibido
		case 0x70:
		case 0xA0:  // STOP o START repetido
		case 0xC0:  // El maestro devolvió NACK: terminó la lectura
		case 0xC8:
		default:
		break;
	}

	// Deja el TWI listo para el siguiente evento: mantiene activo el TWI, la interrupción y el ACK, y limpia la bandera TWINT (escribiendo 1) para que el hardware continúe.
	TWCR = (1 << TWEN) | (1 << TWIE)
	     | (1 << TWINT) | (1 << TWEA);
}


int main(void){
	ADC_Init();       // Configura el ADC y los pines de entrada.

	// Lee los 4 puertos una vez para que la primera trama ya tenga valores válidos
	for (uint8_t c = 0; c < NUM_CANALES; c++) {
		valorADC[c] = ADC_Leer(c);
	}

	TWI_Init(SLAVE_ADDRESS);      // Inicia el I2C como esclavo con su dirección.
	sei();                        // Habilita las interrupciones globales.

	while (1)	{
		// Recorre los 4 puertos y actualiza el valor de cada uno.
		for (uint8_t c = 0; c < NUM_CANALES; c++) {

			// Promedio de 16 lecturas para suavizar las variaciones y el ruido.
			uint32_t suma = 0;

			for (uint8_t i = 0; i < 16; i++) {
				suma += ADC_Leer(c);
			}

			uint16_t promedio = (uint16_t)((suma + 8) / 16);    // Se suma 8 para que la división redondee en lugar de truncar.

			// El ATmega es de 8 bits, así que escribir un valor de 16 bits toma dos instrucciones. Se bloquean las interrupciones para que el I2C no lea el valor a medias.
			ATOMIC_BLOCK(ATOMIC_RESTORESTATE) {
				valorADC[c] = promedio;
			}
		}

		_delay_ms(5);  
	}
}
