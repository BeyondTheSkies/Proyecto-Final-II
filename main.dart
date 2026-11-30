
// Se importan las librerias

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bluetooth_serial_plus/flutter_bluetooth_serial_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:vyuh_node_flow/vyuh_node_flow.dart';

import 'package:audioplayers/audioplayers.dart'
    show AudioPlayer, BytesSource, ReleaseMode;
import 'package:shared_preferences/shared_preferences.dart';

// Función principal: Primero demora en cargar datos (TODOS LOS DATOS GUARDADOS ANTES DE CERRAR LA APP) antes de abrir la interfaz.
void main() async {

  WidgetsFlutterBinding.ensureInitialized();            // Prepara el motor para correr Flutter
  await AjustesApp.instance.cargar();                   // Carga los datos de Ajeustes: Nombre y Volumen
  await PuertosConfig.instance.cargar();                // Carga los datos de Prueba de Pines: Puertos Desactivados
  await PersistenciaApp.instance.iniciar();             // Carga t0do lo demás: espacio de trabajo, programación y monitoreo síncrono

  EjecutorGlobal.instance.inicializar();                // Que el "Run" siga corriendo sin importar la pantalla en la que estes
  BuzzerManager.instance.inicializar();                 // Que el sonido del Buzzer se escuche sin importar la pantalla

  // Fuerza la pantalla a echada (horizontal)
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  // Arranca la aplicación mostrando el widget raíz AutomatizacionApp
  runApp(const AutomatizacionApp());
}


// Esta clase que guarda los datos de UNO de los 4 módulos desmontables conectados a la carcasa principal
class ModuloPin {

  final int numero;           // Número del módulo (1 a 4); no cambia una vez creado (final).
  bool conectado;             // Indica si está conectado
  String tipo;                // Indica el tipo de módulo: 'DI', 'DO', 'AI' o 'NONE' (sin módulo).
  int cantidadPines;          // Cantidad de pines o puertos que tiene el módulo (todos son 4, pero podría cambiar)
  List<double> valores;       // Lista con el valor actual de cada puerto del módulo.

  // Constructor
  ModuloPin({
    required this.numero,       // El número de módulo es obligatorio
    this.conectado = false,     // Por defecto desconectado
    this.tipo = 'NONE',         // Por defecto el tipo es 'NONE' (sin módulo).
    this.cantidadPines = 0,     // Por defecto tiene 0 pines.
    List<double>? valores,
  }) : valores = valores ?? []; // Inicializa 'valores' con la lista recibida o, si es null, con una lista vacía.

  // Un puerto deshabilitado no se puede manipular ni usar en otras pantallas.
  // Se habilita o deshabilita con el botón junto a "Pines" en la pantalla de Prueba de pines. Por defecto todos están habilitados.
  bool puertoHabilitado(int puerto) {

    // Consulta en PuertosConfig si el puerto está deshabilitado
    return !PuertosConfig.instance.estaDeshabilitado(
      numero,
      puerto,
    );
  }

  // Getter que convierte el código de tipo ('DI', 'DO', 'AI') en un texto imprimible
  String get tipoTexto {

    switch (tipo) {

    // Si el tipo es 'DI' es 'Entrada digital'.
      case 'DI':
        return 'Entrada digital';

    // Si el tipo es 'DO' es 'Salida digital'.
      case 'DO':
        return 'Salida digital';

    // Si el tipo es 'AI' es 'Entrada analógica'.
      case 'AI':
        return 'Entrada analógica';

    // Cualquier otro tipo (por ejemplo 'NONE') devuelve 'Sin módulo'.
      default:
        return 'Sin módulo';
    }
  }
}

// Esta clase es la configuración de puertos, por un lado se encarga de interacturar y msostrar lo que sucede con los puertos externos
// Por otro, guarda cuando le cambias el nombre a un puerto, así como cuando deshabilitas alguno
class PuertosConfig extends ChangeNotifier {

  // Constructor privado
  PuertosConfig._();

  static final PuertosConfig instance = PuertosConfig._();      // Única instancia de PuertosConfig que usa toda la app
  static const String _clave = 'puertos_deshabilitados';        // Aqui se guarda la lista de puertos deshabilitados.
  static const String _claveNombres = 'puertos_nombres';        // Aqui se guardan los nombres personalizados de los puertos.

  // Largo permitido para el nombre de un puerto.
  static const int nombreMinimo = 2;                            // Cantidad mínima de caracteres que debe tener el nombre de un puerto.
  static const int nombreMaximo = 12;                           // Cantidad máxima

  // Aquí se sobrescriben los nombres normales de los puertos por los personalizados o deshabilitados
  final Set<String> _deshabilitados = <String>{};
  final Map<String, String> _nombres = <String, String>{};

  // Esto construye los nombres por defecto
  String _clavePuerto(int modulo, int puerto) {
    return '$modulo|$puerto';
  }

  // Dice si un puerto está deshabilitado.
  bool estaDeshabilitado(int modulo, int puerto) {
    return _deshabilitados.contains(_clavePuerto(modulo, puerto));
  }

  // Dice si el puerto tiene un nombre personalizado.
  bool tieneNombre(int modulo, int puerto) {
    return _nombres.containsKey(_clavePuerto(modulo, puerto));
  }

  // Devuelve el nombre que se debe mostrar para un puerto, acorde a lo antes programado.
  String nombreDe(int modulo, int puerto) {
    return _nombres[_clavePuerto(modulo, puerto)] ?? 'Puerto $puerto';
  }

  // Devuelve un mensaje de error o null si el nombre es válido, comprueba el tamaño y si tiene caracteres prohibidos
  static String? validarNombre(String texto) {
    final largo = texto.trim().runes.length;

    if (largo < nombreMinimo) {
      return 'Ingrese al menos $nombreMinimo caracteres.';
    }

    if (largo > nombreMaximo) {
      return 'Máximo $nombreMaximo caracteres.';
    }

    return null;
  }

  // Función ue carga los datos guardados en el dispositivo.
  Future<void> cargar() async {

    // Intenta cargar los datos y evita que un error cierre la app.
    // Abre el almacenamiento local y carga los puertos deshabilitados y los nombres personalizados
    try {
      final prefs = await SharedPreferences.getInstance();
      final guardados = prefs.getStringList(_clave);

      if (guardados != null) {
        _deshabilitados
          ..clear()
          ..addAll(guardados);
      }
      final textoNombres = prefs.getString(_claveNombres);

      if (textoNombres != null && textoNombres.isNotEmpty) {

        final dynamic datos = jsonDecode(textoNombres);

        if (datos is Map) {

          _nombres.clear();

          datos.forEach((k, v) {
            if (k is String &&
                v is String &&
                validarNombre(v) == null) {
              _nombres[k] = v.trim();
            }
          });
        }
      }

    }
    catch (e) {
      print('ERROR AL CARGAR PUERTOS: $e');
    }

    notifyListeners();
  }

  // Habilita o deshabilita un puerto y guarda el cambio en el dispositivo.
  Future<void> establecer(int modulo, int puerto, bool habilitado) async {

    // Construye la clave del puerto ("modulo|puerto").
    final clave = _clavePuerto(modulo, puerto);

    // Si se quiere habilitar, quita el puerto de la lista de deshabilitados, caso contrario se agrega
    final cambio = habilitado
        ? _deshabilitados.remove(clave)
        : _deshabilitados.add(clave);

    // Si no hubo ningún cambio, no pasa nada
    if (!cambio) {
      return;
    }

    // Avisa a la interfaz del cambio, si lo hubo claro
    notifyListeners();

    // Intenta guardar el cambio en el dispositivo.
    try {

      // Abre el almacenamiento local.
      final prefs = await SharedPreferences.getInstance();

      // Guarda la lista de puertos deshabilitados
      await prefs.setStringList(_clave, _deshabilitados.toList(),
      );

    } catch (e) {

      print('ERROR AL GUARDAR PUERTOS DESHABILITADOS: $e');
    }
  }

  // Cambia el nombre de un puerto y lo guarda.
  Future<void> renombrar(int modulo, int puerto, String? nombre) async {

    // Construye la clave del puerto.
    final clave = _clavePuerto(modulo, puerto);

    // Limpia el nombre: quita espacios; si es null usa un texto vacío.
    final limpio = nombre?.trim() ?? '';

    // Si el nombre quedó vacío, vuelve al predeterminado.
    if (limpio.isEmpty) {
      if (_nombres.remove(clave) == null) {
        return;
      }

    } else {

      // Si el nombre no es válido o es igual al que ya está guardado, no pasa nada
      if (validarNombre(limpio) != null || _nombres[clave] == limpio) {
        return;
      }

      // Guarda (o reemplaza) el nombre para ese puerto.
      _nombres[clave] = limpio;
    }

    // Avisa a la interfaz del cambio.
    notifyListeners();

    // Intenta guardar el cambio en el dispositivo.
    try {

      // Abre el almacenamiento local.
      final prefs = await SharedPreferences.getInstance();

      // Guarda el mapa de nombres convertido a texto JSON.
      await prefs.setString(_claveNombres, jsonEncode(_nombres));

    } catch (e) {

      print('ERROR AL GUARDAR NOMBRES DE PUERTOS: $e');
    }
  }

  // RESTABLECE t0do a nada, volviendo al vacío
  Future<void> restablecer() async {

    // Borra todos los puertos deshabilitados.
    _deshabilitados.clear();
    // Borra todos los nombres personalizados.
    _nombres.clear();

    // Avisa a la interfaz del cambio.
    notifyListeners();

    // Intenta borrar también lo guardado en el dispositivo.
    try {

      // Abre el almacenamiento local.
      final prefs = await SharedPreferences.getInstance();

      // Borra del dispositivo la clave de los puertos deshabilitados.
      await prefs.remove(_clave);
      // Borra del dispositivo la clave de los nombres.
      await prefs.remove(_claveNombres);

    } catch (e) {

      print('ERROR AL RESTABLECER PUERTOS: $e');
    }
  }
}


// Enumeración con los tipos de pin que puede tener un componente.
enum PinType {digitalInput, digitalOutput, analogInput, analogOutput, }

// Modelo que describe un pin de un componente.
class PinModel {

  final String id;            // Identificador único del pin
  final String label;         // Texto que se muestra para el pin
  final PinType type;         // Tipo de pin (entrada/salida, digital/analógico)
  final int maxConnections;   // Cantidad máxima de conexiones que puede tener este pin
  final Set<PinType> conexionesPermitidas;      // Tipos de pin que pueden conectarse a esta entrada

  // Constructor
  const PinModel({
    required this.id,
    required this.label,
    required this.type,
    this.maxConnections = 1,
    this.conexionesPermitidas = const {},
  });

  // Convierte el tipo del pin a texto
  // Si es entrada digital devuelve 'Entrada digital', igual para los demás
  String get tipoTexto {
    switch (type) {
      case PinType.digitalInput:
        return 'Entrada digital';

      case PinType.digitalOutput:
        return 'Salida digital';

      case PinType.analogInput:
        return 'Entrada analógica';

      case PinType.analogOutput:
        return 'Salida analógica';
    }
  }
}


// Sensor de Presión - Festo 572745
// Convirte voltaje a bares, por defecto con esta fórmula: bar = 1.5 * voltaje + 0
const String kIdSensorPresion = 'festo_572745';

// Parámetros por defecto: A = 1.5 y B = 0
const double kCalibAFabrica = 1.5;
const double kCalibBFabrica = 0.0;

// Aplicación de la fórmula
double presionEnBares(double voltaje) {
  return kCalibAFabrica * voltaje + kCalibBFabrica;
}


// Mapa de registro con todos los componentes disponibles en la app. La clave es el código Festo del componente y el valor es su ComponentModel con sus datos.
// Los Links son inútiles porque los reemplaze por otro bloque de identificación más tarde
final Map<String, ComponentModel> componentRegistry = {

  // ACTUADORES

  // Cilindro neumático de simple efecto
  'FESTO_152887': ComponentModel(
    id: 'festo_152887', // Se utiliza el código FESTO
    name: 'Cilindro neumático de simple efecto',
    category: 'Actuadores',

    qrUrl: 'https://mi-app.com/qr/festo_152887',
    manufacturerUrl: 'https://www.festo.com/',

    // Descripción del componente (texto en varias líneas que se concatena).
    description: 'Cilindro neumático de simple efecto Festo, ''referencia 152887.',

    // Lista de pines de ENTRADA del componente
    inputs: const [
      // Define el pin «DI 1» (entrada digital).
      PinModel(
        // Identificador único del pin dentro del componente.
        id: 'di_1',
        // Texto que se muestra junto al pin.
        label: 'DI 1',
        // Tipo del pin: entrada digital.
        type: PinType.digitalInput,
        // Cantidad máxima de conexiones (cables) que admite este pin.
        maxConnections: 1,
        // Tipos de pin que se pueden conectar a esta entrada.
        conexionesPermitidas: {
          // Solo se permite conectar una salida digital.
          PinType.digitalOutput,
        },
      ),
    ],

    // Este componente no tiene pines de salida (lista vacía).
    outputs: const [],

    // Ruta de la imagen del componente en reposo / apagado.
    imageAsset:
    'assets/components/actuators/festo_152887.png',

    // Ruta de la imagen del componente encendido / activo.
    imageOnAsset:
    'assets/components/actuators/festo_152887_on.png',
  ),


  // Registra el componente «Cilindro neumático de doble efecto» con la clave
  // 'FESTO_152888'.
  'FESTO_152888': ComponentModel(
    // Identificador único del componente (en minúsculas, igual al código FESTO
    // si lo tiene).
    id: 'festo_152888',
    // Nombre del componente que se muestra al usuario.
    name: 'Cilindro neumático de doble efecto',
    // Categoría del componente (Actuadores): sirve para agruparlo en la lista
    // de componentes.
    category: 'Actuadores',

    // Enlace (URL) que identifica el código QR de este componente.
    qrUrl: 'https://mi-app.com/qr/festo_152888',

    // Enlace a la página web del fabricante (Festo).
    manufacturerUrl:
    'https://www.festo.com/',

    // Descripción del componente (texto en varias líneas que se concatena).
    description:
    'Cilindro neumático de doble efecto Festo, ''referencia 152888.',

    // Lista de pines de ENTRADA del componente (lo que recibe).
    inputs: const [
      // Define el pin «DI 1» (entrada digital).
      PinModel(
        // Identificador único del pin dentro del componente.
        id: 'di_1',
        // Texto que se muestra junto al pin.
        label: 'DI 1',
        // Tipo del pin: entrada digital.
        type: PinType.digitalInput,
        // Cantidad máxima de conexiones (cables) que admite este pin.
        maxConnections: 1,
        // Tipos de pin que se pueden conectar a esta entrada.
        conexionesPermitidas: {
          // Solo se permite conectar una salida digital.
          PinType.digitalOutput,
        },
      ),

      // Define el pin «DI 2» (entrada digital).
      PinModel(
        // Identificador único del pin dentro del componente.
        id: 'di_2',
        // Texto que se muestra junto al pin.
        label: 'DI 2',
        // Tipo del pin: entrada digital.
        type: PinType.digitalInput,
        // Cantidad máxima de conexiones (cables) que admite este pin.
        maxConnections: 1,
        // Tipos de pin que se pueden conectar a esta entrada.
        conexionesPermitidas: {
          // Solo se permite conectar una salida digital.
          PinType.digitalOutput,
        },
      ),
    ],

    // Este componente no tiene pines de salida (lista vacía).
    outputs: const [],

    // Ruta de la imagen del componente en reposo / apagado.
    imageAsset:
    'assets/components/actuators/festo_152888.png',

    // Ruta de la imagen del componente encendido / activo.
    imageOnAsset:
    'assets/components/actuators/festo_152888_on.png',
  ),


  // SENSORES

  // Registra el componente «Sensor de final de carrera mecánico» con la clave
  // 'FESTO_183322'.
  'FESTO_183322': ComponentModel(
    // Identificador único del componente (en minúsculas, igual al código FESTO
    // si lo tiene).
    id: 'festo_183322',
    // Nombre del componente que se muestra al usuario.
    name: 'Sensor de final de carrera mecánico',
    // Categoría del componente (Sensores): sirve para agruparlo en la lista de
    // componentes.
    category: 'Sensores',

    // Enlace (URL) que identifica el código QR de este componente.
    qrUrl: 'https://mi-app.com/qr/festo_183322',

    // Enlace a la página web del fabricante (Festo).
    manufacturerUrl:
    'https://www.festo.com/',

    // Descripción del componente (texto en varias líneas que se concatena).
    description:
    'Final de carrera mecánico Festo, '
        'referencia 183322.',

    // Este componente no tiene pines de entrada (lista vacía).
    inputs: const [],

    // Lista de pines de SALIDA del componente (lo que entrega).
    outputs: const [
      // Define el pin «DO 1» (salida digital).
      PinModel(
        // Identificador único del pin dentro del componente.
        id: 'do_1',
        // Texto que se muestra junto al pin.
        label: 'DO 1',
        // Tipo del pin: salida digital.
        type: PinType.digitalOutput,
        // Cantidad máxima de conexiones (cables) que admite este pin.
        maxConnections: 1,
      ),
    ],

    // Ruta de la imagen del componente en reposo / apagado.
    imageAsset:
    'assets/components/sensors/festo_183322.png',

    // Ruta de la imagen del componente encendido / activo.
    imageOnAsset:
    'assets/components/sensors/festo_183322_on.png',
  ),


  // Registra el componente «Sensor de proximidad inductivo M12» con la clave
  // 'FESTO_548643'.
  'FESTO_548643': ComponentModel(
    // Identificador único del componente (en minúsculas, igual al código FESTO
    // si lo tiene).
    id: 'festo_548643',
    // Nombre del componente que se muestra al usuario.
    name: 'Sensor de proximidad inductivo M12',
    // Categoría del componente (Sensores): sirve para agruparlo en la lista de
    // componentes.
    category: 'Sensores',

    // Enlace (URL) que identifica el código QR de este componente.
    qrUrl: 'https://mi-app.com/qr/festo_548643',

    // Enlace a la página web del fabricante (Festo).
    manufacturerUrl:
    'https://www.festo.com/',

    // Descripción del componente (texto en varias líneas que se concatena).
    description:
    'Sensor de proximidad inductivo M12 Festo, '
        'referencia 548643.',

    // Este componente no tiene pines de entrada (lista vacía).
    inputs: const [],

    // Lista de pines de SALIDA del componente (lo que entrega).
    outputs: const [
      // Define el pin «DO 1» (salida digital).
      PinModel(
        // Identificador único del pin dentro del componente.
        id: 'do_1',
        // Texto que se muestra junto al pin.
        label: 'DO 1',
        // Tipo del pin: salida digital.
        type: PinType.digitalOutput,
        // Cantidad máxima de conexiones (cables) que admite este pin.
        maxConnections: 1,
      ),
    ],

    // Ruta de la imagen del componente en reposo / apagado.
    imageAsset:
    'assets/components/sensors/festo_548643.png',

    // Ruta de la imagen del componente encendido / activo.
    imageOnAsset:
    'assets/components/sensors/festo_548643_on.png',
  ),


  // Registra el componente «Sensor de proximidad inductivo M18» con la clave
  // 'FESTO_548645'.
  'FESTO_548645': ComponentModel(
    // Identificador único del componente (en minúsculas, igual al código FESTO
    // si lo tiene).
    id: 'festo_548645',
    // Nombre del componente que se muestra al usuario.
    name: 'Sensor de proximidad inductivo M18',
    // Categoría del componente (Sensores): sirve para agruparlo en la lista de
    // componentes.
    category: 'Sensores',

    // Enlace (URL) que identifica el código QR de este componente.
    qrUrl: 'https://mi-app.com/qr/festo_548645',

    // Enlace a la página web del fabricante (Festo).
    manufacturerUrl:
    'https://www.festo.com/',

    // Descripción del componente (texto en varias líneas que se concatena).
    description:
    'Sensor de proximidad inductivo M18 Festo, '
        'referencia 548645.',

    // Este componente no tiene pines de entrada (lista vacía).
    inputs: const [],

    // Lista de pines de SALIDA del componente (lo que entrega).
    outputs: const [
      // Define el pin «DO 1» (salida digital).
      PinModel(
        // Identificador único del pin dentro del componente.
        id: 'do_1',
        // Texto que se muestra junto al pin.
        label: 'DO 1',
        // Tipo del pin: salida digital.
        type: PinType.digitalOutput,
        // Cantidad máxima de conexiones (cables) que admite este pin.
        maxConnections: 1,
      ),
    ],

    // Ruta de la imagen del componente en reposo / apagado.
    imageAsset:
    'assets/components/sensors/festo_548645.png',

    // Ruta de la imagen del componente encendido / activo.
    imageOnAsset:
    'assets/components/sensors/festo_548645_on.png',
  ),


  // Registra el componente «Sensor de proximidad capacitivo M12» con la clave
  // 'FESTO_548651'.
  'FESTO_548651': ComponentModel(
    // Identificador único del componente (en minúsculas, igual al código FESTO
    // si lo tiene).
    id: 'festo_548651',
    // Nombre del componente que se muestra al usuario.
    name: 'Sensor de proximidad capacitivo M12',
    // Categoría del componente (Sensores): sirve para agruparlo en la lista de
    // componentes.
    category: 'Sensores',

    // Enlace (URL) que identifica el código QR de este componente.
    qrUrl: 'https://mi-app.com/qr/festo_548651',

    // Enlace a la página web del fabricante (Festo).
    manufacturerUrl:
    'https://www.festo.com/',

    // Descripción del componente (texto en varias líneas que se concatena).
    description:
    'Sensor de proximidad capacitivo M12 Festo, '
        'referencia 548651. Salida digital.',

    // Este componente no tiene pines de entrada (lista vacía).
    inputs: const [],

    // Lista de pines de SALIDA del componente (lo que entrega).
    outputs: const [
      // Define el pin «DO 1» (salida digital).
      PinModel(
        // Identificador único del pin dentro del componente.
        id: 'do_1',
        // Texto que se muestra junto al pin.
        label: 'DO 1',
        // Tipo del pin: salida digital.
        type: PinType.digitalOutput,
        // Cantidad máxima de conexiones (cables) que admite este pin.
        maxConnections: 1,
      ),
    ],

    // Ruta de la imagen del componente en reposo / apagado.
    imageAsset:
    'assets/components/sensors/festo_548651.png',

    // Ruta de la imagen del componente encendido / activo.
    imageOnAsset:
    'assets/components/sensors/festo_548651_on.png',
  ),


  // Registra el componente «Sensor de presión neumático» con la clave
  // 'FESTO_572745'.
  'FESTO_572745': ComponentModel(
    // Identificador único del componente (en minúsculas, igual al código FESTO
    // si lo tiene).
    id: 'festo_572745',
    // Nombre del componente que se muestra al usuario.
    name: 'Sensor de presión neumático',
    // Categoría del componente (Sensores): sirve para agruparlo en la lista de
    // componentes.
    category: 'Sensores',

    // Enlace (URL) que identifica el código QR de este componente.
    qrUrl: 'https://mi-app.com/qr/festo_572745',

    // Enlace a la página web del fabricante (Festo).
    manufacturerUrl:
    'https://www.festo.com/',

    // Descripción del componente (texto en varias líneas que se concatena).
    description:
    'Sensor de presión neumático Festo, referencia 572745. '
        'Salida analógica: se conecta a una entrada analógica (AI) '
        'y en Monitoreo síncrono se muestra la presión en bares.',

    // Este componente no tiene pines de entrada (lista vacía).
    inputs: const [],

    // Lista de pines de SALIDA del componente (lo que entrega).
    outputs: const [
      // Define el pin «AO 1» (salida analógica).
      PinModel(
        // Identificador único del pin dentro del componente.
        id: 'ao_1',
        // Texto que se muestra junto al pin.
        label: 'AO 1',
        // Tipo del pin: salida analógica.
        type: PinType.analogOutput,
        // Cantidad máxima de conexiones (cables) que admite este pin.
        maxConnections: 1,
      ),
    ],

    // Ruta de la imagen del componente en reposo / apagado.
    imageAsset:
    'assets/components/sensors/festo_572745.png',
  ),


  // OTROS

  // Registra el componente «Switch» con la clave 'SWITCH'.
  'SWITCH': ComponentModel(
    // Identificador único del componente.
    id: 'switch',
    // Nombre del componente que se muestra al usuario.
    name: 'Switch',
    // Categoría del componente (Otros): sirve para agruparlo en la lista de
    // componentes.
    category: 'Otros',

    // Enlace (URL) que identifica el código QR de este componente.
    qrUrl: 'https://mi-app.com/qr/switch',

    // Enlace al fabricante: vacío porque este componente no es de un
    // fabricante.
    manufacturerUrl: '',

    // Descripción del componente (texto en varias líneas que se concatena).
    description:
    'Switch digital para generar una señal ON/OFF.',

    // Este componente no tiene pines de entrada (lista vacía).
    inputs: const [],

    // Lista de pines de SALIDA del componente (lo que entrega).
    outputs: const [
      // Define el pin «DO 1» (salida digital).
      PinModel(
        // Identificador único del pin dentro del componente.
        id: 'do_1',
        // Texto que se muestra junto al pin.
        label: 'DO 1',
        // Tipo del pin: salida digital.
        type: PinType.digitalOutput,
        // Cantidad máxima de conexiones (cables) que admite este pin.
        maxConnections: 1,
      ),
    ],

    // Ruta de la imagen del componente en reposo / apagado.
    imageAsset:
    'assets/components/other/switch.png',

    // Ruta de la imagen del componente encendido / activo.
    imageOnAsset:
    'assets/components/other/switch_on.png',
  ),


  // Registra el componente «Botón» con la clave 'BUTTON'.
  'BUTTON': ComponentModel(
    // Identificador único del componente.
    id: 'button',
    // Nombre del componente que se muestra al usuario.
    name: 'Botón',
    // Categoría del componente (Otros): sirve para agruparlo en la lista de
    // componentes.
    category: 'Otros',

    // Enlace (URL) que identifica el código QR de este componente.
    qrUrl: 'https://mi-app.com/qr/button',

    // Enlace al fabricante: vacío porque este componente no es de un
    // fabricante.
    manufacturerUrl: '',

    // Descripción del componente (texto en varias líneas que se concatena).
    description:
    'Botón digital para generar una señal ON/OFF.',

    // Este componente no tiene pines de entrada (lista vacía).
    inputs: const [],

    // Lista de pines de SALIDA del componente (lo que entrega).
    outputs: const [
      // Define el pin «DO 1» (salida digital).
      PinModel(
        // Identificador único del pin dentro del componente.
        id: 'do_1',
        // Texto que se muestra junto al pin.
        label: 'DO 1',
        // Tipo del pin: salida digital.
        type: PinType.digitalOutput,
        // Cantidad máxima de conexiones (cables) que admite este pin.
        maxConnections: 1,
      ),
    ],

    // Ruta de la imagen del componente en reposo / apagado.
    imageAsset:
    'assets/components/other/button.png',

    // Ruta de la imagen del componente encendido / activo.
    imageOnAsset:
    'assets/components/other/button_on.png',
  ),


  // Registra el componente «LED» con la clave 'LED'.
  'LED': ComponentModel(
    // Identificador único del componente.
    id: 'led',
    // Nombre del componente que se muestra al usuario.
    name: 'LED',
    // Categoría del componente (Otros): sirve para agruparlo en la lista de
    // componentes.
    category: 'Otros',

    // Enlace (URL) que identifica el código QR de este componente.
    qrUrl: 'https://mi-app.com/qr/led',

    // Enlace al fabricante: vacío porque este componente no es de un
    // fabricante.
    manufacturerUrl: '',

    // Descripción del componente (texto en varias líneas que se concatena).
    description:
    'Indicador luminoso controlado mediante una salida digital.',

    // Lista de pines de ENTRADA del componente (lo que recibe).
    inputs: const [
      // Define el pin «DI 1» (entrada digital).
      PinModel(
        // Identificador único del pin dentro del componente.
        id: 'di_1',
        // Texto que se muestra junto al pin.
        label: 'DI 1',
        // Tipo del pin: entrada digital.
        type: PinType.digitalInput,
        // Cantidad máxima de conexiones (cables) que admite este pin.
        maxConnections: 1,
        // Tipos de pin que se pueden conectar a esta entrada.
        conexionesPermitidas: {
          // Solo se permite conectar una salida digital.
          PinType.digitalOutput,
        },
      ),
    ],

    // Este componente no tiene pines de salida (lista vacía).
    outputs: const [],

    // Ruta de la imagen del componente en reposo / apagado.
    imageAsset:
    'assets/components/other/led.png',
  ),


  // Registra el componente «Buzzer» con la clave 'BUZZER'.
  'BUZZER': ComponentModel(
    // Identificador único del componente.
    id: 'buzzer',
    // Nombre del componente que se muestra al usuario.
    name: 'Buzzer',
    // Categoría del componente (Otros): sirve para agruparlo en la lista de
    // componentes.
    category: 'Otros',

    // Enlace (URL) que identifica el código QR de este componente.
    qrUrl: 'https://mi-app.com/qr/buzzer',

    // Enlace al fabricante: vacío porque este componente no es de un
    // fabricante.
    manufacturerUrl: '',

    // Descripción del componente (texto en varias líneas que se concatena).
    description:
    'Zumbador controlado mediante una entrada digital. '
        'Cuando está en ON emite un sonido, que se puede '
        'cambiar en la información del componente.',

    // Lista de pines de ENTRADA del componente (lo que recibe).
    inputs: const [
      // Define el pin «DI 1» (entrada digital).
      PinModel(
        // Identificador único del pin dentro del componente.
        id: 'di_1',
        // Texto que se muestra junto al pin.
        label: 'DI 1',
        // Tipo del pin: entrada digital.
        type: PinType.digitalInput,
        // Cantidad máxima de conexiones (cables) que admite este pin.
        maxConnections: 1,
        // Tipos de pin que se pueden conectar a esta entrada.
        conexionesPermitidas: {
          // Solo se permite conectar una salida digital.
          PinType.digitalOutput,
        },
      ),
    ],

    // Este componente no tiene pines de salida (lista vacía).
    outputs: const [],

    // Ruta de la imagen del componente en reposo / apagado.
    imageAsset:
    'assets/components/other/buzzer.png',

    // Ruta de la imagen del componente encendido / activo.
    imageOnAsset:
    'assets/components/other/buzzer_on.png',
  ),
};


// COMPONENTE REGISTRADO

// Clase que describe un componente registrado (sus datos fijos: nombre,
// categoría, pines, imágenes, etc.).
class ComponentModel {

  // Identificador único del componente.
  final String id;
  // Nombre que se muestra al usuario.
  final String name;
  // Categoría (Actuadores, Sensores u Otros).
  final String category;

  // URL asociada al código QR del componente.
  final String qrUrl;
  // URL de la página del fabricante.
  final String manufacturerUrl;

  // Descripción del componente.
  final String description;

  // Pines de entrada del componente.
  final List<PinModel> inputs;
  // Pines de salida del componente.
  final List<PinModel> outputs;

  // Ruta de la imagen principal (reposo/apagado).
  final String imageAsset;
  // Ruta de la imagen encendido; es opcional (puede ser null si el componente
  // no tiene versión encendida).
  final String? imageOnAsset;

  // Constructor constante con parámetros con nombre.
  const ComponentModel({
    // El id es obligatorio.
    required this.id,
    // El nombre es obligatorio.
    required this.name,
    // La categoría es obligatoria.
    required this.category,
    // La URL del QR es obligatoria.
    required this.qrUrl,
    // La URL del fabricante es obligatoria (puede ser texto vacío).
    required this.manufacturerUrl,
    // La descripción es obligatoria.
    required this.description,
    // La lista de entradas es obligatoria (puede ir vacía).
    required this.inputs,
    // La lista de salidas es obligatoria (puede ir vacía).
    required this.outputs,
    // La imagen principal es obligatoria.
    required this.imageAsset,
    // La imagen de encendido es opcional.
    this.imageOnAsset,
  });
}


// COMPONENTE COLOCADO EN EL ÁREA DE TRABAJO

// Asignación de un pin del componente a un puerto de un módulo.
// CATÁLOGO DE COMPONENTES (datos del Excel "Data de los componentes")
//
// Es la información que se muestra al escanear un QR. Cada ficha
// tiene uno o varios códigos FESTO y uno o varios links (por
// ejemplo, el sensor óptico de barrera tiene emisor y receptor:
// dos QR, dos links, la misma información). El link del botón
// "Link para más información" es el del QR que se escaneó.
//
// estado:
//  - disponible : se puede añadir a Diseño y conexiones
//                 (idRegistro = clave en componentRegistry).
//  - noAnadible : válvulas; no están hechas para añadirse.
//  - noDisenado : componente que aún no se ha diseñado.

// Enumeración con los estados posibles de un componente del catálogo respecto
// al diseño.
enum EstadoDiseno {
  // Disponible: se puede añadir a Diseño y conexiones.
  disponible,
  // No añadible: no está hecho para añadirse (válvulas).
  noAnadible,
  // No diseñado: el componente aún no se ha diseñado.
  noDisenado,
}

// Clase que representa una ficha del catálogo con los datos de un componente
// (viene del Excel).
class FichaComponente {

  // Nombre del componente.
  final String nombre;
  // Tipo de dispositivo (Actuador, Sensor, Dispositivo de mando...).
  final String tipoDispositivo;
  // Tipo de señal (Digital, Analógico, etc.).
  final String tipoSenal;
  // Tipo de accionamiento (Eléctrico, Neumático, Manual...).
  final String accionamiento;

  // Códigos FESTO y links, en el mismo orden (codigos[i] <-> links[i]).
  // Lista de códigos FESTO del componente.
  final List<String> codigos;
  // Lista de links (uno por código, en el mismo orden).
  final List<String> links;

  // Estado de la ficha respecto al diseño (ver EstadoDiseno).
  final EstadoDiseno estado;

  // Clave del componente en componentRegistry (solo si es "disponible").
  // Clave del componente en componentRegistry; solo tiene valor cuando el
  // estado es "disponible".
  final String? idRegistro;

  // Constructor constante con parámetros con nombre.
  const FichaComponente({
    // El nombre es obligatorio.
    required this.nombre,
    // El tipo de dispositivo es obligatorio.
    required this.tipoDispositivo,
    // El tipo de señal es obligatorio.
    required this.tipoSenal,
    // El accionamiento es obligatorio.
    required this.accionamiento,
    // Los códigos son obligatorios.
    required this.codigos,
    // Los links son obligatorios.
    required this.links,
    // El estado es obligatorio.
    required this.estado,
    // La clave del registro es opcional.
    this.idRegistro,
  });

  // Getter que devuelve los códigos como un solo texto separado por " / " (o
  // "-" si no hay códigos).
  String get codigosTexto =>
      // Si la lista está vacía devuelve "-"; si no, une los códigos con " / ".
  codigos.isEmpty ? '-' : codigos.join(' / ');
}

// Resultado de buscar un QR en el catálogo.
// Clase que guarda el resultado de buscar un QR en el catálogo.
class ResultadoQR {

  // Ficha del componente encontrado.
  final FichaComponente ficha;

  // Link que debe abrir el botón (el del QR escaneado).
  // Link que debe abrir el botón (el del QR escaneado); puede ser null.
  final String? link;

  // Constructor constante con los dos datos en orden (ficha y link).
  const ResultadoQR(this.ficha, this.link);
}

// Clase que contiene el catálogo de componentes y las funciones para buscar en
// él.
class CatalogoComponentes {

  // Constructor privado: impide crear instancias (solo se usan sus datos y
  // funciones estáticas).
  CatalogoComponentes._();

  // Lista constante con todas las fichas del catálogo.
  static const List<FichaComponente> fichas = [
    // Ficha del componente «Cilindro hidráulico de doble efecto».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Cilindro hidráulico de doble efecto',
      // Tipo de dispositivo: Actuador.
      tipoDispositivo: 'Actuador',
      // Tipo de señal: no aplica.
      tipoSenal: '-',
      // Tipo de accionamiento: Hidráulico.
      accionamiento: 'Hidráulico',
      // Código FESTO del componente.
      codigos: ['152857'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 152857.
        'https://www.festo.com/assets/attachment/es/664385/765827',
      ],
      // Estado en la app (no diseñado: el componente aún no ha sido diseñado).
      estado: EstadoDiseno.noDisenado,
    ),
    // Ficha del componente «Electroválvula 5-3 centro flotante».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Electroválvula 5-3 centro flotante',
      // Tipo de dispositivo: Actuador.
      tipoDispositivo: 'Actuador',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: Eléctrico.
      accionamiento: 'Eléctrico',
      // Código FESTO del componente.
      codigos: ['544348'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 544348.
        'https://www.festo.com/assets/attachment/es/664654/766634',
      ],
      // Estado en la app (no añadible: es una válvula y no está hecha para
      // añadirse).
      estado: EstadoDiseno.noAnadible,
    ),
    // Ficha del componente «Sensor de presión hidráulico».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Sensor de presión hidráulico',
      // Tipo de dispositivo: Sensor.
      tipoDispositivo: 'Sensor',
      // Tipo de señal: Analógico y digital.
      tipoSenal: 'Analógico y digital',
      // Tipo de accionamiento: no aplica.
      accionamiento: '-',
      // Código FESTO del componente.
      codigos: ['548612'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 548612.
        'https://www.festo.com/assets/attachment/es/664664/766674',
      ],
      // Estado en la app (no diseñado: el componente aún no ha sido diseñado).
      estado: EstadoDiseno.noDisenado,
    ),
    // Ficha del componente «Sensor de velocidad (flujo) acoplado al motor».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Sensor de velocidad (flujo) acoplado al motor',
      // Tipo de dispositivo: Sensor.
      tipoDispositivo: 'Sensor',
      // Tipo de señal: Analógico.
      tipoSenal: 'Analógico',
      // Tipo de accionamiento: no aplica.
      accionamiento: '-',
      // Código FESTO del componente.
      codigos: ['567191'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 567191.
        'https://www.festo.com/assets/attachment/es/664728/766913',
      ],
      // Estado en la app (no diseñado: el componente aún no ha sido diseñado).
      estado: EstadoDiseno.noDisenado,
    ),
    // Ficha del componente «Válvula 4-2 biestable».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Válvula 4-2 biestable',
      // Tipo de dispositivo: Actuador.
      tipoDispositivo: 'Actuador',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: Eléctrico.
      accionamiento: 'Eléctrico',
      // Código FESTO del componente.
      codigos: ['544352'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 544352.
        'https://www.festo.com/assets/attachment/es/664658/766650',
      ],
      // Estado en la app (no añadible: es una válvula y no está hecha para
      // añadirse).
      estado: EstadoDiseno.noAnadible,
    ),
    // Ficha del componente «Válvula 4-2 monoestable».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Válvula 4-2 monoestable',
      // Tipo de dispositivo: Actuador.
      tipoDispositivo: 'Actuador',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: Eléctrico.
      accionamiento: 'Eléctrico',
      // Código FESTO del componente.
      codigos: ['544346'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 544346.
        'https://www.festo.com/assets/attachment/es/664652/766626',
      ],
      // Estado en la app (no añadible: es una válvula y no está hecha para
      // añadirse).
      estado: EstadoDiseno.noAnadible,
    ),
    // Ficha del componente «Válvula 5-3 centro cerrado».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Válvula 5-3 centro cerrado',
      // Tipo de dispositivo: Actuador.
      tipoDispositivo: 'Actuador',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: Eléctrico.
      accionamiento: 'Eléctrico',
      // Código FESTO del componente.
      codigos: ['544347'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 544347.
        'https://www.festo.com/assets/attachment/es/664653/766630',
      ],
      // Estado en la app (no añadible: es una válvula y no está hecha para
      // añadirse).
      estado: EstadoDiseno.noAnadible,
    ),
    // Ficha del componente «Cilindro neumático de doble efecto».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Cilindro neumático de doble efecto',
      // Tipo de dispositivo: Actuador.
      tipoDispositivo: 'Actuador',
      // Tipo de señal: no aplica.
      tipoSenal: '-',
      // Tipo de accionamiento: Neumático.
      accionamiento: 'Neumático',
      // Código FESTO del componente.
      codigos: ['152888'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 152888.
        'https://www.festo.com/assets/attachment/es/664416/765923',
      ],
      // Estado en la app (disponible: se puede añadir a Diseño y conexiones).
      estado: EstadoDiseno.disponible,
      // Clave de este componente dentro de componentRegistry ('FESTO_152888').
      idRegistro: 'FESTO_152888',
    ),
    // Ficha del componente «Cilindro neumático de simple efecto».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Cilindro neumático de simple efecto',
      // Tipo de dispositivo: Actuador.
      tipoDispositivo: 'Actuador',
      // Tipo de señal: no aplica.
      tipoSenal: '-',
      // Tipo de accionamiento: Neumático.
      accionamiento: 'Neumático',
      // Código FESTO del componente.
      codigos: ['152887'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 152887.
        'https://www.festo.com/assets/attachment/es/664415/765919',
      ],
      // Estado en la app (disponible: se puede añadir a Diseño y conexiones).
      estado: EstadoDiseno.disponible,
      // Clave de este componente dentro de componentRegistry ('FESTO_152887').
      idRegistro: 'FESTO_152887',
    ),
    // Ficha del componente «Sensor de final de carrera (rodillos
    // bidireccionales eléctricos)».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Sensor de final de carrera (rodillos bidireccionales eléctricos)',
      // Tipo de dispositivo: Sensor.
      tipoDispositivo: 'Sensor',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: no aplica.
      accionamiento: '-',
      // Código FESTO del componente.
      codigos: ['183322'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 183322.
        'https://www.festo.com/assets/attachment/es/664511/766161',
      ],
      // Estado en la app (disponible: se puede añadir a Diseño y conexiones).
      estado: EstadoDiseno.disponible,
      // Clave de este componente dentro de componentRegistry ('FESTO_183322').
      idRegistro: 'FESTO_183322',
    ),
    // Ficha del componente «Sensor de presión».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Sensor de presión',
      // Tipo de dispositivo: Sensor.
      tipoDispositivo: 'Sensor',
      // Tipo de señal: Por confirmar.
      tipoSenal: 'Por confirmar',
      // Tipo de accionamiento: no aplica.
      accionamiento: '-',
      // Código FESTO del componente.
      codigos: ['572745'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 572745.
        'https://www.festo.com/assets/attachment/es/664783/767124',
      ],
      // Estado en la app (disponible: se puede añadir a Diseño y conexiones).
      estado: EstadoDiseno.disponible,
      // Clave de este componente dentro de componentRegistry ('FESTO_572745').
      idRegistro: 'FESTO_572745',
    ),
    // Ficha del componente «Válvula 3-2 bidireccional».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Válvula 3-2 bidireccional',
      // Tipo de dispositivo: Actuador.
      tipoDispositivo: 'Actuador',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: Eléctrico.
      accionamiento: 'Eléctrico',
      // Código FESTO del componente.
      codigos: ['152866'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 152866.
        'https://www.festo.com/assets/attachment/es/664395/765867',
      ],
      // Estado en la app (no añadible: es una válvula y no está hecha para
      // añadirse).
      estado: EstadoDiseno.noAnadible,
    ),
    // Ficha del componente «Válvula 3-2 contrapresión».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Válvula 3-2 contrapresión',
      // Tipo de dispositivo: Actuador.
      tipoDispositivo: 'Actuador',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: Eléctrico.
      accionamiento: 'Eléctrico',
      // Código FESTO del componente.
      codigos: ['152868'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 152868.
        'https://www.festo.com/assets/attachment/es/664397/765875',
      ],
      // Estado en la app (no añadible: es una válvula y no está hecha para
      // añadirse).
      estado: EstadoDiseno.noAnadible,
    ),
    // Ficha del componente «Válvula 3-2 unidireccional».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Válvula 3-2 unidireccional',
      // Tipo de dispositivo: Actuador.
      tipoDispositivo: 'Actuador',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: Eléctrico.
      accionamiento: 'Eléctrico',
      // Código FESTO del componente.
      codigos: ['152867'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 152867.
        'https://www.festo.com/assets/attachment/es/664396/765871',
      ],
      // Estado en la app (no añadible: es una válvula y no está hecha para
      // añadirse).
      estado: EstadoDiseno.noAnadible,
    ),
    // Ficha del componente «Válvula 5-2 monoestable».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Válvula 5-2 monoestable',
      // Tipo de dispositivo: Actuador.
      tipoDispositivo: 'Actuador',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: Eléctrico.
      accionamiento: 'Eléctrico',
      // Código FESTO del componente.
      codigos: ['567199'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 567199.
        'https://www.festo.com/assets/attachment/es/664730/766921',
      ],
      // Estado en la app (no añadible: es una válvula y no está hecha para
      // añadirse).
      estado: EstadoDiseno.noAnadible,
    ),
    // Ficha del componente «Válvulas 2 x 3-2 monoestables».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Válvulas 2 x 3-2 monoestables',
      // Tipo de dispositivo: Actuador.
      tipoDispositivo: 'Actuador',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: Eléctrico.
      accionamiento: 'Eléctrico',
      // Código FESTO del componente.
      codigos: ['567198'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 567198.
        'https://www.festo.com/assets/attachment/es/664729/766917',
      ],
      // Estado en la app (no añadible: es una válvula y no está hecha para
      // añadirse).
      estado: EstadoDiseno.noAnadible,
    ),
    // Ficha del componente «Válvulas 2 x 5-2 monoestables y 2 x 5-2 biestables
    // (cable conector, monoestable y biestable)».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Válvulas 2 x 5-2 monoestables y 2 x 5-2 biestables (cable conector, monoestable y biestable)',
      // Tipo de dispositivo: Actuador.
      tipoDispositivo: 'Actuador',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: Eléctrico.
      accionamiento: 'Eléctrico',
      // Códigos FESTO del componente (3 códigos).
      codigos: ['533195', '533342', '533343'],
      // Links a las hojas de datos (datasheets), en el mismo orden que los
      // códigos FESTO.
      links: [
        // Link del datasheet del código 533195.
        'https://www.festo.com/us/en/a/download-document/datasheet/533195',
        // Link del datasheet del código 533342.
        'https://www.festo.com/us/en/a/download-document/datasheet/533342',
        // Link del datasheet del código 533343.
        'https://www.festo.com/us/en/a/download-document/datasheet/533343',
      ],
      // Estado en la app (no añadible: es una válvula y no está hecha para
      // añadirse).
      estado: EstadoDiseno.noAnadible,
    ),
    // Ficha del componente «Válvulas 5-2 biestables».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Válvulas 5-2 biestables',
      // Tipo de dispositivo: Actuador.
      tipoDispositivo: 'Actuador',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: Eléctrico.
      accionamiento: 'Eléctrico',
      // Código FESTO del componente.
      codigos: ['567200'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 567200.
        'https://www.festo.com/assets/attachment/es/664731/766925',
      ],
      // Estado en la app (no añadible: es una válvula y no está hecha para
      // añadirse).
      estado: EstadoDiseno.noAnadible,
    ),
    // Ficha del componente «Sensor de proximidad magneto resistivo».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Sensor de proximidad magneto resistivo',
      // Tipo de dispositivo: Sensor.
      tipoDispositivo: 'Sensor',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: no aplica.
      accionamiento: '-',
      // Código FESTO del componente.
      codigos: ['566199'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 566199.
        'https://www.festo.com/assets/attachment/es/664715/766861',
      ],
      // Estado en la app (no diseñado: el componente aún no ha sido diseñado).
      estado: EstadoDiseno.noDisenado,
    ),
    // Ficha del componente «Sensor de proximidad retroreflectivo (emisor y
    // rebote)».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Sensor de proximidad retroreflectivo (emisor y rebote)',
      // Tipo de dispositivo: Sensor.
      tipoDispositivo: 'Sensor',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: no aplica.
      accionamiento: '-',
      // Códigos FESTO del componente (2 códigos).
      codigos: ['548649', '548650'],
      // Links a las hojas de datos (datasheets), en el mismo orden que los
      // códigos FESTO.
      links: [
        // Link del datasheet del código 548649.
        'https://www.festo.com/assets/attachment/es/664682/766741',
        // Link del datasheet del código 548650.
        'https://www.festo.com/assets/attachment/es/664683/766745',
      ],
      // Estado en la app (no diseñado: el componente aún no ha sido diseñado).
      estado: EstadoDiseno.noDisenado,
    ),
    // Ficha del componente «Sensor de proximidad difuso con supresión de
    // fondo».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Sensor de proximidad difuso con supresión de fondo',
      // Tipo de dispositivo: Sensor.
      tipoDispositivo: 'Sensor',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: no aplica.
      accionamiento: '-',
      // Código FESTO del componente.
      codigos: ['548656'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 548656.
        'https://www.festo.com/assets/attachment/es/664686/766757',
      ],
      // Estado en la app (no diseñado: el componente aún no ha sido diseñado).
      estado: EstadoDiseno.noDisenado,
    ),
    // Ficha del componente «Sensor de proximidad difuso».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Sensor de proximidad difuso',
      // Tipo de dispositivo: Sensor.
      tipoDispositivo: 'Sensor',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: no aplica.
      accionamiento: '-',
      // Código FESTO del componente.
      codigos: ['572744'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 572744.
        'https://www.festo.com/assets/attachment/es/664782/767121',
      ],
      // Estado en la app (no diseñado: el componente aún no ha sido diseñado).
      estado: EstadoDiseno.noDisenado,
    ),
    // Ficha del componente «Sensor inductivo de proximidad M18».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Sensor inductivo de proximidad M18',
      // Tipo de dispositivo: Sensor.
      tipoDispositivo: 'Sensor',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: no aplica.
      accionamiento: '-',
      // Código FESTO del componente.
      codigos: ['548645'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 548645.
        'https://www.festo.com/assets/attachment/es/664679/766729',
      ],
      // Estado en la app (disponible: se puede añadir a Diseño y conexiones).
      estado: EstadoDiseno.disponible,
      // Clave de este componente dentro de componentRegistry ('FESTO_548645').
      idRegistro: 'FESTO_548645',
    ),
    // Ficha del componente «Sensor inductivo de proximidad M12».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Sensor inductivo de proximidad M12',
      // Tipo de dispositivo: Sensor.
      tipoDispositivo: 'Sensor',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: no aplica.
      accionamiento: '-',
      // Código FESTO del componente.
      codigos: ['548643'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 548643.
        'https://www.festo.com/assets/attachment/es/664677/766721',
      ],
      // Estado en la app (disponible: se puede añadir a Diseño y conexiones).
      estado: EstadoDiseno.disponible,
      // Clave de este componente dentro de componentRegistry ('FESTO_548643').
      idRegistro: 'FESTO_548643',
    ),
    // Ficha del componente «Sensor inductivo de proximidad ANALÓGICO M12».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Sensor inductivo de proximidad ANALÓGICO M12',
      // Tipo de dispositivo: Sensor.
      tipoDispositivo: 'Sensor',
      // Tipo de señal: Analógico.
      tipoSenal: 'Analógico',
      // Tipo de accionamiento: no aplica.
      accionamiento: '-',
      // Código FESTO del componente.
      codigos: ['548644'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 548644.
        'https://www.festo.com/assets/attachment/es/664678/766725',
      ],
      // Estado en la app (no diseñado: el componente aún no ha sido diseñado).
      estado: EstadoDiseno.noDisenado,
    ),
    // Ficha del componente «Sensor capacitivo de proximidad M12».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Sensor capacitivo de proximidad M12',
      // Tipo de dispositivo: Sensor.
      tipoDispositivo: 'Sensor',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: no aplica.
      accionamiento: '-',
      // Código FESTO del componente.
      codigos: ['548651'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 548651.
        'https://www.festo.com/assets/attachment/es/664684/766749',
      ],
      // Estado en la app (disponible: se puede añadir a Diseño y conexiones).
      estado: EstadoDiseno.disponible,
      // Clave de este componente dentro de componentRegistry ('FESTO_548651').
      idRegistro: 'FESTO_548651',
    ),
    // Ficha del componente «Sensor óptico de barrera (emisor y receptor)».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Sensor óptico de barrera (emisor y receptor)',
      // Tipo de dispositivo: Sensor.
      tipoDispositivo: 'Sensor',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: no aplica.
      accionamiento: '-',
      // Códigos FESTO del componente (2 códigos).
      codigos: ['548648', '548647'],
      // Links a las hojas de datos (datasheets), en el mismo orden que los
      // códigos FESTO.
      links: [
        // Link del datasheet del código 548648.
        'https://www.festo.com/assets/attachment/es/664681/766737',
        // Link del datasheet del código 548647.
        'https://www.festo.com/assets/attachment/es/664680/766733',
      ],
      // Estado en la app (no diseñado: el componente aún no ha sido diseñado).
      estado: EstadoDiseno.noDisenado,
    ),
    // Ficha del componente «Sensor de proximidad de fibra óptica (sensor,
    // cabezal y cable)».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Sensor de proximidad de fibra óptica (sensor, cabezal y cable)',
      // Tipo de dispositivo: Sensor.
      tipoDispositivo: 'Sensor',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: no aplica.
      accionamiento: '-',
      // Códigos FESTO del componente (3 códigos).
      codigos: ['548655', '548659', '165358'],
      // Links a las hojas de datos (datasheets), en el mismo orden que los
      // códigos FESTO.
      links: [
        // Link del datasheet del código 548655.
        'https://www.festo.com/assets/attachment/es/664685/766753',
        // Link del datasheet del código 548659.
        'https://www.festo.com/assets/attachment/es/664688/766761',
        // Link del datasheet del código 165358.
        'https://www.festo.com/assets/attachment/en/699348/882402',
      ],
      // Estado en la app (no diseñado: el componente aún no ha sido diseñado).
      estado: EstadoDiseno.noDisenado,
    ),
    // Ficha del componente «Botón de emergencia».
    FichaComponente(
      // Nombre del componente.
      nombre: 'Botón de emergencia',
      // Tipo de dispositivo: Dispositivo de mando.
      tipoDispositivo: 'Dispositivo de mando',
      // Tipo de señal: Digital.
      tipoSenal: 'Digital',
      // Tipo de accionamiento: Manual.
      accionamiento: 'Manual',
      // Código FESTO del componente.
      codigos: ['183347'],
      // Link a la hoja de datos (datasheet) del código FESTO, en el mismo orden
      // que los códigos.
      links: [
        // Link del datasheet del código 183347.
        'https://www.festo.com/assets/attachment/es/664513/766169',
      ],
      // Estado en la app (no diseñado: el componente aún no ha sido diseñado).
      estado: EstadoDiseno.noDisenado,
    ),
  ];

  // Normaliza un texto para poder compararlo: sin espacios, en minúsculas y sin
  // "/" al final.
  static String _normalizar(String texto) {

    // Quita espacios de los extremos y pasa todo a minúsculas.
    var t = texto.trim().toLowerCase();

    // Mientras el texto termine en "/"...
    while (t.endsWith('/')) {
      // ...le quita el último carácter.
      t = t.substring(0, t.length - 1);
    }

    // Devuelve el texto ya normalizado.
    return t;
  }

  // Busca el contenido de un QR. Se acepta, en este orden:
  //  1) que el QR sea uno de los links del catálogo,
  //  2) que el QR contenga el código FESTO del componente,
  //  3) que sea el QR antiguo de la app (componentRegistry.qrUrl).
  // Devuelve null si el QR no corresponde a ningún componente.
  // Busca a qué componente corresponde un QR leído; devuelve null si no
  // corresponde a ninguno.
  static ResultadoQR? buscar(String leido) {

    // Normaliza el texto leído del QR.
    final n = _normalizar(leido);

    // Si el texto quedó vacío...
    if (n.isEmpty) {
      // ...no hay nada que buscar: devuelve null.
      return null;
    }

    // Busca primero por link.
    // 1) POR LINK
    // Recorre todas las fichas del catálogo.
    for (final f in fichas) {
      // Recorre los links de cada ficha.
      for (final link in f.links) {
        // Normaliza el link de la ficha para compararlo.
        final l = _normalizar(link);
        // Si el QR es igual al link o empieza con él...
        if (n == l || n.startsWith(l)) {
          // ...devuelve la ficha y ese link como resultado.
          return ResultadoQR(f, link);
        }
      }
    }

    // 2) POR CÓDIGO FESTO
    // Recorre todas las fichas del catálogo.
    for (final f in fichas) {
      // Recorre los códigos FESTO de la ficha (con su posición i).
      for (int i = 0; i < f.codigos.length; i++) {
        // Crea una expresión regular que busca el código solo si no está pegado
        // a otros dígitos.
        final patron = RegExp('(?<![0-9])${f.codigos[i]}(?![0-9])');
        // Si el texto del QR contiene el código...
        if (patron.hasMatch(n)) {
          // Elige el link que corresponde a ese código...
          final link = f.links.isEmpty
          // ...si la ficha no tiene links, queda null.
              ? null
          // ...si no, usa el link en la misma posición (o el primero si no
          // hay uno en esa posición).
              : f.links[i < f.links.length ? i : 0];
          // Devuelve la ficha con ese link.
          return ResultadoQR(f, link);
        }
      }
    }

    // 3) QR ANTIGUO DE LA APP
    // Recorre todos los componentes de componentRegistry (clave y valor).
    for (final e in componentRegistry.entries) {

      // Si el qrUrl de este componente no coincide con el QR leído...
      if (_normalizar(e.value.qrUrl) != n) {
        // ...salta al siguiente componente.
        continue;
      }

      // Busca si alguna ficha del catálogo apunta a este componente del
      // registro.
      for (final f in fichas) {
        // Si la ficha usa esta clave del registro...
        if (f.idRegistro == e.key) {
          // ...devuelve esa ficha con su primer link (o null si no tiene).
          return ResultadoQR(f, f.links.isEmpty ? null : f.links.first);
        }
      }

      // Componente sin ficha en el Excel (Switch, Botón, LED, Buzzer).
      // Guarda el link del fabricante del componente.
      final url = e.value.manufacturerUrl;

      // Devuelve un resultado armado a mano, con una ficha creada con los datos
      // del registro.
      return ResultadoQR(
        // Crea la ficha del componente que no está en el Excel.
        FichaComponente(
          // Su nombre es el del registro.
          nombre: e.value.name,
          // Su tipo de dispositivo es la categoría del registro.
          tipoDispositivo: e.value.category,
          // No tiene tipo de señal ("-").
          tipoSenal: '-',
          // No tiene accionamiento ("-").
          accionamiento: '-',
          // Sin códigos FESTO (lista vacía constante).
          codigos: const [],
          // Si no hay link del fabricante, la lista de links queda vacía; si
          // hay, tiene ese link.
          links: url.isEmpty ? const [] : [url],
          // Estado: disponible para añadirse.
          estado: EstadoDiseno.disponible,
          // Guarda la clave del registro.
          idRegistro: e.key,
        ),
        // Link del resultado: null si no hay link del fabricante; si no, el
        // link.
        url.isEmpty ? null : url,
      );
    }

    // Si ningún componente coincidió, devuelve null.
    return null;
  }

  // Link del datasheet (el mismo de su QR) de un componente de la app.
  // Devuelve null si el componente no tiene datasheet (por ejemplo,
  // Switch, Botón, LED y Buzzer no tienen ficha de FESTO).
  // Devuelve el link del datasheet de un componente de la app, o null si no
  // tiene.
  static String? datasheetDe(ComponentModel modelo) {

    // Recorre todas las fichas del catálogo.
    for (final f in fichas) {

      // Guarda la clave de registro de la ficha (puede ser null).
      final id = f.idRegistro;

      // Si la ficha tiene clave, esta coincide con el id del componente (sin
      // distinguir mayúsculas) y la ficha tiene links...
      if (id != null &&
          id.toLowerCase() == modelo.id.toLowerCase() &&
          f.links.isNotEmpty) {
        // ...devuelve el primer link de la ficha.
        return f.links.first;
      }
    }

    // Toma el link del fabricante del componente sin espacios sobrantes.
    final url = modelo.manufacturerUrl.trim();

    // Un link genérico (solo la portada de FESTO) no es un datasheet.
    // Si el link está vacío o es solo la portada de FESTO (no es un
    // datasheet)...
    if (url.isEmpty || url == 'https://www.festo.com/') {
      // ...devuelve null.
      return null;
    }

    // Si no, devuelve ese link.
    return url;
  }
}


// COLORES ISA-101 PARA LOS COMPONENTES
//
// Fondo y bordes en grises de bajo contraste. El color (verde
// apagado) se usa solo para indicar que algo está activo, y
// aparece dentro de la imagen del componente en su estado ON.
// Los colores vivos (rojo, amarillo) quedan reservados para
// alarmas futuras.
// Color de fondo de los componentes (gris muy claro).
const Color kIsaFondo = Color(0xFFF2F3F4);
// Color de los bordes (gris medio).
const Color kIsaBorde = Color(0xFF6B7278);
// Color del texto (gris oscuro).
const Color kIsaTexto = Color(0xFF2E3338);
// Color verde apagado que indica que un componente está activo (ON).
const Color kIsaOn = Color(0xFF4E9868);

// Clase que guarda a qué módulo y puerto está asignado un pin de un componente.
class AsignacionPin {
  // Número del módulo (1 a 4).
  final int modulo;
  // Número del puerto dentro del módulo.
  final int puerto;

  // Constructor constante con parámetros con nombre.
  const AsignacionPin({
    // El módulo es obligatorio.
    required this.modulo,
    // El puerto es obligatorio.
    required this.puerto,
  });
}

// Clase que representa un componente colocado en el área de trabajo (una
// instancia concreta).
class PlacedComponent {

  // Identificador único de esta instancia.
  final String instanceId;

  // Asignaciones: id del pin del componente -> módulo/puerto.
  // Mapa de asignaciones: id del pin del componente -> módulo y puerto
  // asignados (empieza vacío).
  final Map<String, AsignacionPin> asignaciones = {};

  // Datos del componente del registro del que viene esta instancia.
  final ComponentModel component;

  // Número de esta instancia del componente.
  // Ejemplo: Switch 1, Switch 2, Switch 3...
  // Número de esta instancia del componente (Switch 1, Switch 2, ...).
  final int instanceNumber;

  // Pines de entrada de esta instancia.
  final List<PinModel> inputs;

  // Pines de salida de esta instancia.
  final List<PinModel> outputs;

  // Sonido del Buzzer (id de BuzzerManager.sonidos).
  // Sonido del Buzzer; por defecto el sonido predeterminado de BuzzerManager.
  String sonido = BuzzerManager.sonidoPorDefecto;

  // Color del LED (posición en kColoresLed).
  // Índice del color del LED en kColoresLed; por defecto el primero (0).
  int indiceColorLed = 0;

  // Color actual del LED, tomado de la lista de colores según el índice.
  Color get colorLed => kColoresLed[indiceColorLed].color;

  // Calibración del sensor de presión:
  //   presión (bar) = calibA * voltaje + calibB
  // Parámetro A de la calibración del sensor de presión (valor de fábrica al
  // inicio).
  double calibA = kCalibAFabrica;
  // Parámetro B de la calibración del sensor de presión (valor de fábrica al
  // inicio).
  double calibB = kCalibBFabrica;

  // Coeficiente de determinación (0 a 1). null = valores de fábrica
  // o valores escogidos a mano (ver calibManual).
  // Coeficiente de determinación R² de la calibración; es opcional (null si no
  // aplica).
  double? calibR2;

  // true = A y B fueron escritos por el usuario con "Escoger".
  // Indica si A y B los escribió el usuario a mano; por defecto false.
  bool calibManual = false;

  // Pares [voltaje, presión] con los que se calibró.
  // Lista de pares [voltaje, presión] usados para calibrar (empieza vacía).
  List<List<double>> calibPuntos = [];

  // Convierte un voltaje en presión usando la calibración de esta instancia (A
  // × voltaje + B).
  double presionDe(double voltaje) => calibA * voltaje + calibB;

  // Valor final de la medida: presión en bar para el sensor de
  // presión (con su calibración) y voltaje para los demás.
  // Convierte el voltaje en el valor final de la medida.
  double convertirMedida(double voltaje) =>
      // Si el componente es el sensor de presión devuelve la presión en bar; si
  // no, devuelve el voltaje.
  component.id == kIdSensorPresion ? presionDe(voltaje) : voltaje;

  // Devuelve la unidad de la medida.
  String get unidadMedida =>
      // 'bar' si es el sensor de presión; 'V' (voltios) para los demás.
  component.id == kIdSensorPresion ? 'bar' : 'V';

  // ON/OFF calculado a partir del estado real del sistema.
  // Dice si el componente está activo (ON) según el estado real del sistema,
  // consultando al EjecutorGlobal.
  bool get activo => EjecutorGlobal.instance.estadoComponente(this);

  // Constructor con parámetros con nombre.
  PlacedComponent({
    // El id de la instancia es obligatorio.
    required this.instanceId,
    // El componente del registro es obligatorio.
    required this.component,
    // El número de instancia es obligatorio.
    required this.instanceNumber,
    // Copia la lista de entradas del componente (para que esta instancia tenga su
    // propia lista).
  })  : inputs = List<PinModel>.from(component.inputs),
  // Copia la lista de salidas del componente.
        outputs = List<PinModel>.from(component.outputs);
}

// ADMINISTRADOR BLUETOOTH GLOBAL


// Clase que administra la conexión Bluetooth con el ESP32 para toda la app.
// ChangeNotifier avisa a las pantallas cuando algo cambia.
class BluetoothManager extends ChangeNotifier {

  // Constructor privado: evita crear otras instancias (patrón Singleton).
  BluetoothManager._privateConstructor();

  // Única instancia compartida por toda la app, creada con el constructor
  // privado.
  static final BluetoothManager instance =
  BluetoothManager._privateConstructor();

  // NOMBRE DEL ESP32

  // Nombre Bluetooth que debe tener un dispositivo para ser aceptado como el
  // ESP32 del proyecto.
  static const String nombreESP32 =
      'MODULO-PATO';

  // DISPOSITIVO CONECTADO

  // Dispositivo ESP32 al que se está conectado (null si no hay ninguno).
  BluetoothDevice? esp32;

  // Conexión Bluetooth activa (null si no hay).
  BluetoothConnection? connection;

  // LISTA DE DISPOSITIVOS ENCONTRADOS

  // Lista de dispositivos Bluetooth encontrados (emparejados y descubiertos).
  List<BluetoothDevice> dispositivos = [];

  // true mientras la búsqueda de dispositivos está en curso.
  bool buscando = false;

  // Mensaje de error de la búsqueda (vacío si no hay error).
  String errorBusqueda = '';

  // ESTADO DE CONEXIÓN

  // Suscripción que escucha los datos que llegan del ESP32 (rx = recepción).
  StreamSubscription<Uint8List>?
  rxSubscription;

  // Suscripción que escucha los dispositivos que se van descubriendo durante la
  // búsqueda.
  StreamSubscription<BluetoothDiscoveryResult>?
  discoverySubscription;

  // true si hay conexión con el ESP32.
  bool conectado = false;

  // Texto de estado que se muestra al usuario.
  String estado = 'No conectado';


  // LISTA DE MÓDULOS

  // Lista con los 4 módulos (ModuloPin) de la app.
  final List<ModuloPin> modulos =
  // Genera una lista...
  List.generate(
    // ...de 4 elementos...
    4,
    // ...creando cada módulo con una función que recibe su posición
    // (index).
        (index) => ModuloPin(
      // El número del módulo es la posición + 1 (así van del 1 al 4).
      numero: index + 1,
    ),
  );


  // MÓDULO SELECCIONADO

  // Número del módulo seleccionado actualmente en pantalla (empieza en 1).
  int moduloSeleccionado = 1;

  // BUSCAR DISPOSITIVOS

  // Busca dispositivos Bluetooth: primero toma los emparejados y luego descubre
  // nuevos durante 6 segundos.
  Future<void> buscarDispositivos() async {

    // Si ya está buscando o reconectando...
    if (buscando || reconectando) {
      // ...no hace nada y termina.
      return;
    }

    // Vacía la lista de dispositivos de búsquedas anteriores.
    dispositivos.clear();
    // Borra cualquier error anterior.
    errorBusqueda = '';
    // Marca que la búsqueda comenzó.
    buscando = true;

    // Muestra el estado "Buscando dispositivos...".
    estado = 'Buscando dispositivos...';

    // Avisa a la interfaz del cambio para que se redibuje.
    notifyListeners();

    // Intenta hacer la búsqueda (el try/catch/finally maneja los errores).
    try {

      // PERMISOS BLUETOOTH

      // Pide el permiso de escaneo Bluetooth.
      await Permission.bluetoothScan.request();
      // Pide el permiso de conexión Bluetooth.
      await Permission.bluetoothConnect.request();

      // OBTENER DISPOSITIVOS EMPAREJADOS

      // Obtiene la lista de dispositivos ya emparejados con el teléfono (espera
      // el resultado).
      final dispositivosEmparejados =
      await FlutterBluetoothSerial.instance
          .getBondedDevices();

      // Copia los dispositivos emparejados a la lista de dispositivos.
      dispositivos = List.from(
        dispositivosEmparejados,
      );

      // DESCUBRIMIENTO DE DISPOSITIVOS

      // Cancela una búsqueda anterior si todavía existía.
      await discoverySubscription?.cancel();

      // Inicia el descubrimiento de dispositivos y guarda su suscripción.
      discoverySubscription =
          FlutterBluetoothSerial.instance
              .startDiscovery()
              .listen(
            // Función que se ejecuta cada vez que se descubre un
            // dispositivo.
                (resultado) {

              // Toma el dispositivo del resultado.
              final dispositivo =
                  resultado.device;

              // Revisa si ese dispositivo ya está en la lista (compara por
              // dirección).
              final existe =
              dispositivos.any(
                    (d) =>
                d.address ==
                    dispositivo.address,
              );

              // Si todavía no está en la lista...
              if (!existe) {

                // ...lo agrega.
                dispositivos.add(
                  dispositivo,
                );

                // Avisa a la interfaz para que muestre el nuevo dispositivo.
                notifyListeners();
              }
            },
          );

      // ESPERAR 6 SEGUNDOS

      // Espera 6 segundos mientras se descubren dispositivos.
      await Future.delayed(
        const Duration(seconds: 6),
      );

      // Termina la búsqueda cancelando la suscripción.
      await discoverySubscription?.cancel();

      // Deja la suscripción en null.
      discoverySubscription = null;

      // RESULTADO

      // Si no se encontró ningún dispositivo...
      if (dispositivos.isEmpty) {

        // ...muestra "No se encontraron dispositivos".
        estado =
        'No se encontraron dispositivos';

      } else {

        // Si hubo dispositivos: el estado es "Conectado a ESP32" si ya hay
        // conexión; si está reconectando mantiene el estado actual; si no, "No
        // conectado".
        estado = conectado
            ? 'Conectado a ESP32'
            : (reconectando ? estado : 'No conectado');
      }

    } catch (e) {

      // Si ocurrió un error, guarda el mensaje de error de la búsqueda.
      errorBusqueda =
      'Error al buscar dispositivos';

      // Deja el estado como "No conectado".
      estado = 'No conectado';

      // Muestra el error en la consola para depuración.
      print(
        'ERROR ESCANEO BLUETOOTH CLÁSICO: $e',
      );

    } finally {

      // Siempre al final (finally): marca que la búsqueda terminó.
      buscando = false;

      // Avisa a la interfaz del cambio.
      notifyListeners();
    }
  }

  // OBTENER NOMBRE DEL DISPOSITIVO

  // Devuelve el nombre del dispositivo o uno genérico si no tiene nombre.
  String obtenerNombre(BluetoothDevice dispositivo) {

    // Toma el nombre sin espacios (puede ser null).
    final nombre =
    dispositivo.name?.trim();

    // Si el nombre existe y no está vacío...
    if (nombre != null &&
        nombre.isNotEmpty) {

      // ...lo devuelve.
      return nombre;
    }

    // Si no, devuelve un nombre genérico.
    return 'Dispositivo Bluetooth';
  }

  // VERIFICAR SI ES EL ESP32

  // Dice si un dispositivo es el ESP32 del proyecto.
  bool esESP32(BluetoothDevice dispositivo) {

    // Obtiene el nombre del dispositivo.
    final nombre =
    obtenerNombre(dispositivo);

    // Devuelve true si el nombre es igual a nombreESP32.
    return nombre == nombreESP32;
  }

  // CONEXIÓN ROBUSTA (RECONEXIÓN AUTOMÁTICA)
  //
  // Si la conexión se corta de forma inesperada (por ejemplo por
  // problemas de alimentación del ESP32), la app intenta
  // reconectar cada medio segundo durante 5 segundos. Si no lo
  // logra, libera por completo la conexión y queda disponible
  // para que otra tablet o teléfono con la app pueda conectarse.

  // Tiempo máximo que se intenta reconectar.
  // Tiempo máximo (5 segundos) durante el que se intenta reconectar.
  static const Duration tiempoTotalReconexion = Duration(seconds: 5);

  // Pausa entre un intento fallido y el siguiente.
  // Pausa de 500 milisegundos entre un intento fallido y el siguiente.
  static const Duration intervaloReconexion = Duration(milliseconds: 500);

  // "Latido": la app envía PING cada pocos segundos. Sirve para
  // detectar antes una conexión muerta. Si el ESP32 responde PONG
  // (ver el código opcional del ESP32), y deja de llegar cualquier
  // dato durante [tiempoSinRespuesta], se considera perdida la
  // conexión. Si el ESP32 no responde PONG, el latido solo ayuda a
  // detectar errores de envío y no desconecta nunca por silencio.
  // Activa (true) o desactiva (false) el envío del "latido" (PING).
  static const bool enviarLatido = true;
  // Cada cuánto se envía el PING (cada 2 segundos).
  static const Duration intervaloLatido = Duration(seconds: 2);
  // Tiempo sin recibir datos tras el cual se considera perdida la conexión (6
  // segundos).
  static const Duration tiempoSinRespuesta = Duration(seconds: 6);

  // true mientras se está intentando reconectar.
  // true mientras se está intentando reconectar.
  bool reconectando = false;

  // Número del intento actual (1, 2, 3...).
  // Número del intento de reconexión actual.
  int intentoReconexion = 0;

  // Cada conexión o desconexión manual aumenta este número y
  // cancela cualquier reconexión que estuviera en curso.
  // Contador de "generación" de conexión: cada conexión o desconexión lo
  // aumenta y cancela las reconexiones en curso.
  int _generacion = 0;

  // Temporizador del latido (null si no está activo).
  Timer? _timerLatido;

  // Fecha y hora del último dato recibido (empieza en el momento actual).
  DateTime _ultimoDatoRecibido = DateTime.now();

  // Indica si el ESP32 responde PONG a los PING.
  bool _esp32RespondePong = false;

  // Muestra un aviso en la pantalla en la que esté el usuario.
  // Muestra un mensaje (SnackBar) en la pantalla actual.
  void _avisar(String texto) {

    // Obtiene el administrador de mensajes global de la app.
    final messenger =
        AutomatizacionApp.messengerKey.currentState;

    // Si no está disponible...
    if (messenger == null) {
      // ...termina sin mostrar nada.
      return;
    }

    // Con cascada (..): primero oculta el mensaje que se esté mostrando...
    messenger
    // Oculta el SnackBar actual.
      ..hideCurrentSnackBar()
    // ...y luego muestra el nuevo.
      ..showSnackBar(
        // Crea el mensaje emergente (SnackBar).
        SnackBar(
          // Dura 3 segundos en pantalla.
          duration: const Duration(seconds: 3),
          // Su contenido es un texto.
          content: Text(
            // El texto del mensaje.
            texto,
            // Texto centrado.
            textAlign: TextAlign.center,
          ),
        ),
      );
  }

  // PUERTOS HABILITADOS
  //
  // Los puertos se habilitan o deshabilitan desde la pantalla de
  // Prueba de pines (ver PuertosConfig y ModuloPin.puertoHabilitado).

  // Dice si un puerto de un módulo está habilitado.
  bool puertoHabilitado(int numeroModulo, int puerto) {

    // Si el número de módulo es menor que 1 o mayor que la cantidad de
    // módulos...
    if (numeroModulo < 1 ||
        numeroModulo > modulos.length) {
      // ...devuelve false (el módulo no existe).
      return false;
    }

    // Busca el módulo (posición = número - 1)...
    return modulos[numeroModulo - 1]
    // ...y le pregunta si el puerto está habilitado.
        .puertoHabilitado(puerto);
  }

  // CERRAR / LIBERAR CONEXIONES

  // Cierra una conexión Bluetooth de forma segura (acepta null).
  Future<void> _cerrarConexion(
      BluetoothConnection? con) async {

    // Si no hay conexión...
    if (con == null) {
      // ...termina.
      return;
    }

    // Intenta cerrar la conexión.
    try {

      // Cierra la conexión esperando como máximo 1 segundo.
      await con.close().timeout(
        const Duration(seconds: 1),
      );

      // Si falla al cerrar (catch vacío), el error se ignora a propósito.
    } catch (_) {}
  }

  // Cierra la conexión actual (y su escucha) sin cambiar el
  // estado mostrado en pantalla.
  // Cierra la conexión actual y su escucha sin cambiar el estado mostrado en
  // pantalla.
  Future<void> _liberarConexion() async {

    // Detiene el latido (PING).
    _detenerLatido();

    // Guarda la suscripción actual en una variable local.
    final suscripcion = rxSubscription;
    // Guarda la conexión actual en una variable local.
    final con = connection;

    // Borra la suscripción de la clase.
    rxSubscription = null;
    // Borra la conexión de la clase.
    connection = null;

    // Intenta cancelar la escucha de datos.
    try {

      // Cancela la suscripción (si existía).
      await suscripcion?.cancel();

      // Si falla al cancelar (catch vacío), el error se ignora a propósito.
    } catch (_) {}

    // Cierra la conexión guardada.
    await _cerrarConexion(con);
  }

  // CONECTAR A DISPOSITIVO

  // Conecta con un dispositivo; devuelve null si todo salió bien o un texto con
  // el motivo del error.
  Future<String?> conectarDispositivo( BluetoothDevice dispositivo) async {

    // SI YA ESTÁ CONECTADO

    // Si ya está conectado...
    if (conectado) {
      // ...devuelve null (no hay nada que hacer).
      return null;
    }

    // SI SE ESTÁ RECONECTANDO

    // Si se está reconectando...
    if (reconectando) {

      // ...devuelve un mensaje pidiendo esperar.
      return 'Reconectando con el ESP32, espere un momento';
    }

    // VERIFICAR ESP32

    // Si el dispositivo no es el ESP32 del proyecto...
    if (!esESP32(dispositivo)) {

      // ...devuelve un mensaje de error.
      return 'El dispositivo seleccionado no es un ESP32';
    }

    // Aumenta la generación y guarda su valor para detectar si la conexión se
    // cancela mientras tanto.
    final generacion = ++_generacion;

    // Intenta conectar.
    try {

      // Muestra el estado "Conectando...".
      estado = 'Conectando...';

      // Borra el error anterior.
      errorBusqueda = '';

      // Avisa a la interfaz del cambio.
      notifyListeners();

      // CERRAR CONEXIÓN ANTERIOR

      // Cierra y libera cualquier conexión anterior.
      await _liberarConexion();

      // CONEXIÓN BLUETOOTH CLÁSICO

      // Abre la conexión Bluetooth con la dirección (MAC) del dispositivo y
      // espera el resultado.
      final nueva =
      await BluetoothConnection.toAddress(
        dispositivo.address,
      );

      // Si mientras tanto se pulsó "Desconectar", se cancela.
      // Si la generación cambió (el usuario pulsó "Desconectar" mientras se
      // conectaba)...
      if (generacion != _generacion) {

        // ...cierra la conexión recién creada...
        await _cerrarConexion(nueva);

        // ...y devuelve "Conexión cancelada".
        return 'Conexión cancelada';
      }

      // Adopta la nueva conexión (la guarda y empieza a escuchar sus datos).
      await _adoptarConexion(
        dispositivo,
        nueva,
      );

      // Devuelve null: la conexión fue exitosa.
      return null;

    } catch (e) {

      // Si falló: marca como no conectado.
      conectado = false;

      // Deja el estado en "No conectado".
      estado = 'No conectado';

      // Borra la conexión.
      connection = null;
      // Borra el dispositivo ESP32.
      esp32 = null;

      // Limpia el error de búsqueda.
      errorBusqueda = '';

      // Muestra el error en la consola.
      print(
        'ERROR BLUETOOTH CLÁSICO: $e',
      );

      // Avisa a la interfaz del cambio.
      notifyListeners();

      // Devuelve el mensaje de error de conexión.
      return 'Error al conectar con el ESP32';
    }
  }


  // USAR UNA CONEXIÓN NUEVA (conexión normal o reconexión)

  Future<void> _adoptarConexion(
      BluetoothDevice dispositivo,
      BluetoothConnection nueva) async {

    // Guarda la conexión nueva y el dispositivo ESP32 al que se conectó.
    connection = nueva;

    esp32 = dispositivo;

    // Limpia el buffer de texto para no mezclar datos de una conexión anterior.
    bufferBluetooth = '';

    // Marca la app como conectada y apaga el estado de reconexión.
    conectado = true;

    reconectando = false;

    intentoReconexion = 0;

    // Mensaje que se muestra en la interfaz.
    estado = 'Conectado a ESP32';

    errorBusqueda = '';

    // Muestra en la consola que la conexión quedó lista.
    print(
      'BLUETOOTH CLÁSICO: CONECTADO',
    );

    // Avisa a la interfaz que algo cambió para que se actualice.
    notifyListeners();

    // RECIBIR DATOS

    // Cancela la escucha anterior (si había) antes de crear la nueva.
    await rxSubscription?.cancel();

    // Escucha todo lo que llega del ESP32, cada paquete pasa por recibirDatos. Si la entrada se cierra o falla, se trata como una conexión perdida.
    rxSubscription =
        nueva.input!.listen(
          recibirDatos,
          onDone: () {
            _alCerrarseEntrada(nueva);
          },
          onError: (Object error) {
            print(
              'ERROR EN LA RECEPCIÓN BLUETOOTH: $error',
            );
            _alCerrarseEntrada(nueva);
          },
          cancelOnError: true,
        );

    // Inicia el envío periódico de PING para detectar si el ESP32 deja de responder.
    _iniciarLatido();

    // SOLICITAR INFORMACIÓN DE MÓDULOS

    // Espera 300 ms para que el ESP32 esté listo y luego le pide la información de los 4 módulos.
    await Future.delayed(
      const Duration(milliseconds: 300),
    );

    await solicitarModulos();
  }

  // Se llama cuando la conexión se cierra o falla la recepción.
  void _alCerrarseEntrada(BluetoothConnection origen) {

    // Si ya se reemplazó o cerró esa conexión, se ignora.
    if (!identical(origen, connection)) {
      return;
    }

    _alPerderConexion();
  }

  // CONEXIÓN PERDIDA -> RECONECTAR

  Future<void> _alPerderConexion() async {

    // Si ya se está reconectando o ya se había perdido la conexión, no se repite el proceso.
    if (reconectando || !conectado) {
      return;
    }

    // Guarda el dispositivo para poder reconectarse a él.
    final dispositivo = esp32;

    // La generación sirve para saber si el usuario hizo otra cosa (Conectar o Desconectar) mientras se reconectaba, si cambia, este proceso se cancela.
    final generacion = ++_generacion;

    print(
      'BLUETOOTH CLÁSICO: CONEXIÓN PERDIDA',
    );

    // Cambia el estado a conexión perdida y reconectando.
    conectado = false;

    reconectando = true;

    intentoReconexion = 0;

    bufferBluetooth = '';

    estado = 'Conexión perdida. Reconectando...';

    // La búsqueda de dispositivos estorba al reconectar.
    await discoverySubscription?.cancel();

    discoverySubscription = null;

    notifyListeners();

    // Muestra un aviso al usuario.
    _avisar(
      'Conexión con el ESP32 perdida. Reconectando...',
    );

    // Cierra la conexión que quedó rota.
    await _liberarConexion();

    // Intenta reconectar al mismo dispositivo, exito indica si se logró.
    bool exito = false;

    if (dispositivo != null) {

      exito = await _reconectar(
        dispositivo,
        generacion,
      );
    }

    // Si el usuario pulsó Desconectar o Conectar mientras tanto,
    // ya se encargó de dejar todo en orden.
    if (generacion != _generacion) {
      return;
    }

    // Si se recuperó la conexión, el proceso termina aquí.
    if (exito) {

      _avisar(
        'Conexión con el ESP32 recuperada',
      );

      return;
    }

    // NO SE PUDO RECONECTAR: se libera todo para que otra
    // tablet o teléfono pueda conectarse al ESP32.

    print(
      'BLUETOOTH CLÁSICO: RECONEXIÓN FALLIDA',
    );

    await _liberarConexion();

    // Deja todo en su estado inicial, sin conexión.
    reconectando = false;

    intentoReconexion = 0;

    conectado = false;

    esp32 = null;

    bufferBluetooth = '';

    estado = 'No conectado';

    // Mensaje de error que se muestra en la pantalla de Bluetooth.
    errorBusqueda =
    'Se perdió la conexión con el ESP32 y no se pudo reconectar.';

    notifyListeners();

    // Avisa al usuario que debe conectarse manualmente.
    _avisar(
      'No se pudo reconectar con el ESP32. '
          'Conéctese de nuevo desde Bluetooth.',
    );
  }

  // Intenta reconectar durante [tiempoTotalReconexion], con una
  // pausa de [intervaloReconexion] entre un intento y otro.
  Future<bool> _reconectar(
      BluetoothDevice dispositivo,
      int generacion) async {

    // Cronómetro para saber cuánto tiempo lleva intentando.
    final reloj = Stopwatch()..start();

    // Repite mientras no se cancele el proceso.
    while (generacion == _generacion) {

      // Tiempo que queda de los intentos permitidos.
      final restante =
          tiempoTotalReconexion - reloj.elapsed;

      // Si queda muy poco tiempo, ya no vale la pena otro intento.
      if (restante < const Duration(milliseconds: 400)) {
        break;
      }

      // Actualiza el número de intento y el estado que se muestra.
      intentoReconexion++;

      estado =
      'Reconectando... (intento $intentoReconexion)';

      notifyListeners();

      // Intenta abrir la conexión usando el tiempo restante como límite.
      final nueva = await _abrirConexion(
        dispositivo.address,
        restante,
      );

      // Si se canceló mientras se intentaba, se cierra lo que
      // haya llegado a conectarse.
      if (generacion != _generacion) {

        await _cerrarConexion(nueva);

        return false;
      }

      if (nueva != null) {

        await _adoptarConexion(
          dispositivo,
          nueva,
        );

        return true;
      }

      // Si todavía hay tiempo, espera el intervalo (o lo que falte) antes del siguiente intento.
      final faltan =
          tiempoTotalReconexion - reloj.elapsed;

      if (faltan <= Duration.zero) {
        break;
      }

      await Future.delayed(
        faltan < intervaloReconexion
            ? faltan
            : intervaloReconexion,
      );
    }

    return false;
  }

  // Un intento de conexión limitado en el tiempo.
  Future<BluetoothConnection?> _abrirConexion(
      String direccion,
      Duration limite) async {

    // Pide la conexión Bluetooth a la dirección del ESP32.
    final futuro =
    BluetoothConnection.toAddress(
      direccion,
    );

    // Espera la conexión, pero no más del tiempo límite.
    try {

      return await futuro.timeout(limite);

    } on TimeoutException {

      // Si más tarde llegara a conectarse, se cierra para no
      // dejar el ESP32 ocupado.
      futuro
          .then((c) => _cerrarConexion(c))
          .catchError((Object _) {});

      return null;

      // Cualquier otro error significa que el intento falló.
    } catch (e) {

      print(
        'INTENTO DE RECONEXIÓN FALLIDO: $e',
      );

      return null;
    }
  }

  // LATIDO (PING / PONG)

  void _iniciarLatido() {

    // Cancela el temporizador anterior para no tener dos a la vez.
    _timerLatido?.cancel();

    _timerLatido = null;

    // Si el latido está desactivado, no se envía nada.
    if (!enviarLatido) {
      return;
    }

    // Guarda el instante actual como último dato recibido y supone que el ESP32 todavía no responde PONG.
    _ultimoDatoRecibido = DateTime.now();

    _esp32RespondePong = false;

    // Cada cierto intervalo se ejecuta _latido.
    _timerLatido = Timer.periodic(
      intervaloLatido,
          (_) => _latido(),
    );
  }

  // Detiene el envío de PING.
  void _detenerLatido() {

    _timerLatido?.cancel();

    _timerLatido = null;
  }

  // Se ejecuta en cada ciclo del temporizador: revisa si el ESP32 sigue respondiendo y envía un PING.
  void _latido() {

    // Sin conexión no hay nada que enviar.
    if (!conectado || connection == null) {
      return;
    }

    // Si el ESP32 ya demostró que responde PONG y ahora hay
    // silencio total, la conexión está muerta.
    if (_esp32RespondePong &&
        DateTime.now().difference(_ultimoDatoRecibido) >
            tiempoSinRespuesta) {

      print(
        'BLUETOOTH CLÁSICO: SIN RESPUESTA DEL ESP32',
      );

      _alPerderConexion();

      return;
    }

    // Envía el PING sin esperar la respuesta.
    unawaited(
      enviarComando('PING\n'),
    );
  }

  // RECIBIR DATOS DEL ESP32

  // Texto recibido que todavía no forma una línea completa (cada mensaje termina con un salto de línea).
  String bufferBluetooth = '';

  // Se llama cada vez que llegan bytes del ESP32.
  void recibirDatos(Uint8List data) {

    // Anota el momento en que llegó algo, para el control del latido.
    _ultimoDatoRecibido = DateTime.now();

    // Convierte los bytes a texto y los agrega al buffer.
    final texto =
    String.fromCharCodes(data);

    bufferBluetooth += texto;

    // Mientras haya una línea completa, la extrae del buffer y la manda a procesar.
    while (bufferBluetooth.contains('\n')) {

      final indice =
      bufferBluetooth.indexOf('\n');

      final mensaje =
      bufferBluetooth
          .substring(0, indice)
          .trim();

      bufferBluetooth =
          bufferBluetooth.substring(
            indice + 1,
          );

      if (mensaje.isNotEmpty) {

        procesarMensajeBluetooth(
          mensaje,
        );
      }
    }
  }

  // PROCESAR MENSAJE RECIBIDO DEL ESP32

  // Interpreta cada mensaje que manda el ESP32 (PONG, MODULE y PIN).
  void procesarMensajeBluetooth(String mensaje) {

    // Imprime en la consola lo que llegó.
    print(
      'ESP32 → $mensaje',
    );

    // Respuesta al latido (PING). Solo la envía un ESP32 con el
    // código opcional de latido.
    if (mensaje == 'PONG') {

      _esp32RespondePong = true;

      return;
    }

    // ESTADO DE MÓDULO
    //
    // MODULE:1:DI:4
    // MODULE:2:DO:4
    // MODULE:3:AI:2
    // MODULE:4:OFF

    if (mensaje.startsWith('MODULE:')) {

      // Separa el mensaje en partes usando los dos puntos.
      final partes =
      mensaje.split(':');

      if (partes.length >= 3) {

        // Número de módulo (1 a 4), si no es válido se ignora el mensaje.
        final numero =
        int.tryParse(partes[1]);

        if (numero == null ||
            numero < 1 ||
            numero > 4) {
          return;
        }

        // Módulo de la app que corresponde a ese número.
        final modulo =
        modulos[numero - 1];

        // OFF: el módulo se desconectó, se limpian sus datos.
        if (partes[2] == 'OFF') {

          modulo.conectado = false;
          modulo.tipo = 'NONE';
          modulo.cantidadPines = 0;
          modulo.valores = [];

          // Módulo conectado: guarda su tipo (DI, DO o AI) y la cantidad de pines.
        } else if (partes.length >= 4) {

          modulo.conectado = true;

          modulo.tipo =
          partes[2];

          modulo.cantidadPines =
              int.tryParse(partes[3]) ?? 0;

          // Crea la lista de valores de los pines, todos en 0.
          modulo.valores =
              List.filled(
                modulo.cantidadPines,
                0.0,
              );
        }

        // Avisa a la interfaz para que se actualice.
        notifyListeners();
      }

      return;
    }

    // ESTADO DE PIN
    //
    // PIN:1:1:1
    // PIN:2:3:0
    // PIN:3:1:2.45

    if (mensaje.startsWith('PIN:')) {

      final partes =
      mensaje.split(':');

      if (partes.length >= 4) {

        // Se leen el módulo, el pin y el valor (0 o 1 en los digitales, voltaje en los analógicos).
        final numeroModulo =
        int.tryParse(partes[1]);

        final numeroPin =
        int.tryParse(partes[2]);

        final valor =
        double.tryParse(partes[3]);

        // Si algún dato no es un número válido, se ignora el mensaje.
        if (numeroModulo == null ||
            numeroPin == null ||
            valor == null) {
          return;
        }

        // El módulo y el pin deben existir.
        if (numeroModulo < 1 ||
            numeroModulo > 4) {
          return;
        }

        final modulo =
        modulos[numeroModulo - 1];

        if (numeroPin < 1 ||
            numeroPin > modulo.cantidadPines) {
          return;
        }

        // Guarda el valor recibido en el pin correspondiente.
        modulo.valores[numeroPin - 1] =
            valor;

        notifyListeners();
      }

      return;
    }

  }

  // ENVIAR COMANDO

  // Envía un comando de texto al ESP32 por Bluetooth.
  Future<void> enviarComando(String comando) async {

    // Si no hay una conexión activa no se envía nada.
    final con = connection;

    if (!conectado ||
        con == null) {

      return;
    }

    // Todos los comandos deben terminar con salto de línea, porque así los separa el ESP32.
    if (!comando.endsWith('\n')) {

      comando += '\n';
    }

    try {

      // Convierte el texto a bytes, los envía y espera a que terminen de salir.
      con.output.add(
        Uint8List.fromList(
          comando.codeUnits,
        ),
      );

      await con.output.allSent;

    } catch (e) {

      // Un error al enviar indica que la conexión se cortó.
      print(
        'ERROR AL ENVIAR POR BLUETOOTH: $e',
      );

      _alPerderConexion();
    }
  }

// SOLICITAR INFORMACIÓN DE LOS MÓDULOS

  // Pide al ESP32 la información de todos los módulos (responde con MODULE y PIN).
  Future<void> solicitarModulos() async {

    await enviarComando(
      'GET_MODULES\n',
    );
  }


  // CAMBIAR ESTADO DE UNA SALIDA DIGITAL

  Future<void> cambiarPinDigital(
      int modulo,
      int pin,
      bool encender) async {

    // Los puertos deshabilitados nunca reciben órdenes.
    if (!puertoHabilitado(modulo, pin)) {
      return;
    }

    // El ESP32 traduce el modulo (1..4) a su direccion I2C
    // (0x08..0x0B) y el pin (1..4) a un bit de la salida.
    // Luego confirma con "PIN:modulo:pin:valor", que es lo que
    // actualiza el estado mostrado en pantalla.
    // Se muestra en la consola (Run de Android Studio) para poder
    // comprobar que la orden sale y que el ESP32 la confirma con
    // "ESP32 → PIN:modulo:pin:valor".
    print('APP → SET:$modulo:$pin:${encender ? 1 : 0}');

    await enviarComando(
      'SET:$modulo:$pin:${encender ? 1 : 0}\n',
    );
  }

  // DESCONECTAR (manual)

  Future<void> desconectar() async {

    // Cancela cualquier reconexión que estuviera en curso.
    _generacion++;

    reconectando = false;

    intentoReconexion = 0;

    await discoverySubscription?.cancel();

    discoverySubscription = null;

    esp32 = null;

    conectado = false;

    bufferBluetooth = '';

    estado = 'No conectado';

    notifyListeners();

    await _liberarConexion();
  }
}

// NAVEGACIÓN ENTRE PANTALLAS
//
// - Inicio -> herramienta: se abre encima del inicio.
// - Herramienta -> herramienta: se reemplaza (nunca se apilan),
//   así "volver" siempre regresa a la pantalla de inicio.
// - Se bloquean los toques repetidos mientras dura la
//   transición, y nunca existen dos pantallas de Diseño o de
//   Programación al mismo tiempo (eso causaba el error rojo
//   "_elements.contains(element)").
class AppNav {
  AppNav._();

  // Cantidad de pantallas de Diseño/Programación que existen
  // ahora mismo (las que comparten un controlador NodeFlow).
  static int herramientasVivas = 0;

  static bool _ocupado = false;

  static void _bloquear([int milisegundos = 450]) {
    _ocupado = true;
    Future.delayed(Duration(milliseconds: milisegundos), () {
      _ocupado = false;
    });
  }

  static Route<void> _rutaInstantanea(Widget pantalla) {
    return PageRouteBuilder<void>(
      pageBuilder: (context, animation, secondaryAnimation) => pantalla,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
    );
  }

  // Abre una pantalla desde el inicio.
  static void abrir(BuildContext context, Widget pantalla) {
    if (_ocupado || herramientasVivas > 0) {
      return;
    }
    _bloquear();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (context) => pantalla),
    );
  }

  // Vuelve a la pantalla de inicio desde cualquier herramienta.
  static void irAInicio(BuildContext context) {
    if (_ocupado) {
      return;
    }
    _bloquear();
    Navigator.of(context).popUntil((ruta) => ruta.isFirst);
  }

  // Cambia de una herramienta a otra (Diseño, Programación por
  // bloques, Monitoreo) dejando solamente el inicio debajo.
  static Future<void> cambiarA(
      BuildContext context,
      Widget pantalla,
      ) async {
    if (_ocupado) {
      return;
    }
    _ocupado = true;
    final navigator = Navigator.of(context);
    try {
      // 1) Se elimina la pantalla actual y queda una en blanco.
      navigator.pushAndRemoveUntil(
        _rutaInstantanea(const _PantallaEnBlanco()),
            (ruta) => ruta.isFirst,
      );
      // 2) Se espera a que la pantalla anterior se destruya por
      //    completo antes de crear la nueva.
      await WidgetsBinding.instance.endOfFrame;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      // 3) Se abre la nueva pantalla.
      navigator.pushReplacement(_rutaInstantanea(pantalla));
    } finally {
      _bloquear(250);
    }
  }
}

// CÍRCULO DE ESTADO DE CONEXIÓN (verde = conectado, rojo = no)
class PuntoEstado extends StatelessWidget {
  final bool conectado;
  final double tamano;

  // true mientras se intenta reconectar (se muestra en naranja).
  final bool reconectando;

  const PuntoEstado({
    super.key,
    required this.conectado,
    this.tamano = 16,
    this.reconectando = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: tamano,
      height: tamano,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: conectado
            ? Colors.green
            : (reconectando ? Colors.orange : Colors.red),
      ),
    );
  }
}

class _PantallaEnBlanco extends StatelessWidget {
  const _PantallaEnBlanco();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(backgroundColor: Colors.white);
  }
}

// EJECUTOR GLOBAL
//
// Es quien "corre" el sistema (cables de Diseño y Conexiones y
// programa por bloques) y envía las órdenes al ESP32 por
// Bluetooth. Vive fuera de las pantallas, por lo que sigue
// funcionando sin importar la pantalla en la que esté el
// usuario.
//
//  - Comenzar / Parar: botón de Diseño y Conexiones.
//  - Las órdenes se envían en una cola (una cada 40 ms) para no
//    saturar al ESP32 cuando hay muchas salidas o muchos bloques.
//  - Si una orden no se confirma, se reenvía automáticamente.
class _OrdenEnviada {
  final bool valor;
  final DateTime enviadaEn;
  const _OrdenEnviada(this.valor, this.enviadaEn);
}

// Estado de ejecución de un TON o TOF. Se conserva por separado
// para cada instancia de bloque.
class _EstadoTemporizador {
  Stopwatch? relojConteo;
  bool? entradaAnterior;
  int transcurridoMs = 0;
  bool salida = false;
  int ultimaDecimaNotificada = -1;
  bool? ultimaSalidaNotificada;
}

// Fotografía de las conexiones del programa por bloques, para
// evaluar rápido aunque haya muchos bloques.
class _GrafoPrograma {
  final Map<String, ProgramBlockInstance> bloques = {};
  final Map<String, String> _origenes = {};

  _GrafoPrograma() {
    for (final b in _ProgrammingScreenState._bloquesColocados) {
      bloques[b.id] = b;
    }
    for (final c in _ProgrammingScreenState._flowController.connections) {
      if (!bloques.containsKey(c.sourceNodeId) ||
          !bloques.containsKey(c.targetNodeId)) {
        continue;
      }
      _origenes['${c.targetNodeId}|${c.targetPortId}'] = c.sourceNodeId;
    }
  }

  // Bloque que alimenta una entrada (null = sin cable).
  ProgramBlockInstance? origenDeEntrada(
      ProgramBlockInstance b,
      String puertoId,
      ) {
    final id = _origenes['${b.id}|$puertoId'];
    return id == null ? null : bloques[id];
  }
}

class EjecutorGlobal extends ChangeNotifier {
  EjecutorGlobal._();

  static final EjecutorGlobal instance = EjecutorGlobal._();

  final BluetoothManager bluetooth = BluetoothManager.instance;

  // Estado de los Switch/Botones virtuales (clave -> ON/OFF).
  final Map<String, bool> entradasVirtuales = {};

  // Estado independiente de cada instancia TON/TOF.
  final Map<String, _EstadoTemporizador> _estadosTemporizadores = {};

  // Salida Q de cada bloque Set-Reset (id del bloque -> ON/OFF).
  final Map<String, bool> _estadosSR = {};

  // Variables temporales del programa (clave 'VT1'... -> ON/OFF).
  // 'variablesTemporales' son los valores vigentes que leen los
  // bloques VT DI; los VT DO escriben en '_variablesTemporalesNuevas'
  // durante el ciclo y al terminar pasan a ser los vigentes. Así el
  // resultado no depende del orden en que se evalúan los bloques.
  final Map<String, bool> variablesTemporales = {};
  final Map<String, bool> _variablesTemporalesNuevas = {};

  bool estadoSR(String bloqueId) => _estadosSR[bloqueId] ?? false;

  bool valorVariableTemporal(String? clave) =>
      clave != null && (variablesTemporales[clave] ?? false);

  // Deja los Set-Reset y las variables temporales en OFF (al comenzar,
  // al parar o al perder la conexión).
  void _reiniciarMemoriaPrograma() {
    final hayDatos = _estadosSR.isNotEmpty ||
        variablesTemporales.isNotEmpty ||
        _variablesTemporalesNuevas.isNotEmpty;

    if (!hayDatos) return;

    final bloquesAfectados = _estadosSR.keys.toList();

    _estadosSR.clear();
    variablesTemporales.clear();
    _variablesTemporalesNuevas.clear();

    for (final id in bloquesAfectados) {
      _notificarBloqueTemporizador(id);
    }

    for (final b in _ProgrammingScreenState._bloquesColocados) {
      if (b.definition.esVariableTemporal) {
        _notificarBloqueTemporizador(b.id);
      }
    }
  }

  // Pasa los valores escritos por los VT DO a vigentes y avisa a los
  // bloques de las variables que cambiaron.
  void _confirmarVariablesTemporales() {
    final cambiadas = <String>{};

    final claves = <String>{
      ...variablesTemporales.keys,
      ..._variablesTemporalesNuevas.keys,
    };

    for (final clave in claves) {
      final antes = variablesTemporales[clave] ?? false;
      final despues = _variablesTemporalesNuevas[clave] ?? false;
      if (antes != despues) cambiadas.add(clave);
    }

    variablesTemporales
      ..clear()
      ..addAll(_variablesTemporalesNuevas);

    if (cambiadas.isEmpty) return;

    for (final b in _ProgrammingScreenState._bloquesColocados) {
      if (b.definition.esVariableTemporal &&
          b.varClave != null &&
          cambiadas.contains(b.varClave)) {
        _notificarBloqueTemporizador(b.id);
      }
    }
  }

  // true = el sistema está en marcha (botón Comenzar).
  bool corriendo = false;

  bool _inicializado = false;
  Timer? _timerEvaluacion;
  Timer? _timerCola;

  // Órdenes pendientes ('modulo|puerto' -> valor deseado).
  final Map<String, bool> _cola = {};

  // Última orden enviada a cada salida.
  final Map<String, _OrdenEnviada> _ultimoEnviado = {};

  // Salidas que ha manejado el sistema (se apagan al parar).
  final Set<String> _salidasControladas = {};

  static const Duration _intervaloEvaluacion =
  Duration(milliseconds: 250);
  static const Duration _intervaloEnvio =
  Duration(milliseconds: 40);
  static const Duration _tiempoReintento =
  Duration(milliseconds: 800);

  // Texto mostrado encima del bloque TON/TOF.
  String textoCuentaTemporizador(String bloqueId) {
    final estado = _estadosTemporizadores[bloqueId];
    final segundos = (estado?.transcurridoMs ?? 0) / 1000.0;
    return segundos.toStringAsFixed(1);
  }

  // Reinicia un temporizador cuando se cambia su tiempo configurado.
  void reiniciarTemporizador(String bloqueId) {
    _estadosTemporizadores.remove(bloqueId)?.relojConteo?.stop();
    _notificarBloqueTemporizador(bloqueId);
  }

  // Detener el programa deja todos los temporizadores en cero.
  void _reiniciarTemporizadores() {
    if (_estadosTemporizadores.isEmpty) return;
    final ids = _estadosTemporizadores.keys.toList();
    for (final id in ids) {
      _estadosTemporizadores.remove(id)?.relojConteo?.stop();
      _notificarBloqueTemporizador(id);
    }
  }

  // Solicita al NodeFlow reconstruir únicamente el bloque indicado.
  void _notificarBloqueTemporizador(String bloqueId) {
    try {
      _ProgrammingScreenState._flowController.notifyNodeDataChanged(bloqueId);
    } catch (_) {
      // Puede ocurrir si el bloque se acaba de eliminar o la pantalla
      // todavía no ha terminado de inicializar su controlador.
    }
  }

  // Evalúa la temporización y devuelve el estado de su salida digital.
  bool _evaluarTemporizador(ProgramBlockInstance bloque, bool entrada) {
    final estado = _estadosTemporizadores.putIfAbsent(
      bloque.id,
          () => _EstadoTemporizador(),
    );

    final tiempoConfigurado = bloque.tiempoSegundos;
    if (tiempoConfigurado == null ||
        !tiempoConfigurado.isFinite ||
        tiempoConfigurado < 1 ||
        tiempoConfigurado > 20) {
      final cambio = estado.transcurridoMs != 0 || estado.salida;
      estado.relojConteo?.stop();
      estado
        ..relojConteo = null
        ..entradaAnterior = entrada
        ..transcurridoMs = 0
        ..salida = false;
      if (cambio) _notificarBloqueTemporizador(bloque.id);
      return false;
    }

    final limiteMs = (tiempoConfigurado * 1000).round();
    final entradaAnterior = estado.entradaAnterior;

    if (bloque.definition.id == 'TON') {
      // TON: cuenta mientras la entrada permanezca en ON. Al pasar
      // a OFF, reinicia inmediatamente el tiempo y la salida.
      if (!entrada) {
        estado.relojConteo?.stop();
        estado
          ..relojConteo = null
          ..transcurridoMs = 0
          ..salida = false;
      } else {
        estado.relojConteo ??= Stopwatch()..start();
        if (!estado.relojConteo!.isRunning &&
            estado.transcurridoMs < limiteMs) {
          estado.relojConteo!.start();
        }
        estado.transcurridoMs = estado.relojConteo!
            .elapsedMilliseconds
            .clamp(0, limiteMs)
            .toInt();
        estado.salida = estado.transcurridoMs >= limiteMs;
        if (estado.salida) estado.relojConteo!.stop();
      }
    } else {
      // TOF: la salida se activa inmediatamente con la entrada ON.
      // Cuando la entrada cae a OFF, mantiene la salida durante PT.
      if (entrada) {
        estado.relojConteo?.stop();
        estado
          ..relojConteo = null
          ..transcurridoMs = 0
          ..salida = true;
      } else if (entradaAnterior == true) {
        // Flanco descendente: comienza el retardo a la desconexión.
        estado.relojConteo = Stopwatch()..start();
        estado
          ..transcurridoMs = 0
          ..salida = true;
      } else if (estado.relojConteo != null) {
        final transcurrido = estado.relojConteo!
            .elapsedMilliseconds
            .clamp(0, limiteMs)
            .toInt();
        estado.transcurridoMs = transcurrido;
        estado.salida = transcurrido < limiteMs;
        if (!estado.salida) estado.relojConteo!.stop();
      } else {
        // Si el programa arranca con la entrada en OFF, no se inicia
        // un retardo hasta que exista primero un flanco ON -> OFF.
        estado
          ..transcurridoMs = 0
          ..salida = false;
      }
    }

    estado.entradaAnterior = entrada;

    // La pantalla muestra décimas de segundo. Solo se reconstruye el
    // nodo cuando cambia la cifra mostrada o el estado de su salida.
    final decimaActual = (estado.transcurridoMs / 100).floor();
    if (decimaActual != estado.ultimaDecimaNotificada ||
        estado.salida != estado.ultimaSalidaNotificada) {
      estado
        ..ultimaDecimaNotificada = decimaActual
        ..ultimaSalidaNotificada = estado.salida;
      _notificarBloqueTemporizador(bloque.id);
    }

    return estado.salida;
  }

  // Se llama una sola vez al iniciar la app.
  void inicializar() {
    if (_inicializado) {
      return;
    }
    _inicializado = true;
    bluetooth.addListener(_alCambiarBluetooth);
  }

  void _alCambiarBluetooth() {
    if (corriendo) {
      _evaluar();
    }
    notifyListeners();
  }

  // COMENZAR / PARAR
  // Devuelve un mensaje de error o null si todo salió bien.
  String? iniciar() {
    if (!bluetooth.conectado) {
      return 'Error: El dispositivo no está conectado';
    }
    if (corriendo) {
      return null;
    }
    corriendo = true;
    _reiniciarTemporizadores();
    _reiniciarMemoriaPrograma();
    _cola.clear();
    _ultimoEnviado.clear();
    _salidasControladas.clear();
    _timerEvaluacion?.cancel();
    _timerEvaluacion = Timer.periodic(
      _intervaloEvaluacion,
          (_) => _evaluar(),
    );
    _evaluar();
    notifyListeners();
    return null;
  }

  Future<void> detener() async {
    if (!corriendo) {
      return;
    }
    corriendo = false;
    _timerEvaluacion?.cancel();
    _reiniciarTemporizadores();
    _reiniciarMemoriaPrograma();
    _timerEvaluacion = null;
    _cola.clear();
    _ultimoEnviado.clear();

    // Al parar se apagan las salidas que manejaba el sistema.
    if (bluetooth.conectado) {
      for (final clave in _salidasControladas) {
        final partes = clave.split('|');
        final m = int.tryParse(partes[0]);
        final p = int.tryParse(partes[1]);
        if (m == null || p == null) continue;
        if (m < 1 || m > bluetooth.modulos.length) continue;
        final modulo = bluetooth.modulos[m - 1];
        if (!modulo.conectado || p < 1 || p > modulo.valores.length) {
          continue;
        }
        if (modulo.valores[p - 1] >= 0.5) {
          _cola[clave] = false;
        }
      }
      _arrancarCola();
    }
    _salidasControladas.clear();
    notifyListeners();
  }

  // RESTABLECER TODO (botón de la pantalla de inicio)
  // Detiene el sistema (apagando las salidas que controlaba) y
  // deja los Switch/Botones virtuales y los temporizadores en cero.
  void restablecerTodo() {
    unawaited(detener());
    entradasVirtuales.clear();
    _reiniciarTemporizadores();
    _reiniciarMemoriaPrograma();
    _estadosTemporizadores.clear();
    notifyListeners();
  }

  // SWITCH / BOTÓN VIRTUAL
  void cambiarEntradaVirtual(String clave, bool encendido) {
    entradasVirtuales[clave] = encendido;
    if (corriendo) {
      _evaluar();
    }
    notifyListeners();
  }

  // LECTURA DE ESTADOS
  // Valor actual de un puerto de un módulo (null = sin datos).
  double? valorFisico(AsignacionPin a) {
    if (!bluetooth.conectado) return null;
    if (a.modulo < 1 || a.modulo > bluetooth.modulos.length) {
      return null;
    }
    final modulo = bluetooth.modulos[a.modulo - 1];
    if (!modulo.conectado) return null;
    if (a.puerto < 1 || a.puerto > modulo.valores.length) {
      return null;
    }
    if (!modulo.puertoHabilitado(a.puerto)) return null;
    return modulo.valores[a.puerto - 1];
  }

  // Texto de la medida analógica de un componente (por ejemplo
  // "1.23 bar"). Devuelve null si el componente no tiene salida
  // analógica, y "--" si todavía no hay dato.
  String? textoMedidaAnalogica(PlacedComponent comp) {
    for (final pin in comp.outputs) {
      if (pin.type != PinType.analogOutput) continue;

      final asignacion = comp.asignaciones[pin.id];
      final voltaje =
      asignacion == null ? null : valorFisico(asignacion);

      if (voltaje == null) return '--';

      if (comp.component.id == kIdSensorPresion) {
        return '${comp.presionDe(voltaje).toStringAsFixed(2)} bar';
      }

      return '${voltaje.toStringAsFixed(2)} V';
    }
    return null;
  }

  // Componente con salida analógica (p. ej. el sensor de presión)
  // asignado a ese puerto, o null si no hay ninguno.
  PlacedComponent? componenteAnalogicoEnPuerto(int modulo, int puerto) {
    for (final comp in _DesignScreenState._componentesPersistentes) {
      for (final pin in comp.outputs) {
        if (pin.type != PinType.analogOutput) continue;
        final a = comp.asignaciones[pin.id];
        if (a != null && a.modulo == modulo && a.puerto == puerto) {
          return comp;
        }
      }
    }
    return null;
  }

  // Unidad del valor final de un puerto: 'bar' si tiene el sensor de
  // presión, 'V' en los demás casos.
  String unidadDePuerto(int modulo, int puerto) {
    return componenteAnalogicoEnPuerto(modulo, puerto)?.unidadMedida ??
        'V';
  }

  // Valor FINAL de un puerto analógico (no el voltaje de la app):
  // si el puerto tiene el sensor de presión, devuelve bares usando su
  // calibración. Devuelve null si no hay lectura.
  double? valorFinalDePuerto(int modulo, int puerto) {
    final voltaje = valorFisico(
      AsignacionPin(modulo: modulo, puerto: puerto),
    );
    if (voltaje == null) return null;

    final comp = componenteAnalogicoEnPuerto(modulo, puerto);
    return comp == null ? voltaje : comp.convertirMedida(voltaje);
  }

  // Estado digital de un pin (físico o virtual).
  bool estadoDigitalDe(PlacedComponent comp, String pinId) {
    final asignacion = comp.asignaciones[pinId];
    if (asignacion != null) {
      return (valorFisico(asignacion) ?? 0) >= 0.5;
    }
    return entradasVirtuales['${comp.instanceId}|$pinId'] ?? false;
  }

  // Estado de un pin virtual de entrada (LED): sigue al bloque V DO
  // del programa o al cable de Diseño y Conexiones.
  bool estadoEntradaVirtual(PlacedComponent comp, PinModel pin) {
    if (!corriendo) return false;
    final clave = '${comp.instanceId}|${pin.id}';
    final grafo = _GrafoPrograma();
    for (final b in grafo.bloques.values) {
      if (b.definition.id == 'V_DO' &&
          b.varClave == clave &&
          grafo.origenDeEntrada(b, 'in_1') != null) {
        return _evaluarBloque(
          grafo,
          b,
          <String, bool>{},
          <String>{},
        );
      }
    }
    for (final c in _DesignScreenState._flowController.connections) {
      if (c.targetNodeId != comp.instanceId ||
          c.targetPortId != pin.id) {
        continue;
      }
      for (final origen in _DesignScreenState._componentesPersistentes) {
        if (origen.instanceId == c.sourceNodeId) {
          return estadoDigitalDe(origen, c.sourcePortId);
        }
      }
    }
    return false;
  }

  bool estadoSalidaVirtual(VariableMonitoreo v) {
    if (v.componente == null || v.pin == null) return false;
    return estadoEntradaVirtual(v.componente!, v.pin!);
  }

  // ON/OFF de un componente colocado en Diseño y Conexiones.
  bool estadoComponente(PlacedComponent comp) {
    final pines = <PinModel>[...comp.inputs, ...comp.outputs];
    for (final pin in pines) {
      if (pin.type != PinType.digitalInput &&
          pin.type != PinType.digitalOutput) {
        continue;
      }
      final asignacion = comp.asignaciones[pin.id];
      if (asignacion != null) {
        if ((valorFisico(asignacion) ?? 0) >= 0.5) return true;
        continue;
      }
      if (comp.component.category != 'Otros') continue;
      if (pin.type == PinType.digitalOutput) {
        // Switch / Botón virtual.
        if (entradasVirtuales['${comp.instanceId}|${pin.id}'] ?? false) {
          return true;
        }
      } else {
        // LED virtual.
        if (estadoEntradaVirtual(comp, pin)) return true;
      }
    }
    return false;
  }

  // EVALUACIÓN DEL PROGRAMA POR BLOQUES
  //
  // Se evalúan DI, V DI, AND, OR, NOT, XOR, NAND, NOR, Set-Reset,
  // VT DI, VT DO, TON, TOF, DO y V DO. Las comparaciones >= y < leen un bloque AI y usan
  // el valor final, por ejemplo bar.
  bool _entradaBloque(
      _GrafoPrograma g,
      ProgramBlockInstance b,
      String puertoId,
      Map<String, bool> memo,
      Set<String> pila,
      ) {
    final origen = g.origenDeEntrada(b, puertoId);
    if (origen == null) return false;
    return _evaluarBloque(g, origen, memo, pila);
  }

  // Valor de una entrada digital física asignada a un bloque DI.
  bool _leerDIProgramado(ProgramBlockInstance b) {
    if (!bluetooth.conectado || !b.asignado) return false;
    if (b.modulo! < 1 || b.modulo! > bluetooth.modulos.length) {
      return false;
    }
    final modulo = bluetooth.modulos[b.modulo! - 1];
    if (!modulo.conectado || modulo.tipo != 'DI') return false;
    if (b.puerto! < 1 || b.puerto! > modulo.valores.length) {
      return false;
    }
    if (!modulo.puertoHabilitado(b.puerto!)) return false;
    return modulo.valores[b.puerto! - 1] >= 0.5;
  }

  // Valor final (bar, V...) que entrega un bloque AI asignado.
  double? _valorAnalogicoBloque(ProgramBlockInstance b) {
    if (b.definition.id != 'IN_AI' || !b.asignado) return null;
    if (!bluetooth.conectado) return null;
    if (b.modulo! < 1 || b.modulo! > bluetooth.modulos.length) {
      return null;
    }
    final modulo = bluetooth.modulos[b.modulo! - 1];
    if (!modulo.conectado || modulo.tipo != 'AI') return null;
    if (b.puerto! < 1 || b.puerto! > modulo.valores.length) return null;
    if (!modulo.puertoHabilitado(b.puerto!)) return null;
    return valorFinalDePuerto(b.modulo!, b.puerto!);
  }

  bool _evaluarBloque(
      _GrafoPrograma g,
      ProgramBlockInstance b,
      Map<String, bool> memo,
      Set<String> pila,
      ) {
    final guardado = memo[b.id];
    if (guardado != null) return guardado;

    // Protección contra lazos (cables en círculo). Un Set-Reset dentro
    // de un lazo entrega su salida anterior (así puede realimentarse).
    if (pila.contains(b.id)) {
      return b.definition.id == 'SR' ? (_estadosSR[b.id] ?? false) : false;
    }
    pila.add(b.id);

    final id = b.definition.id;
    bool r = false;

    if (id == 'IN_DI') {
      r = _leerDIProgramado(b);
    } else if (id == 'V_DI') {
      r = b.varClave != null && (entradasVirtuales[b.varClave!] ?? false);
    } else if (id == 'NOT') {
      r = !_entradaBloque(g, b, 'in_1', memo, pila);
    } else if (id == 'OUT_DO' || id == 'V_DO') {
      r = _entradaBloque(g, b, 'in_1', memo, pila);
    } else if (id == 'AND' ||
        id == 'OR' ||
        id == 'XOR' ||
        id == 'NAND' ||
        id == 'NOR') {
      final a = _entradaBloque(g, b, 'in_1', memo, pila);
      final c = _entradaBloque(g, b, 'in_2', memo, pila);
      if (id == 'AND') r = a && c;
      if (id == 'OR') r = a || c;
      if (id == 'XOR') r = a != c;
      if (id == 'NAND') r = !(a && c);
      if (id == 'NOR') r = !(a || c);
    } else if (id == 'MAYOR_IGUAL' || id == 'MENOR') {
      // Comparación con el valor FINAL (por ejemplo bar para el
      // sensor de presión) y el valor configurado en el bloque.
      final origen = g.origenDeEntrada(b, 'in_1');
      final valor = origen == null ? null : _valorAnalogicoBloque(origen);
      if (valor != null && b.umbral != null) {
        r = id == 'MAYOR_IGUAL' ? valor >= b.umbral! : valor < b.umbral!;
      }
    } else if (id == 'TON' || id == 'TOF') {
      final entrada = _entradaBloque(g, b, 'in_1', memo, pila);
      r = _evaluarTemporizador(b, entrada);
    } else if (id == 'SR') {
      // Set-Reset: SET (in_1) activa Q y RESET (in_2) la apaga.
      // Si llegan los dos a la vez, domina RESET.
      final set = _entradaBloque(g, b, 'in_1', memo, pila);
      final reset = _entradaBloque(g, b, 'in_2', memo, pila);
      final anterior = _estadosSR[b.id] ?? false;
      r = reset ? false : (set ? true : anterior);
      _estadosSR[b.id] = r;
      if (r != anterior) _notificarBloqueTemporizador(b.id);
    } else if (id == 'VT_DI') {
      // Variable temporal de entrada: entrega el valor vigente.
      r = valorVariableTemporal(b.varClave);
    } else if (id == 'VT_DO') {
      // Variable temporal de salida: guarda su entrada en la variable
      // (si varios VT DO usan la misma, queda ON si alguno entrega ON).
      r = _entradaBloque(g, b, 'in_1', memo, pila);
      if (b.varClave != null && g.origenDeEntrada(b, 'in_1') != null) {
        _variablesTemporalesNuevas[b.varClave!] =
            (_variablesTemporalesNuevas[b.varClave!] ?? false) || r;
      }
    }

    pila.remove(b.id);
    memo[b.id] = r;
    return r;
  }

  // CICLO PRINCIPAL
  void _evaluar() {
    if (!corriendo) return;
    if (!bluetooth.conectado) {
      _cola.clear();
      _ultimoEnviado.clear();
      _reiniciarTemporizadores();
      _reiniciarMemoriaPrograma();
      return;
    }
    try {
      final grafo = _GrafoPrograma();
      final reservadas = _ejecutarPrograma(grafo);
      _sincronizarSalidas(reservadas);
    } catch (e) {
      print('ERROR EJECUTOR: $e');
    }
  }

  // Envía a los módulos DO el resultado de cada bloque DO asignado.
  // Devuelve las salidas que maneja el programa.
  Set<String> _ejecutarPrograma(_GrafoPrograma g) {
    final reservadas = <String>{};
    final memo = <String, bool>{};

    // Elimina estados de temporizadores cuyos bloques ya no existen.
    final temporizadoresPresentes = g.bloques.values
        .where((b) => b.definition.id == 'TON' || b.definition.id == 'TOF')
        .map((b) => b.id)
        .toSet();
    final temporizadoresEliminados = _estadosTemporizadores.keys
        .where((id) => !temporizadoresPresentes.contains(id))
        .toList();
    for (final id in temporizadoresEliminados) {
      _estadosTemporizadores.remove(id)?.relojConteo?.stop();
    }

    // Elimina estados de Set-Reset cuyos bloques ya no existen.
    _estadosSR.removeWhere(
          (id, _) => !g.bloques.containsKey(id),
    );

    // Ejecuta en cada ciclo los bloques con memoria o con efecto
    // (TON, TOF, Set-Reset y VT DO), incluso si su salida aún no está
    // conectada a un bloque DO.
    _variablesTemporalesNuevas.clear();

    for (final bloque in g.bloques.values) {
      final idBloque = bloque.definition.id;
      if (idBloque == 'TON' ||
          idBloque == 'TOF' ||
          idBloque == 'SR' ||
          idBloque == 'VT_DO') {
        _evaluarBloque(g, bloque, memo, <String>{});
      }
    }

    _confirmarVariablesTemporales();

    // Agrupa los bloques DO que comparten una misma salida física.
    // Si varias instancias DO controlan el mismo puerto, se aplica OR:
    // el puerto queda ON cuando al menos uno de los bloques conectados
    // entrega ON; solo queda OFF cuando todos entregan OFF. Así se evita
    // enviar órdenes opuestas repetidamente al mismo pin.
    final salidasPorPuerto = <String, bool>{};

    for (final b in g.bloques.values) {
      if (b.definition.id != 'OUT_DO' || !b.asignado) continue;

      // Sin cable en su entrada: no se toca la salida desde este bloque.
      if (g.origenDeEntrada(b, 'in_1') == null) continue;

      if (b.modulo! < 1 || b.modulo! > bluetooth.modulos.length) {
        continue;
      }
      final modulo = bluetooth.modulos[b.modulo! - 1];
      if (!modulo.conectado || modulo.tipo != 'DO') continue;
      if (b.puerto! < 1 || b.puerto! > modulo.valores.length) {
        continue;
      }
      if (!modulo.puertoHabilitado(b.puerto!)) continue;

      final clave = '${b.modulo}|${b.puerto}';
      reservadas.add(clave);

      final deseado = _evaluarBloque(g, b, memo, <String>{});
      salidasPorPuerto.update(
        clave,
            (anterior) => anterior || deseado,
        ifAbsent: () => deseado,
      );
    }

    for (final entrada in salidasPorPuerto.entries) {
      final partes = entrada.key.split('|');
      final modulo = int.tryParse(partes[0]);
      final puerto = int.tryParse(partes[1]);
      if (modulo == null || puerto == null) continue;
      _pedirSalida(modulo, puerto, entrada.value);
    }

    return reservadas;
  }

  // Recorre los cables de Diseño y Conexiones. Si el destino es un
  // pin asignado a un puerto de un módulo DO, le envía el estado
  // del origen (Switch/Botón virtual o entrada física).
  void _sincronizarSalidas(Set<String> reservadas) {
    for (final c in _DesignScreenState._flowController.connections) {
      PlacedComponent? origen;
      PlacedComponent? destino;
      for (final comp in _DesignScreenState._componentesPersistentes) {
        if (comp.instanceId == c.sourceNodeId) origen = comp;
        if (comp.instanceId == c.targetNodeId) destino = comp;
      }
      if (origen == null || destino == null) continue;

      final asigDestino = destino.asignaciones[c.targetPortId];
      if (asigDestino == null) continue;

      final asigOrigen = origen.asignaciones[c.sourcePortId];
      if (asigOrigen != null && valorFisico(asigOrigen) == null) {
        // Origen físico sin datos válidos.
        continue;
      }

      if (asigDestino.modulo < 1 ||
          asigDestino.modulo > bluetooth.modulos.length) {
        continue;
      }
      final modulo = bluetooth.modulos[asigDestino.modulo - 1];
      if (!modulo.conectado || modulo.tipo != 'DO') continue;
      if (asigDestino.puerto < 1 ||
          asigDestino.puerto > modulo.valores.length) {
        continue;
      }
      if (!modulo.puertoHabilitado(asigDestino.puerto)) continue;

      final clave = '${asigDestino.modulo}|${asigDestino.puerto}';

      // Si el programa por bloques maneja esa salida, tiene prioridad.
      if (reservadas.contains(clave)) continue;

      final deseado = estadoDigitalDe(origen, c.sourcePortId);
      _pedirSalida(asigDestino.modulo, asigDestino.puerto, deseado);
    }
  }

  // COLA DE ÓRDENES AL ESP32
  void _pedirSalida(int m, int p, bool deseado) {
    final modulo = bluetooth.modulos[m - 1];
    if (!modulo.puertoHabilitado(p)) return;
    final clave = '$m|$p';
    _salidasControladas.add(clave);

    final actual = modulo.valores[p - 1] >= 0.5;
    if (actual == deseado) {
      // Ya está como se desea: no hay nada que enviar.
      _ultimoEnviado.remove(clave);
      _cola.remove(clave);
      return;
    }

    // Se espera la confirmación del ESP32; si no llega, se reenvía.
    final previa = _ultimoEnviado[clave];
    if (previa != null &&
        previa.valor == deseado &&
        DateTime.now().difference(previa.enviadaEn) < _tiempoReintento) {
      return;
    }

    if (_cola[clave] == deseado) return;
    _cola[clave] = deseado;
    _arrancarCola();
  }

  // Arranca el temporizador que envía las órdenes pendientes de la cola, una cada 40 ms.
  void _arrancarCola() {
    _timerCola ??= Timer.periodic(
      _intervaloEnvio,
          (_) => _enviarSiguiente(),
    );
  }

  // Toma la siguiente orden de la cola y la envía al ESP32. Si una orden no se confirma en el tiempo de reintento, se vuelve a enviar.
  void _enviarSiguiente() {
    if (!bluetooth.conectado) {
      _cola.clear();
    }
    if (_cola.isEmpty) {
      _timerCola?.cancel();
      _timerCola = null;
      return;
    }
    final clave = _cola.keys.first;
    final valor = _cola.remove(clave) ?? false;
    final partes = clave.split('|');
    final m = int.tryParse(partes[0]);
    final p = int.tryParse(partes[1]);
    if (m == null || p == null) return;

    _ultimoEnviado[clave] = _OrdenEnviada(valor, DateTime.now());
    bluetooth.cambiarPinDigital(m, p, valor).catchError((Object e) {
      print('ERROR AL ENVIAR ORDEN: $e');
    });
  }
}

// COMPATIBILIDAD ENTRE DISEÑO Y CONEXIONES Y PROGRAMACIÓN
//
// Una conexión física entre dos puertos (por ejemplo Módulo 1
// Puerto 1 -> Módulo 2 Puerto 2) no puede existir a la vez en
// Diseño y Conexiones y en la Programación por bloques (ni
// directamente ni pasando por bloques como NOT, AND, etc.),
// porque el sistema no funcionaría. La reutilización de un mismo
// DI entre varios bloques DI o de un DO entre varios bloques DO del
// propio programa sí está permitida.
//
// Devuelve un mensaje si hay conflicto, o null si todo está bien.
// Los parámetros opcionales permiten probar una conexión nueva
// antes de crearla.
String? conflictoDisenoProgramacion({PlacedComponent? disenoOrigen, String? disenoOrigenPin, PlacedComponent? disenoDestino, String? disenoDestinoPin, ProgramBlockInstance? programaOrigen, ProgramBlockInstance? programaDestino,}) {
  // CABLES DE DISEÑO Y CONEXIONES
  final componentes = <String, PlacedComponent>{
    for (final c in _DesignScreenState._componentesPersistentes)
      c.instanceId: c,
  };
  // Guarda los cables del diseño que unen dos puertos físicos (formato módulo:puerto>módulo:puerto) junto con un texto para el mensaje de error.
  final paresDiseno = <String, String>{};

  // Registra un cable del diseño, pero solo si sus dos pines tienen un puerto físico asignado.
  void agregarCable(
      PlacedComponent? o,
      String? po,
      PlacedComponent? d,
      String? pd,
      ) {
    if (o == null || d == null || po == null || pd == null) return;
    final ao = o.asignaciones[po];
    final ad = d.asignaciones[pd];
    if (ao == null || ad == null) return;
    paresDiseno['${ao.modulo}:${ao.puerto}>${ad.modulo}:${ad.puerto}'] =
    'Módulo ${ao.modulo} Puerto ${ao.puerto} → '
        'Módulo ${ad.modulo} Puerto ${ad.puerto}';
  }

  // Registra todos los cables que ya existen en Diseño y Conexiones.
  for (final c in _DesignScreenState._flowController.connections) {
    agregarCable(
      componentes[c.sourceNodeId],
      c.sourcePortId,
      componentes[c.targetNodeId],
      c.targetPortId,
    );
  }
  // Registra también el cable que se está intentando crear en este momento.
  agregarCable(
    disenoOrigen,
    disenoOrigenPin,
    disenoDestino,
    disenoDestinoPin,
  );

  // Si no hay cables físicos en el diseño, no hay conflicto posible.
  if (paresDiseno.isEmpty) return null;

  // CONEXIONES DEL PROGRAMA
  final bloques = <String, ProgramBlockInstance>{
    for (final b in _ProgrammingScreenState._bloquesColocados)
      if (b.espejoDe == null) b.id: b,
  };
  // destino -> lista de bloques que lo alimentan
  final alimentadores = <String, List<String>>{};

  // Registra que un bloque alimenta a otro.
  void agregarEnlace(String origen, String destino) {
    alimentadores.putIfAbsent(destino, () => <String>[]).add(origen);
  }

  // Registra todos los cables que ya existen en Programación por bloques.
  for (final c in _ProgrammingScreenState._flowController.connections) {
    if (bloques.containsKey(c.sourceNodeId) &&
        bloques.containsKey(c.targetNodeId)) {
      agregarEnlace(c.sourceNodeId, c.targetNodeId);
    }
  }
  // Registra también el cable de programación que se está intentando crear.
  if (programaOrigen != null && programaDestino != null) {
    agregarEnlace(programaOrigen.id, programaDestino.id);
  }

  // Por cada salida DO asignada se buscan (hacia atrás) las
  // entradas DI asignadas que la alimentan.
  for (final salida in bloques.values) {
    if (salida.definition.id != 'OUT_DO' || !salida.asignado) continue;

    final visitados = <String>{};
    final pendientes = <String>[salida.id];
    while (pendientes.isNotEmpty) {
      final id = pendientes.removeLast();
      if (!visitados.add(id)) continue;
      final b = bloques[id];
      if (b == null) continue;

      // Si llega a una entrada DI asignada y ese mismo cable ya existe en el diseño, hay un conflicto.
      if (b.definition.id == 'IN_DI' && b.asignado) {
        final clave =
            '${b.modulo}:${b.puerto}>${salida.modulo}:${salida.puerto}';
        final texto = paresDiseno[clave];
        if (texto != null) {
          return 'Conexión incompatible: $texto ya está conectado en '
              'Diseño y Conexiones, por lo que no puede conectarse '
              'también en la programación por bloques.';
        }
      }
      pendientes.addAll(alimentadores[id] ?? const <String>[]);
    }
  }
  return null;
}

// Widget raíz de la aplicación: define el tema general y la pantalla con la que arranca.
class AutomatizacionApp extends StatelessWidget {
  const AutomatizacionApp({super.key});

  // Permite mostrar avisos (por ejemplo "Reconectando...") sin
  // importar en qué pantalla esté el usuario.
  static final GlobalKey<ScaffoldMessengerState> messengerKey =
  GlobalKey<ScaffoldMessengerState>();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      scaffoldMessengerKey: messengerKey,
      debugShowCheckedModeBanner: false,
      title: 'Sistema de Automatización',
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: 'Arial',
      ),
      home: const HomeScreen(),
    );
  }
}

// Funciones para adaptar tamaños a la pantalla del dispositivo, así la interfaz se ve parecida en cualquier tablet o teléfono.
class Responsive {
  // Ancho actual de la pantalla.
  static double width(BuildContext context) {
    return MediaQuery.of(context).size.width;
  }

  // 2560 px es el ancho de diseño de la tablet
  static double scale(BuildContext context) {
    return width(context) / 2560.0;
  }

  // Escala un valor según el ancho de la pantalla.
  static double w(BuildContext context, double value) {
    return value * scale(context);
  }
}


// CABECERA DE CADA PÁGINA

// Barra superior que se repite en las pantallas: título, botón de volver, ajustes, salir y restablecer.
class AppHeader extends StatelessWidget {
  final String title;
  final VoidCallback? onBack;
  final bool showSettings;
  final bool showExit;

  // Si no es null (y showSettings es true), se muestra un botón para
  // restablecer a la izquierda del engranaje de Ajustes.
  final VoidCallback? onReset;

  const AppHeader({
    super.key,
    required this.title,
    this.onBack,
    this.showSettings = false,
    this.showExit = false,
    this.onReset,
  });

  @override
  // Construye la barra superior con sus elementos.
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    // Altura proporcional a la pantalla
    final headerHeight = size.height * 0.105;

    // Límites para evitar que sea demasiado grande o pequeña
    final finalHeaderHeight =
    headerHeight.clamp(65.0, 110.0);

    final iconSize =
    (finalHeaderHeight * 0.50).clamp(30.0, 55.0);

    final titleSize =
    (finalHeaderHeight * 0.30).clamp(18.0, 32.0);

    final horizontalPadding =
    (size.width * 0.015).clamp(12.0, 30.0);

    // Con el botón de restablecer, el lado derecho necesita el doble
    // de espacio; el izquierdo se iguala para que el título quede
    // centrado.
    final anchoLado = (size.width * 0.04).clamp(55.0, 100.0);

    final anchoLados =
    (showSettings && onReset != null) ? anchoLado * 2 : anchoLado;

    return Container(
      height: finalHeaderHeight,

      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: Colors.black,
            width: 1.5,
          ),
        ),
      ),

      child: Row(
        children: [

          // BOTÓN IZQUIERDO
          SizedBox(
            width: anchoLados,

            child: Align(
              alignment: Alignment.centerLeft,

              child: IconButton(
                iconSize: iconSize,

                padding: EdgeInsets.only(
                  left: horizontalPadding,
                ),

                icon: Icon(
                  showExit
                      ? Icons.logout
                      : Icons.arrow_back,

                  color: Colors.black,
                ),

                onPressed: onBack ??
                    (showExit
                        ? () {
                      SystemNavigator.pop();
                    }
                        : null),
              ),
            ),
          ),

          // TÍTULO
          Expanded(
            child: Center(
              child: Text(
                title,

                textAlign: TextAlign.center,

                style: TextStyle(
                  fontSize: titleSize,
                  fontWeight: FontWeight.w500,
                  color: Colors.black,
                ),
              ),
            ),
          ),

          // ESPACIO DERECHO
          SizedBox(
            width: anchoLados,

            child: showSettings
                ? Row(
              mainAxisAlignment: MainAxisAlignment.end,

              children: [

                if (onReset != null)
                  IconButton(
                    iconSize: iconSize,

                    tooltip: 'Restablecer todo',

                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                    ),

                    icon: const Icon(
                      Icons.restart_alt,
                      color: Colors.black,
                    ),

                    onPressed: onReset,
                  ),

                IconButton(
                  iconSize: iconSize,

                  padding: EdgeInsets.only(
                    right: horizontalPadding,
                  ),

                  icon: const Icon(
                    Icons.settings_outlined,
                    color: Colors.black,
                  ),

                  onPressed: () {
                    AppNav.abrir(
                      context,
                      const AjustesScreen(),
                    );
                  },
                ),
              ],
            )
                : null,
          ),
        ],
      ),
    );
  }
}


// PANTALLA DE INICIO V2


// Pantalla de inicio: muestra los botones para entrar a cada herramienta de la app.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  // Construye la pantalla de inicio.
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            // CABECERA
            AnimatedBuilder(
              animation: AjustesApp.instance,
              builder: (context, _) {
                return AppHeader(
                  title:
                  'Bienvenido, ${AjustesApp.instance.nombreUsuario}',
                  showExit: true,
                  showSettings: true,
                  onReset: () => confirmarRestablecerTodo(context),
                );
              },
            ),

            // BOTONES PRINCIPALES
            Expanded(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: Responsive.w(context, 45),
                    vertical: Responsive.w(context, 35),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // PRIMERA FILA
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // BLUETOOTH
                          HomeButton(
                            icon: Icons.bluetooth,
                            label: 'Bluetooth',
                            onPressed: () {
                              AppNav.abrir(
                                context,
                                const BluetoothScreen(),
                              );
                            },
                          ),

                          SizedBox(
                            width: Responsive.w(context, 80),
                          ),

                          // PRUEBA DE PINES
                          HomeButton(
                            icon: Icons.settings_input_component,
                            label: 'Prueba de pines',
                            onPressed: () {
                              AppNav.abrir(
                                context,
                                const PinTestScreen(),
                              );
                            },
                          ),

                          SizedBox(
                            width: Responsive.w(context, 80),
                          ),

                          // ESCANEAR QR
                          HomeButton(
                            icon: Icons.qr_code_2,
                            label: 'Escanear QR',
                            onPressed: () {
                              AppNav.abrir(
                                context,
                                const QRScannerScreen(),
                              );
                            },
                          ),
                        ],
                      ),

                      SizedBox(
                        height: Responsive.w(context, 55),
                      ),

                      // SEGUNDA FILA
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // DISEÑO Y CONEXIONES
                          HomeButton(
                            icon: Icons.touch_app_outlined,
                            label: 'Diseño y conexiones',
                            onPressed: () {
                              AppNav.abrir(
                                context,
                                const DesignScreen(),
                              );
                            },
                          ),

                          SizedBox(
                            width: Responsive.w(context, 80),
                          ),

                          // PROGRAMACIÓN POR BLOQUES
                          HomeButton(
                            icon: Icons.code,
                            label: 'Programación por bloques',
                            onPressed: () {
                              AppNav.abrir(
                                context,
                                const ProgrammingScreen(),
                              );
                            },
                          ),

                          SizedBox(
                            width: Responsive.w(context, 80),
                          ),

                          // MONITOREO
                          HomeButton(
                            icon: Icons.monitor_heart_outlined,
                            label: 'Monitoreo síncrono',
                            onPressed: () {
                              AppNav.abrir(
                                context,
                                const MonitoreoScreen(),
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


// BOTÓN DE LA PANTALLA DE INICIO


// Botón de la pantalla de inicio (icono y nombre) con borde negro.
class HomeButton extends StatelessWidget {

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  const HomeButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  @override
  // Construye el botón con el tamaño escalado según la pantalla.
  Widget build(BuildContext context) {

    final scale = Responsive.scale(context).clamp(0.70, 1.20);

    return SizedBox(
      width: 220 * scale,
      height: 165 * scale,

      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          side: const BorderSide(
            color: Colors.black,
            width: 2,
          ),

          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.zero,
          ),

          padding: EdgeInsets.all(15 * scale),
        ),

        onPressed: onPressed,

        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [

            Icon(
              icon,
              size: 75 * scale,
              color: Colors.black,
            ),

            SizedBox(
              height: 10 * scale,
            ),

            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16 * scale,
                color: Colors.black,
              ),
            ),
          ],
        ),
      ),
    );
  }
}


// PANTALLA DE ESCANEO DE QR


// Pantalla que escanea códigos QR de los componentes con la cámara.
class QRScannerScreen extends StatefulWidget {
  const QRScannerScreen({super.key});

  @override
  State<QRScannerScreen> createState() =>
      _QRScannerScreenState();
}

// Estado de la pantalla del escáner QR.
class _QRScannerScreenState extends State<QRScannerScreen> {

  final MobileScannerController scannerController =
  MobileScannerController();

  String qrDetectado = '';
  String estadoQR = 'Apunta la cámara al QR';

  // Información del QR leído.
  String? qrValue;

  // Link que abre el botón "Link para más información": el del QR
  // que se escaneó (un componente con varios QR tiene varios links).
  String? qrUrl;

  // Ficha del componente al que corresponde el QR (null = QR no adecuado).
  FichaComponente? fichaQR;

  // Componente de la app (para añadirlo a Diseño y conexiones).
  ComponentModel? get _modeloQR {
    final id = fichaQR?.idRegistro;
    return id == null ? null : componentRegistry[id];
  }

  // Evita procesar muchas veces el mismo QR.
  bool procesandoQR = false;

  // PROCESAR QR

  // Se ejecuta cuando la cámara detecta un código QR, busca el componente en el catálogo y muestra su información.
  void procesarQR(BarcodeCapture capture) {
    if (procesandoQR) {
      return;
    }

    for (final barcode in capture.barcodes) {
      final String? codigo = barcode.rawValue;

      if (codigo == null || codigo.isEmpty) {
        continue;
      }

      print('==============================');
      print('QR DETECTADO: $codigo');
      print('==============================');

      final String? url = _obtenerURL(codigo);

      print('URL OBTENIDA: $url');

      final resultadoQR = CatalogoComponentes.buscar(codigo);
      setState(() {
        procesandoQR = true;
        qrDetectado = codigo;
        qrValue = codigo;
        fichaQR = resultadoQR?.ficha;
        qrUrl = resultadoQR?.link;
        estadoQR = resultadoQR != null
            ? 'QR detectado correctamente'
            : 'QR detectado pero no adecuado';
      });

      Future.delayed(
        const Duration(milliseconds: 1200),
            () {
          if (mounted) {
            setState(() {
              procesandoQR = false;
            });
          }
        },
      );

      break;
    }
  }

  // OBTENER URL DEL QR

  // Revisa si el texto del QR es una dirección web válida y la devuelve.
  String? _obtenerURL(String valor) {
    final texto = valor.trim();

    final Uri? uri = Uri.tryParse(texto);

    if (uri == null) {
      return null;
    }

    if (uri.hasScheme &&
        (uri.scheme.toLowerCase() == 'http' ||
            uri.scheme.toLowerCase() == 'https')) {
      return texto;
    }

    return null;
  }

  // ABRIR INFORMACIÓN DEL QR

  // Abre en el navegador el enlace con más información del componente escaneado.
  Future<void> abrirInformacion() async {
    print('BOTÓN LINK PRESIONADO');
    print('QR URL: $qrUrl');

    if (qrUrl == null || qrUrl!.isEmpty) {
      print('ERROR: qrUrl está vacío');
      return;
    }

    try {
      final Uri uri = Uri.parse(qrUrl!);

      print('ABRIENDO: $uri');

      var resultado = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );

      // Si no hay navegador externo disponible, se prueba el modo por defecto.
      if (!resultado) {
        resultado = await launchUrl(
          uri,
          mode: LaunchMode.platformDefault,
        );
      }

      print('RESULTADO launchUrl: $resultado');

      if (!resultado && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudo abrir el enlace'),
          ),
        );
      }
    } catch (e) {
      print('ERROR AL ABRIR URL: $e');

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al abrir el enlace: $e'),
          ),
        );
      }
    }
  }

  // AÑADIR EL COMPONENTE A DISEÑO Y CONEXIONES

  // Muestra un mensaje corto en la parte inferior de la pantalla.
  void _mostrarMensajeQR(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 3),
          content: Text(
            texto,
            textAlign: TextAlign.center,
          ),
        ),
      );
  }

  // Añade el componente escaneado al área de Diseño y Conexiones.
  void anadirComponente() {
    final ficha = fichaQR;

    if (ficha == null) {
      _mostrarMensajeQR('Primero escanee el QR de un componente.');
      return;
    }

    // Válvulas: no están diseñadas para añadirse.
    if (ficha.estado == EstadoDiseno.noAnadible) {
      _mostrarMensajeQR('Este componente no está diseñado para ser añadido');
      return;
    }

    final modelo = _modeloQR;

    // Componentes que todavía no existen en la app.
    if (ficha.estado == EstadoDiseno.noDisenado || modelo == null) {
      _mostrarMensajeQR('Este componente aún no ha sido diseñado');
      return;
    }

    final nuevo = _DesignScreenState.anadirComponenteDesdeQR(modelo);

    _mostrarMensajeQR(
      '${modelo.name} ${nuevo.instanceNumber} añadido a '
          'Diseño y conexiones.',
    );
  }

  // LIBERAR CÁMARA

  @override
  // Libera los recursos de la pantalla (como la cámara) al cerrarla.
  void dispose() {
    scannerController.dispose();
    super.dispose();
  }

  // MEDIDAS RESPONSIVAS
  //
  // Mismos criterios que las demás pantallas (Conexión Bluetooth y
  // Diseño y conexiones): el tamaño de letra sale de la altura de
  // la pantalla y se limita con un mínimo y un máximo, así el texto
  // se ve bien tanto en un teléfono como en una tableta.

  // Valor proporcional a la altura de la pantalla, con límites.
  double _alto(
      BuildContext context,
      double factor,
      double minimo,
      double maximo,
      ) {
    final alto = MediaQuery.of(context).size.height;
    return (alto * factor).clamp(minimo, maximo);
  }

  // Valor proporcional al ancho de la pantalla, con límites.
  double _ancho(
      BuildContext context,
      double factor,
      double minimo,
      double maximo,
      ) {
    final ancho = MediaQuery.of(context).size.width;
    return (ancho * factor).clamp(minimo, maximo);
  }

  // Botón de la columna de información.
  Widget _botonInfo(
      BuildContext context,
      String texto,
      VoidCallback? onPressed,
      ) {
    return SizedBox(
      width: double.infinity,
      height: _alto(context, 0.075, 42.0, 62.0),
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.black,
          side: const BorderSide(
            color: Colors.black,
            width: 2,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(25),
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            texto,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: _alto(context, 0.028, 14.0, 21.0),
            ),
          ),
        ),
      ),
    );
  }

  // Línea de dato: "Etiqueta: valor" con la etiqueta en negrita.
  Widget _lineaDato(
      BuildContext context,
      String etiqueta,
      String valor,
      ) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$etiqueta: ',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          TextSpan(text: valor),
        ],
      ),
      style: TextStyle(
        fontSize: _alto(context, 0.030, 14.0, 22.0),
        color: Colors.black,
      ),
    );
  }

  // INTERFAZ
  @override
  // Construye la pantalla del escáner con la vista de la cámara y los datos del componente.
  Widget build(BuildContext context) {
    // Separación entre datos y márgenes, relativas a la pantalla.
    final separacion = _alto(context, 0.026, 10.0, 22.0);
    final margen = _ancho(context, 0.015, 12.0, 25.0);
    final margenCamara = _ancho(context, 0.012, 10.0, 20.0);

    // Tamaños de letra (referencia: Conexión Bluetooth y Diseño).
    final estadoFontSize = _alto(context, 0.040, 18.0, 30.0);
    final qrLeidoFontSize = _alto(context, 0.026, 13.0, 20.0);

    final nombre = fichaQR?.nombre ?? 'Nombre del sensor o actuador';

    // Los nombres largos usan una letra algo más pequeña.
    final nombreFontSize = nombre.length > 45
        ? _alto(context, 0.030, 14.0, 22.0)
        : _alto(context, 0.036, 16.0, 26.0);

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            // CABECERA
            AppHeader(
              title: 'Escaneo de QR',
              onBack: () {
                Navigator.pop(context);
              },
            ),

            // ESTADO DEL QR (aquí se muestra "Apunta la cámara al QR")
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: margen,
                vertical: _alto(context, 0.018, 7.0, 15.0),
              ),
              decoration: const BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: Colors.black,
                    width: 1.5,
                  ),
                ),
              ),
              child: Text(
                estadoQR,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: estadoFontSize,
                  color: Colors.black,
                ),
              ),
            ),

            // CONTENIDO
            Expanded(
              child: Row(
                children: [
                  // LECTOR QR
                  Expanded(
                    flex: 5,
                    child: Padding(
                      padding: EdgeInsets.all(margenCamara),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          // UN ÚNICO cuadrado que muestra la cámara
                          // (sin marcos ni recuadros adicionales).
                          final lado =
                              constraints.biggest.shortestSide;

                          return Center(
                            child: Container(
                              width: lado,
                              height: lado,
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: Colors.black,
                                  width: 2,
                                ),
                              ),
                              child: ClipRect(
                                child: MobileScanner(
                                  key: const ValueKey(
                                    'camara_qr_unica',
                                  ),
                                  controller: scannerController,
                                  fit: BoxFit.cover,
                                  onDetect: procesarQR,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),

                  // INFORMACIÓN DEL COMPONENTE
                  Expanded(
                    flex: 4,
                    child: Container(
                      decoration: const BoxDecoration(
                        border: Border(
                          left: BorderSide(
                            color: Colors.black,
                            width: 1.5,
                          ),
                        ),
                      ),
                      child: Column(
                        children: [
                          // NOMBRE
                          Container(
                            width: double.infinity,
                            padding: EdgeInsets.symmetric(
                              horizontal: margen,
                              vertical: _alto(context, 0.020, 8.0, 18.0),
                            ),
                            decoration: const BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: Colors.black,
                                  width: 1.5,
                                ),
                              ),
                            ),
                            child: Text(
                              nombre,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: nombreFontSize,
                                fontWeight: FontWeight.w600,
                                color: Colors.black,
                              ),
                            ),
                          ),

                          // INFORMACIÓN
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.all(margen),
                              child: Column(
                                children: [
                                  Expanded(
                                    child: SingleChildScrollView(
                                      physics:
                                      const BouncingScrollPhysics(),
                                      child: SizedBox(
                                        width: double.infinity,
                                        child: Column(
                                          crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              qrDetectado.isEmpty
                                                  ? 'Esperando QR...'
                                                  : 'QR leído: $qrDetectado',
                                              style: TextStyle(
                                                fontSize: qrLeidoFontSize,
                                                color: Colors.black54,
                                              ),
                                            ),
                                            SizedBox(height: separacion),
                                            _lineaDato(
                                              context,
                                              'Tipo de dispositivo',
                                              fichaQR?.tipoDispositivo ??
                                                  'XX',
                                            ),
                                            SizedBox(height: separacion),
                                            _lineaDato(
                                              context,
                                              'Tipo de señal',
                                              fichaQR?.tipoSenal ?? 'XX',
                                            ),
                                            SizedBox(height: separacion),
                                            _lineaDato(
                                              context,
                                              'Accionamiento',
                                              fichaQR?.accionamiento ??
                                                  'XX',
                                            ),
                                            SizedBox(height: separacion),
                                            _lineaDato(
                                              context,
                                              'Código FESTO',
                                              fichaQR?.codigosTexto ??
                                                  'XX',
                                            ),

                                            // Solo los componentes ya
                                            // diseñados en la app.
                                            if (_modeloQR != null) ...[
                                              SizedBox(height: separacion),
                                              _lineaDato(
                                                context,
                                                'Número de entradas',
                                                '${_modeloQR!.inputs.length}',
                                              ),
                                              SizedBox(height: separacion),
                                              _lineaDato(
                                                context,
                                                'Número de salidas',
                                                '${_modeloQR!.outputs.length}',
                                              ),
                                              SizedBox(height: separacion),
                                              Text(
                                                _modeloQR!.description,
                                                style: TextStyle(
                                                  fontSize: _alto(
                                                    context,
                                                    0.030,
                                                    14.0,
                                                    22.0,
                                                  ),
                                                  color: Colors.black,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),

                                  SizedBox(height: separacion * 0.7),

                                  // LINK
                                  _botonInfo(
                                    context,
                                    'Link para más información',
                                    qrUrl != null && qrUrl!.isNotEmpty
                                        ? abrirInformacion
                                        : null,
                                  ),

                                  SizedBox(height: separacion * 0.7),

                                  // AÑADIR COMPONENTE
                                  _botonInfo(
                                    context,
                                    'Añadir componente',
                                    fichaQR != null ? anadirComponente : null,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}


// PANTALLA DE CONEXIÓN BLUETOOTH

// Pantalla de Bluetooth: busca, empareja y conecta con el ESP32.
class BluetoothScreen extends StatefulWidget {

  const BluetoothScreen({
    super.key,
  });

  @override
  State<BluetoothScreen> createState() =>
      _BluetoothScreenState();
}

// Estado de la pantalla de Bluetooth.
class _BluetoothScreenState
    extends State<BluetoothScreen> {

  final BluetoothManager bluetooth =
      BluetoothManager.instance;

  // INICIO

  @override
  // Se ejecuta al abrir la pantalla: se suscribe a los cambios del Bluetooth para actualizarse sola.
  void initState() {

    super.initState();

    bluetooth.addListener(
      _actualizarPantalla,
    );
  }

  // ACTUALIZAR PANTALLA

  // Redibuja la pantalla cuando cambia el estado del Bluetooth.
  void _actualizarPantalla() {

    if (mounted) {

      setState(() {});
    }
  }

  // CERRAR PANTALLA

  @override
  // Se ejecuta al cerrar la pantalla: deja de escuchar los cambios.
  void dispose() {

    bluetooth.removeListener(
      _actualizarPantalla,
    );

    // IMPORTANTE:
    // NO DESCONECTAR EL ESP32 AQUÍ.

    super.dispose();
  }

  // MOSTRAR ERROR

  // Muestra un mensaje de error en pantalla.
  void mostrarError(String mensaje) {

    ScaffoldMessenger.of(context)
        .showSnackBar(
      SnackBar(
        content: Text(
          mensaje,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  // INTERFAZ

  @override
  // Construye la pantalla de Bluetooth con la lista de dispositivos y los botones de conectar y desconectar.
  Widget build(BuildContext context) {

    final size = MediaQuery.of(context).size;

    final ancho = size.width;
    final alto = size.height;

    // ESCALA RELATIVA

    // Tomamos como referencia la proporción de la pantalla
    // del diseño, pero limitamos la escala para evitar
    // elementos excesivamente grandes o pequeños.
    final escalaAncho =
    (ancho / 1869.0).clamp(0.70, 1.15);

    final escalaAlto =
    (alto / 835.0).clamp(0.70, 1.15);

    // MÁRGENES RELATIVOS

    final margenHorizontal =
    (ancho * 0.018).clamp(12.0, 30.0);

    final margenVertical =
    (alto * 0.018).clamp(6.0, 16.0);

    // TAMAÑO DEL CUADRO BLUETOOTH

    // ANTES:
    // alto * 0.28
    //
    // Eso hacía que el cuadro fuera demasiado alto.
    //
    // Ahora utilizamos una dimensión más pequeña y controlada.

    final bluetoothBoxWidth =
    (ancho * 0.105).clamp(120.0, 195.0);

    final bluetoothBoxHeight =
    (alto * 0.20).clamp(105.0, 170.0);

    // ICONO

    final bluetoothIconSize =
    (bluetoothBoxHeight * 0.55)
        .clamp(55.0, 90.0);

    // BOTONES

    final botonWidth =
    (ancho * 0.145).clamp(170.0, 285.0);

    final botonHeight =
    (alto * 0.075).clamp(42.0, 62.0);

    // TEXTOS

    final estadoFontSize =
    (alto * 0.040).clamp(18.0, 30.0);

    final tituloListaFontSize =
    (alto * 0.032).clamp(15.0, 24.0);

    final dispositivoFontSize =
    (alto * 0.030).clamp(15.0, 23.0);

    final botonFontSize =
    (alto * 0.028).clamp(14.0, 21.0);

    return Scaffold(

      backgroundColor: Colors.white,

      body: SafeArea(

        child: Column(

          children: [

            // CABECERA

            AppHeader(
              title: 'Conexión Bluetooth',

              onBack: () {
                Navigator.pop(context);
              },
            ),

            // ESTADO

            Container(

              width: double.infinity,

              padding: EdgeInsets.symmetric(
                vertical:
                (alto * 0.018).clamp(7.0, 15.0),
              ),

              decoration: const BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: Colors.black,
                    width: 1.5,
                  ),
                ),
              ),

              child: RichText(

                textAlign: TextAlign.center,

                text: TextSpan(

                  style: TextStyle(
                    color: Colors.black,
                    fontSize: estadoFontSize,
                  ),

                  children: [

                    const TextSpan(
                      text: 'Estado: ',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    TextSpan(
                      text: bluetooth.estado,
                    ),

                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 10),
                        child: PuntoEstado(
                          conectado: bluetooth.conectado,
                          reconectando: bluetooth.reconectando,
                          tamano: estadoFontSize * 0.8,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // CONTENIDO PRINCIPAL

            Expanded(

              child: Row(

                crossAxisAlignment:
                CrossAxisAlignment.stretch,

                children: [

                  // PANEL IZQUIERDO

                  Expanded(

                    flex: 3,

                    child: Padding(

                      padding: EdgeInsets.symmetric(
                        horizontal: margenHorizontal,
                        vertical: margenVertical,
                      ),

                      child: Column(

                        children: [

                          // ESPACIO SUPERIOR

                          const Spacer(
                            flex: 1,
                          ),

                          // CUADRO BLUETOOTH

                          SizedBox(

                            width: bluetoothBoxWidth,

                            height: bluetoothBoxHeight,

                            child: Container(

                              decoration: BoxDecoration(

                                border: Border.all(
                                  color: Colors.black,
                                  width: 2,
                                ),

                                borderRadius:
                                BorderRadius.circular(
                                  15 * escalaAncho,
                                ),
                              ),

                              child: Center(

                                child: Icon(

                                  bluetooth.conectado
                                      ? Icons.bluetooth
                                      : Icons.bluetooth,

                                  size: bluetoothIconSize,

                                  // NEGRO = DESCONECTADO
                                  // AZUL = CONECTADO

                                  color:
                                  bluetooth.conectado
                                      ? Colors.blue
                                      : Colors.black,
                                ),
                              ),
                            ),
                          ),

                          // ESPACIO

                          const Spacer(
                            flex: 1,
                          ),

                          // BOTÓN BUSCAR

                          SizedBox(

                            width: botonWidth,

                            height: botonHeight,

                            child: OutlinedButton(

                              onPressed:
                              (bluetooth.buscando || bluetooth.reconectando)
                                  ? null
                                  : () async {

                                await bluetooth
                                    .buscarDispositivos();
                              },

                              style:
                              OutlinedButton.styleFrom(

                                foregroundColor:
                                Colors.black,

                                side:
                                const BorderSide(
                                  color: Colors.black,
                                  width: 2,
                                ),

                                shape:
                                const StadiumBorder(),

                                padding:
                                EdgeInsets.zero,
                              ),

                              child: Text(

                                bluetooth.buscando
                                    ? 'Buscando...'
                                    : 'Buscar',

                                style: TextStyle(
                                  fontSize:
                                  botonFontSize,
                                  color:
                                  Colors.black,
                                ),
                              ),
                            ),
                          ),

                          // ESPACIO

                          SizedBox(
                            height:
                            (alto * 0.025)
                                .clamp(8.0, 18.0),
                          ),

                          // BOTÓN DESCONECTAR

                          SizedBox(

                            width: botonWidth,

                            height: botonHeight,

                            child: OutlinedButton(

                              onPressed:
                              (bluetooth.conectado || bluetooth.reconectando)
                                  ? () async {

                                await bluetooth
                                    .desconectar();
                              }
                                  : null,

                              style:
                              OutlinedButton.styleFrom(

                                foregroundColor:
                                Colors.black,

                                side:
                                const BorderSide(
                                  color: Colors.black,
                                  width: 2,
                                ),

                                shape:
                                const StadiumBorder(),

                                padding:
                                EdgeInsets.zero,
                              ),

                              child: Text(

                                'Desconectar',

                                style: TextStyle(
                                  fontSize:
                                  botonFontSize,
                                  color:
                                  Colors.black,
                                ),
                              ),
                            ),
                          ),

                          // ESPACIO INFERIOR

                          const Spacer(
                            flex: 1,
                          ),
                        ],
                      ),
                    ),
                  ),

                  // SEPARADOR

                  Container(
                    width: 1.5,
                    color: Colors.black,
                  ),

                  // PANEL DERECHO

                  Expanded(

                    flex: 7,

                    child: Padding(

                      padding: EdgeInsets.only(
                        left: margenHorizontal,
                        right: margenHorizontal,
                        top: margenVertical,
                        bottom: margenVertical,
                      ),

                      child: Column(

                        children: [

                          // TÍTULO

                          Container(

                            width: double.infinity,

                            padding:
                            EdgeInsets.symmetric(
                              vertical:
                              (alto * 0.018)
                                  .clamp(8.0, 16.0),
                              horizontal:
                              margenHorizontal,
                            ),

                            decoration:
                            const BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: Colors.black,
                                  width: 1.5,
                                ),
                              ),
                            ),

                            child: Text(

                              'Dispositivos disponibles',

                              style: TextStyle(
                                fontSize:
                                tituloListaFontSize,
                                fontWeight:
                                FontWeight.bold,
                                color:
                                Colors.black,
                              ),
                            ),
                          ),

                          // ERROR

                          if (bluetooth.errorBusqueda
                              .isNotEmpty)

                            Padding(

                              padding:
                              EdgeInsets.all(
                                margenVertical,
                              ),

                              child: Text(

                                bluetooth.errorBusqueda,

                                textAlign:
                                TextAlign.center,

                                style: TextStyle(
                                  fontSize:
                                  dispositivoFontSize,
                                  color:
                                  Colors.red,
                                  fontWeight:
                                  FontWeight.bold,
                                ),
                              ),
                            ),

                          // LISTA

                          Expanded(

                            child:
                            bluetooth.dispositivos.isEmpty

                                ? Center(

                              child: Text(

                                bluetooth.buscando
                                    ? 'Buscando dispositivos...'
                                    : 'Presiona "Buscar" para encontrar dispositivos Bluetooth',

                                textAlign:
                                TextAlign.center,

                                style:
                                TextStyle(
                                  fontSize:
                                  dispositivoFontSize,
                                  color:
                                  Colors.black,
                                ),
                              ),
                            )

                                : Scrollbar(

                              thumbVisibility:
                              true,

                              child:
                              ListView.builder(

                                padding:
                                EdgeInsets.zero,

                                itemCount:
                                bluetooth
                                    .dispositivos
                                    .length,

                                itemBuilder:
                                    (
                                    context,
                                    index,
                                    ) {

                                  final resultado =
                                  bluetooth
                                      .dispositivos[index];

                                  final nombre =
                                  bluetooth
                                      .obtenerNombre(
                                    resultado,
                                  );

                                  final esESP32 =
                                  bluetooth
                                      .esESP32(
                                    resultado,
                                  );

                                  return Container(

                                    decoration:
                                    const BoxDecoration(
                                      border: Border(
                                        bottom:
                                        BorderSide(
                                          color:
                                          Colors.black,
                                          width:
                                          1,
                                        ),
                                      ),
                                    ),

                                    child: ListTile(

                                      dense: true,

                                      contentPadding:
                                      EdgeInsets.symmetric(
                                        horizontal:
                                        margenHorizontal,
                                        vertical:
                                        (alto * 0.005)
                                            .clamp(
                                          2.0,
                                          6.0,
                                        ),
                                      ),

                                      leading: Icon(

                                        Icons
                                            .bluetooth,

                                        size:
                                        (alto * 0.055)
                                            .clamp(
                                          28.0,
                                          48.0,
                                        ),

                                        color:
                                        Colors.black,
                                      ),

                                      title: Text(

                                        nombre,

                                        style:
                                        TextStyle(
                                          fontSize:
                                          dispositivoFontSize,
                                          color:
                                          Colors.black,
                                          fontWeight:
                                          esESP32
                                              ? FontWeight.bold
                                              : FontWeight.normal,
                                        ),
                                      ),

                                      subtitle:
                                      esESP32
                                          ? const Text(
                                        'ESP32 NodeMCU 32S',
                                      )
                                          : null,

                                      trailing:
                                      SizedBox(

                                        width:
                                        (ancho * 0.085)
                                            .clamp(
                                          95.0,
                                          150.0,
                                        ),

                                        height:
                                        (alto * 0.055)
                                            .clamp(
                                          38.0,
                                          52.0,
                                        ),

                                        child:
                                        OutlinedButton(

                                          onPressed:
                                          (bluetooth.conectado || bluetooth.reconectando)
                                              ? null
                                              : () async {

                                            final String? error =
                                            await bluetooth.conectarDispositivo(
                                              resultado,
                                            );

                                            if (error != null && mounted) {
                                              mostrarError(error);
                                            }
                                          },

                                          style:
                                          OutlinedButton
                                              .styleFrom(

                                            foregroundColor:
                                            Colors.black,

                                            side:
                                            const BorderSide(
                                              color:
                                              Colors.black,
                                              width:
                                              1.5,
                                            ),

                                            shape:
                                            const StadiumBorder(),

                                            padding:
                                            EdgeInsets.zero,
                                          ),

                                          child:
                                          Text(

                                            'Conectar',

                                            style:
                                            TextStyle(
                                              fontSize:
                                              botonFontSize,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}


// PANTALLA DE PRUEBA DE PINES

// Pantalla de Prueba de pines: muestra el estado de los puertos de los 4 módulos y permite activar las salidas.
class PinTestScreen extends StatefulWidget {

  const PinTestScreen({
    super.key,
  });

  @override
  State<PinTestScreen> createState() =>
      _PinTestScreenState();
}


// Estado de la pantalla de Prueba de pines.
class _PinTestScreenState
    extends State<PinTestScreen> {

  final BluetoothManager bluetooth =
      BluetoothManager.instance;


  // INICIO

  @override
  // Se ejecuta al abrir la pantalla: se suscribe a los cambios de Bluetooth y de la configuración de puertos.
  void initState() {

    super.initState();

    bluetooth.addListener(
      _actualizarPantalla,
    );

    // Se redibuja cuando se habilita o deshabilita un puerto.
    PuertosConfig.instance.addListener(
      _actualizarPantalla,
    );

    // Si ya existe conexión Bluetooth,
    // solicitamos inmediatamente los módulos.

    if (bluetooth.conectado) {

      bluetooth.solicitarModulos();
    }
  }


  // ACTUALIZAR

  // Redibuja la pantalla cuando cambian los datos de los módulos.
  void _actualizarPantalla() {

    if (mounted) {

      setState(() {});
    }
  }


  // CERRAR

  @override
  // Se ejecuta al cerrar la pantalla: deja de escuchar los cambios.
  void dispose() {

    bluetooth.removeListener(
      _actualizarPantalla,
    );

    PuertosConfig.instance.removeListener(
      _actualizarPantalla,
    );

    // NO desconectar Bluetooth.

    super.dispose();
  }


  // ESCALA

  // Factor de escala según el tamaño de la pantalla.
  double escala(BuildContext context) {

    final size =
        MediaQuery.of(context).size;

    return (size.width / 1698.0)
        .clamp(0.55, 1.20);
  }


  // Escala un valor con ese factor.
  double w(
      BuildContext context,
      double valor) {

    return valor *
        escala(context);
  }


  // CONSTRUIR ESTADO DEL PIN

  // Construye el indicador del estado de un pin (círculo para digitales o voltaje para analógicos).
  Widget construirEstadoPin(
      BuildContext context,
      ModuloPin modulo,
      int indice) {

    final valor =
    modulo.valores[indice];


    // PUERTO DESHABILITADO (cualquier tipo de módulo)

    if (!modulo.puertoHabilitado(indice + 1)) {

      return Container(

        color: Colors.grey.shade200,

        alignment: Alignment.center,

        child: Text(
          'Deshabilitado',

          style: TextStyle(
            fontSize: w(context, 22),
            color: Colors.grey.shade600,
            fontStyle: FontStyle.italic,
          ),
        ),
      );
    }


    // ENTRADA DIGITAL

    if (modulo.tipo == 'DI') {

      final activo =
          valor == 1;

      return Center(

        child: Text(
          activo ? 'ON' : 'OFF',

          style: TextStyle(
            fontSize:
            w(context, 28),

            fontWeight:
            FontWeight.w500,
          ),
        ),
      );
    }


    // SALIDA DIGITAL

    if (modulo.tipo == 'DO') {

      final encendido =
          valor == 1;

      return Center(

        child: Row(
          mainAxisAlignment:
          MainAxisAlignment.center,

          children: [

            SizedBox(
              width: w(context, 95),
              height: w(context, 48),

              child: ElevatedButton(

                onPressed:
                bluetooth.conectado

                    ? () {

                  bluetooth
                      .cambiarPinDigital(
                    modulo.numero,
                    indice + 1,
                    true,
                  );

                }
                    : null,

                style:
                ElevatedButton.styleFrom(

                  backgroundColor:
                  encendido
                      ? Colors.black
                      : Colors.white,

                  foregroundColor:
                  encendido
                      ? Colors.white
                      : Colors.black,

                  side:
                  const BorderSide(
                    color: Colors.black,
                    width: 2,
                  ),

                  shape:
                  const RoundedRectangleBorder(
                    borderRadius:
                    BorderRadius.zero,
                  ),

                  padding:
                  EdgeInsets.zero,
                ),

                child: Text(
                  'ON',

                  style: TextStyle(
                    fontSize:
                    w(context, 18),
                  ),
                ),
              ),
            ),

            SizedBox(
              width: w(context, 10),
            ),

            SizedBox(
              width: w(context, 95),
              height: w(context, 48),

              child: ElevatedButton(

                onPressed:
                bluetooth.conectado

                    ? () {

                  bluetooth
                      .cambiarPinDigital(
                    modulo.numero,
                    indice + 1,
                    false,
                  );

                }
                    : null,

                style:
                ElevatedButton.styleFrom(

                  backgroundColor:
                  !encendido
                      ? Colors.black
                      : Colors.white,

                  foregroundColor:
                  !encendido
                      ? Colors.white
                      : Colors.black,

                  side:
                  const BorderSide(
                    color: Colors.black,
                    width: 2,
                  ),

                  shape:
                  const RoundedRectangleBorder(
                    borderRadius:
                    BorderRadius.zero,
                  ),

                  padding:
                  EdgeInsets.zero,
                ),

                child: Text(
                  'OFF',

                  style: TextStyle(
                    fontSize:
                    w(context, 18),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }


    // ENTRADA ANALÓGICA

    if (modulo.tipo == 'AI') {

      return Center(

        child: Text(
          '${valor.toStringAsFixed(2)} V',

          style: TextStyle(
            fontSize:
            w(context, 28),

            fontWeight:
            FontWeight.w500,
          ),
        ),
      );
    }


    return const SizedBox();
  }


  // INTERFAZ

  @override
  // Construye la pantalla de Prueba de pines con las columnas de los 4 módulos.
  Widget build(BuildContext context) {

    final size =
        MediaQuery.of(context).size;

    final alto =
        size.height;


    final headerHeight =
    (alto * 0.105)
        .clamp(65.0, 110.0);


    return Scaffold(

      backgroundColor:
      Colors.white,

      body: SafeArea(

        child: Column(

          children: [

            // CABECERA

            AppHeader(

              title:
              'Prueba de Pines',

              onBack: () {

                Navigator.pop(context);
              },
            ),


            // ESTADO DEL ESP32

            Container(

              width:
              double.infinity,

              height:
              (alto * 0.085)
                  .clamp(55.0, 85.0),

              decoration:
              const BoxDecoration(

                border: Border(
                  bottom:
                  BorderSide(
                    color:
                    Colors.black,
                    width:
                    1.5,
                  ),
                ),
              ),

              child:
              Center(

                child:
                RichText(

                  textAlign:
                  TextAlign.center,

                  text:
                  TextSpan(

                    style:
                    TextStyle(
                      color:
                      Colors.black,

                      fontSize:
                      (alto * 0.032)
                          .clamp(
                          18.0,
                          28.0),
                    ),

                    children: [

                      const TextSpan(
                        text:
                        'Estado: ',

                        style:
                        TextStyle(
                          fontWeight:
                          FontWeight.bold,
                        ),
                      ),

                      TextSpan(
                        text:
                        bluetooth.conectado
                            ? 'ESP32 conectado'
                            : (bluetooth.reconectando
                            ? 'Reconectando...'
                            : 'No conectado'),
                      ),

                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 10),
                          child: PuntoEstado(
                            conectado: bluetooth.conectado,
                            reconectando: bluetooth.reconectando,
                            tamano: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),


            // TABLA

            Expanded(

              child:
              Padding(

                padding:
                EdgeInsets.all(
                  w(context, 25),
                ),

                child:
                Row(

                  crossAxisAlignment:
                  CrossAxisAlignment
                      .stretch,

                  children: [

                    // COLUMNA DE MÓDULOS

                    SizedBox(

                      width:
                      w(context, 205),

                      child:
                      Column(

                        children: [

                          // CABECERA

                          Container(

                            height:
                            w(context, 72),

                            decoration:
                            BoxDecoration(

                              border:
                              Border.all(
                                color:
                                Colors.black,
                                width:
                                1.5,
                              ),
                            ),

                            child:
                            Center(

                              child:
                              Text(
                                'Módulos',

                                style:
                                TextStyle(
                                  fontSize:
                                  w(context, 24),

                                  fontWeight:
                                  FontWeight.bold,
                                ),
                              ),
                            ),
                          ),


                          // MÓDULOS 1-4

                          ...List.generate(
                            4,
                                (index) {

                              final numero =
                                  index + 1;

                              final modulo =
                              bluetooth.modulos[
                              index];

                              final seleccionado =
                                  bluetooth
                                      .moduloSeleccionado
                                      ==
                                      numero;

                              return Expanded(

                                child:
                                GestureDetector(

                                  onTap: () {

                                    setState(() {

                                      bluetooth
                                          .moduloSeleccionado =
                                          numero;
                                    });

                                  },

                                  child:
                                  Container(

                                    width:
                                    double.infinity,

                                    decoration:
                                    BoxDecoration(

                                      color:
                                      seleccionado
                                          ? Colors.black
                                          : Colors.white,

                                      border:
                                      const Border(
                                        left:
                                        BorderSide(
                                          color:
                                          Colors.black,
                                          width:
                                          1.5,
                                        ),

                                        right:
                                        BorderSide(
                                          color:
                                          Colors.black,
                                          width:
                                          1.5,
                                        ),

                                        bottom:
                                        BorderSide(
                                          color:
                                          Colors.black,
                                          width:
                                          1.5,
                                        ),
                                      ),
                                    ),

                                    child:
                                    Center(

                                      child:
                                      Column(

                                        mainAxisAlignment:
                                        MainAxisAlignment.center,

                                        children: [

                                          Text(

                                            'Módulo $numero',

                                            style:
                                            TextStyle(

                                              color:
                                              seleccionado
                                                  ? Colors.white
                                                  : Colors.black,

                                              fontSize:
                                              w(context, 22),

                                              fontWeight:
                                              seleccionado
                                                  ? FontWeight.bold
                                                  : FontWeight.normal,
                                            ),
                                          ),

                                          SizedBox(
                                            height:
                                            w(context, 5),
                                          ),

                                          Text(

                                            modulo.conectado
                                                ? modulo.tipo
                                                : 'No conectado',

                                            style:
                                            TextStyle(

                                              color:
                                              seleccionado
                                                  ? Colors.white
                                                  : Colors.black,

                                              fontSize:
                                              w(context, 13),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),


                    // ESPACIO ENTRE COLUMNAS

                    SizedBox(
                      width:
                      w(context, 2),
                    ),


                    // PINES

                    Expanded(

                      flex: 2,

                      child:
                      _construirColumnaPines(
                        context,
                      ),
                    ),


                    // ESTADO

                    Expanded(

                      flex: 4,

                      child:
                      _construirColumnaEstado(
                        context,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }


  // HABILITAR / DESHABILITAR PUERTOS DEL MÓDULO

  // Muestra el cuadro para habilitar o deshabilitar los puertos de un módulo.
  void _mostrarDialogoPuertos(
      BuildContext context,
      ModuloPin modulo) {

    showDialog<void>(
      context: context,
      builder: (dialogContext) {

        // Se redibuja solo cuando cambia PuertosConfig.
        return AnimatedBuilder(
          animation: PuertosConfig.instance,
          builder: (_, __) {

            return AlertDialog(

              title: Text(
                'Módulo ${modulo.numero}: puertos',
              ),

              content: SizedBox(

                width: 360,

                child: SingleChildScrollView(

                  child: Column(

                    mainAxisSize: MainAxisSize.min,

                    children: [

                      for (int i = 1;
                      i <= modulo.cantidadPines;
                      i++)
                        SwitchListTile(

                          contentPadding: EdgeInsets.zero,

                          title: Text(
                            PuertosConfig.instance.nombreDe(
                              modulo.numero,
                              i,
                            ),
                          ),

                          subtitle: Text(
                            '${PuertosConfig.instance.tieneNombre(modulo.numero, i) ? 'Puerto $i · ' : ''}'
                                '${modulo.puertoHabilitado(i) ? 'Habilitado' : 'Deshabilitado'}',
                          ),

                          value: modulo.puertoHabilitado(i),

                          onChanged: (habilitar) async {

                            // Si se deshabilita una salida que está
                            // encendida, se apaga antes de dejar de
                            // controlarla.
                            if (!habilitar &&
                                modulo.tipo == 'DO' &&
                                bluetooth.conectado &&
                                i - 1 < modulo.valores.length &&
                                modulo.valores[i - 1] >= 0.5) {

                              await bluetooth.cambiarPinDigital(
                                modulo.numero,
                                i,
                                false,
                              );
                            }

                            await PuertosConfig.instance.establecer(
                              modulo.numero,
                              i,
                              habilitar,
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),

              actions: [

                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cerrar'),
                ),
              ],
            );
          },
        );
      },
    );
  }


  // BOTÓN CUADRADO DE LA CABECERA "PINES"

  // Construye un botón de la cabecera de cada columna de pines.
  Widget _botonCabeceraPines(
      BuildContext context, {
        required IconData icono,
        required String mensaje,
        required VoidCallback alPresionar,
      }) {

    return Padding(

      padding: EdgeInsets.only(
        left: w(context, 10),
      ),

      child: Tooltip(

        message: mensaje,

        child: InkWell(

          onTap: alPresionar,

          child: Container(

            padding: EdgeInsets.all(
              w(context, 6),
            ),

            decoration: BoxDecoration(
              border: Border.all(
                color: Colors.black,
                width: 1.5,
              ),
            ),

            child: Icon(
              icono,
              color: Colors.black,
              size: w(context, 26),
            ),
          ),
        ),
      ),
    );
  }


  // RENOMBRAR LOS PUERTOS DEL MÓDULO

  // Muestra el cuadro para cambiarle el nombre a un puerto.
  void _mostrarDialogoRenombrar(
      BuildContext context,
      ModuloPin modulo) {

    showDialog<void>(
      context: context,
      builder: (dialogContext) {

        // Se redibuja solo cuando cambia PuertosConfig.
        return AnimatedBuilder(
          animation: PuertosConfig.instance,
          builder: (_, __) {

            return AlertDialog(

              title: Text(
                'Módulo ${modulo.numero}: renombrar puertos',
              ),

              content: SizedBox(

                width: 360,

                child: SingleChildScrollView(

                  child: Column(

                    mainAxisSize: MainAxisSize.min,

                    children: [

                      for (int i = 1;
                      i <= modulo.cantidadPines;
                      i++)
                        ListTile(

                          contentPadding: EdgeInsets.zero,

                          title: Text(
                            PuertosConfig.instance.nombreDe(
                              modulo.numero,
                              i,
                            ),
                          ),

                          subtitle: PuertosConfig.instance
                              .tieneNombre(modulo.numero, i)
                              ? Text('Puerto $i')
                              : null,

                          trailing: const Icon(Icons.edit),

                          onTap: () {
                            showDialog<void>(
                              context: dialogContext,
                              builder: (_) {
                                return _DialogoNombrePuerto(
                                  modulo: modulo.numero,
                                  puerto: i,
                                );
                              },
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),

              actions: [

                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cerrar'),
                ),
              ],
            );
          },
        );
      },
    );
  }


  // COLUMNA PINES

  // Construye la columna con los nombres de los pines de un módulo.
  Widget _construirColumnaPines(
      BuildContext context) {

    final modulo =
    bluetooth.modulos[
    bluetooth.moduloSeleccionado - 1];


    return Column(

      children: [

        Container(

          height:
          w(context, 72),

          decoration:
          BoxDecoration(

            border:
            Border.all(
              color:
              Colors.black,
              width:
              1.5,
            ),
          ),

          child:
          Center(

            child:
            FittedBox(

              fit: BoxFit.scaleDown,

              child:
              Row(

                mainAxisSize:
                MainAxisSize.min,

                children: [

                  Text(
                    'Pines',

                    style:
                    TextStyle(
                      fontSize:
                      w(context, 24),

                      fontWeight:
                      FontWeight.bold,
                    ),
                  ),

                  // Botones para renombrar y para habilitar o deshabilitar
                  // los puertos del módulo (solo si está conectado).
                  if (modulo.conectado) ...[

                    _botonCabeceraPines(
                      context,
                      icono: Icons.drive_file_rename_outline,
                      mensaje: 'Renombrar puertos',
                      alPresionar: () {
                        _mostrarDialogoRenombrar(context, modulo);
                      },
                    ),

                    _botonCabeceraPines(
                      context,
                      icono: Icons.tune,
                      mensaje: 'Habilitar o deshabilitar puertos',
                      alPresionar: () {
                        _mostrarDialogoPuertos(context, modulo);
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),


        Expanded(

          child:
          !modulo.conectado

              ? Container(

            width:
            double.infinity,

            decoration:
            const BoxDecoration(

              border: Border(
                left:
                BorderSide(
                  color:
                  Colors.black,
                  width:
                  1.5,
                ),

                bottom:
                BorderSide(
                  color:
                  Colors.black,
                  width:
                  1.5,
                ),
              ),
            ),

            child:
            Center(

              child:
              Text(
                '—',

                style:
                TextStyle(
                  fontSize:
                  w(context, 30),
                ),
              ),
            ),
          )

              : Column(

            children:
            List.generate(
              modulo.cantidadPines,
                  (index) {

                return Expanded(

                  child:
                  Container(

                    decoration:
                    const BoxDecoration(

                      border: Border(
                        left:
                        BorderSide(
                          color:
                          Colors.black,
                          width:
                          1.5,
                        ),

                        bottom:
                        BorderSide(
                          color:
                          Colors.black,
                          width:
                          1.5,
                        ),
                      ),
                    ),

                    child:
                    Center(

                      child:
                      FittedBox(

                        fit: BoxFit.scaleDown,

                        child:
                        Text(
                          PuertosConfig.instance.nombreDe(
                            modulo.numero,
                            index + 1,
                          ),

                          style:
                          TextStyle(
                            fontSize:
                            w(context, 21),

                            color:
                            modulo.puertoHabilitado(index + 1)
                                ? Colors.black
                                : Colors.grey.shade500,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }


  // COLUMNA ESTADO

  // Aviso que se abre al tocar el símbolo de advertencia.
  void _mostrarAdvertenciaVoltaje(BuildContext context) {

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          icon: Icon(
            Icons.warning_amber_rounded,
            color: Colors.orange.shade800,
            size: 40,
          ),
          title: const Text('Voltaje referencial'),
          content: const Text(
            'El voltaje que se muestra es solo referencial y no '
                'refleja el verdadero valor de un sensor.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Entendido'),
            ),
          ],
        );
      },
    );
  }

  // Construye la columna con el estado (ON/OFF o voltaje) de los pines de un módulo.
  Widget _construirColumnaEstado(
      BuildContext context) {

    final modulo =
    bluetooth.modulos[
    bluetooth.moduloSeleccionado - 1];


    return Column(

      children: [

        Container(

          height:
          w(context, 72),

          decoration:
          BoxDecoration(

            border:
            Border.all(
              color:
              Colors.black,
              width:
              1.5,
            ),
          ),

          child:
          Center(

            child:
            Row(

              mainAxisSize:
              MainAxisSize.min,

              children: [

                Text(
                  'Estado de los pines',

                  style:
                  TextStyle(
                    fontSize:
                    w(context, 24),

                    fontWeight:
                    FontWeight.bold,
                  ),
                ),

                // Advertencia: solo en módulos de entrada analógica.
                if (modulo.conectado && modulo.tipo == 'AI')
                  Padding(

                    padding:
                    const EdgeInsets.only(left: 10),

                    child:
                    Tooltip(

                      message:
                      'El voltaje observado es referencial y no '
                          'refleja el verdadero valor de un sensor.',

                      triggerMode:
                      TooltipTriggerMode.tap,

                      showDuration:
                      const Duration(seconds: 4),

                      child:
                      GestureDetector(

                        onTap: () {
                          _mostrarAdvertenciaVoltaje(context);
                        },

                        child:
                        Icon(
                          Icons.warning_amber_rounded,
                          color: Colors.orange.shade800,
                          size: w(context, 30),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),


        Expanded(

          child:
          !modulo.conectado

              ? Container(

            width:
            double.infinity,

            decoration:
            const BoxDecoration(

              border: Border(
                right:
                BorderSide(
                  color:
                  Colors.black,
                  width:
                  1.5,
                ),

                bottom:
                BorderSide(
                  color:
                  Colors.black,
                  width:
                  1.5,
                ),
              ),
            ),

            child:
            Center(

              child:
              Text(
                bluetooth.conectado
                    ? 'Error: El módulo no está conectado'
                    : 'Error: El dispositivo no está conectado',

                textAlign:
                TextAlign.center,

                style:
                TextStyle(
                  fontSize:
                  w(context, 22),

                  color:
                  Colors.red,

                  fontWeight:
                  FontWeight.w500,
                ),
              ),
            ),
          )

              : Column(

            children:
            List.generate(
              modulo.cantidadPines,
                  (index) {

                return Expanded(

                  child:
                  Container(

                    decoration:
                    const BoxDecoration(

                      border: Border(
                        right:
                        BorderSide(
                          color:
                          Colors.black,
                          width:
                          1.5,
                        ),

                        bottom:
                        BorderSide(
                          color:
                          Colors.black,
                          width:
                          1.5,
                        ),
                      ),
                    ),

                    child:
                    construirEstadoPin(
                      context,
                      modulo,
                      index,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}


// PANTALLA DE DISEÑO Y CONEXIONES

// Pantalla de Diseño y Conexiones: aquí se colocan los componentes y se conectan con cables a los puertos.
class DesignScreen extends StatefulWidget {

  const DesignScreen({
    super.key,
  });

  @override
  State<DesignScreen> createState() =>
      _DesignScreenState();
}


// Estado de la pantalla de Diseño y Conexiones. Guarda los componentes colocados, los cables y el modo de trabajo actual.
class _DesignScreenState extends State<DesignScreen> {

  // ESTADO PERSISTENTE DE LA INTERFAZ

  static final List<PlacedComponent> _componentesPersistentes = [];

  static bool _mostrarComponentesPersistente = false;

  static String _tipoSeleccionadoPersistente = 'Sensores';

  static PlacedComponent? _componenteSeleccionadoPersistente;

  bool get mostrarComponentes => _mostrarComponentesPersistente;

  set mostrarComponentes(bool valor) {_mostrarComponentesPersistente = valor;}

  String get tipoSeleccionado => _tipoSeleccionadoPersistente;

  set tipoSeleccionado(String valor) {_tipoSeleccionadoPersistente = valor;}

  PlacedComponent? get componenteSeleccionado => _componenteSeleccionadoPersistente;

  set componenteSeleccionado(PlacedComponent? valor) {_componenteSeleccionadoPersistente = valor;}

  List<PlacedComponent> get componentesColocados => _componentesPersistentes;

  // Instancia activa de la pantalla. El NodeFlowEditor usa un controlador
  // estático que puede conservar los eventos de una instancia vieja ya
  // destruida; por eso los eventos llaman siempre a la instancia activa.
  static _DesignScreenState? _activo;

  @override
  // Se ejecuta al abrir la pantalla: prepara el controlador del área de trabajo y los avisos de cambios.
  void initState() {
    super.initState();
    _activo = this;
    AppNav.herramientasVivas++;

    // Fuerza un segundo build justo después del primero para que el
    // editor tome los eventos de ESTA instancia (así no hay que cerrar y
    // abrir la pestaña de información para que funcione).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  // Se ejecuta al cerrar la pantalla: libera los recursos.
  void dispose() {
    _mostrarComponentesPersistente =
        mostrarComponentes;

    _tipoSeleccionadoPersistente =
        tipoSeleccionado;

    _componenteSeleccionadoPersistente =
        componenteSeleccionado;

    AppNav.herramientasVivas--;
    if (_activo == this) {
      _activo = null;
    }

    super.dispose();
  }

  // Manejadores de eventos del editor (llamados por la instancia activa)
  Future<void> _dobleToqueNodo(Node<PlacedComponent> node) async {
    setState(() {
      componenteSeleccionado = node.data;
    });

    if (node.data.component.category == 'Otros') {
      await mostrarDialogoAgregarPines(node);
    }
  }

  // Se ejecuta cuando se crea una conexión nueva entre dos pines.
  void _alCrearConexion() {
    if (mounted) {
      setState(() {});
    }
  }

  // Tocar un cable (solo con el botón Cable activo) ofrece eliminarlo.
  void _tocarCable(Connection conexion) {
    if (_modoCable) {
      _confirmarEliminarCable(conexion);
    }
  }

  // Se ejecuta al tocar el área vacía: en modo Mover lleva el componente elegido al lugar tocado, en los demás casos deselecciona.
  void _tocarCanvas() {
    // Modo mover: mover el componente elegido al lugar tocado.
    if (_modoMover && _nodoAMoverId != null) {
      _moverNodoA(
        _nodoAMoverId!,
        _ultimoToqueGlobal,
      );
      setState(() {
        _nodoAMoverId = null;
      });
      _mensaje('Componente movido.');
      return;
    }

    setState(() {
      componenteSeleccionado = null;
    });
  }

  // COMENZAR / PARAR el sistema (ejecutor global)
  void _alternarEjecucion() {
    final ejecutor = EjecutorGlobal.instance;

    if (ejecutor.corriendo) {
      ejecutor.detener();
      _mensaje('Sistema detenido. Se apagaron las salidas controladas.');
      return;
    }

    final error = ejecutor.iniciar();
    if (error != null) {
      _mensaje(error);
      return;
    }
    _mensaje('Sistema en marcha: enviando órdenes al ESP32.');
  }

  // MOTOR NODE FLOW

  // Tamaño (en unidades del gráfico) del cuadrado de cada componente.
  static const double _nodoAncho = 260;
  static const double _nodoAlto = 260;

  // Diámetro de los puertos DI/DO (antes 9 px por defecto, ahora ~5 veces más).
  static const double _puertoTam = 46;

  // Estilo del nombre dentro del puerto (DI 1, DO 1...).
  static const TextStyle _estiloEtiquetaPuerto = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.bold,
    color: Colors.black,
  );

  // ZOOM: minZoom más bajo permite alejar más el espacio de trabajo,
  // y el zoom inicial ya arranca alejado.
  static final NodeFlowController<PlacedComponent, dynamic>
  _flowController = NodeFlowController<PlacedComponent, dynamic>(
    config: NodeFlowConfig(
      minZoom: 0.2,
      maxZoom: 2.0,
    ),
    initialViewport: GraphViewport(x: 0, y: 0, zoom: 0.6),
  );

  // ASIGNAR PIN DEL COMPONENTE A UN PUERTO DE UN MÓDULO

  // Tipo de módulo que hace falta para cada tipo de pin:
  //  - Entrada del componente (actuador) -> salida DO del módulo
  //  - Salida del componente (sensor)    -> entrada DI del módulo
  //  - Salida analógica del componente   -> entrada AI del módulo
  String? _tipoModuloRequerido(PinModel pin) {
    switch (pin.type) {
      case PinType.digitalInput:
        return 'DO';
      case PinType.digitalOutput:
        return 'DI';
      case PinType.analogOutput:
        return 'AI';
      case PinType.analogInput:
        return null;
    }
  }

  // Devuelve el texto que muestra a qué módulo y puerto está asignado un pin.
  String _textoAsignacion(PlacedComponent comp, PinModel pin) {
    final a = comp.asignaciones[pin.id];
    if (a == null) return '  →  sin asignar';
    return '  →  Módulo ${a.modulo}, Puerto ${a.puerto}';
  }

  // Devuelve el nombre del componente que ya usa ese puerto (o null).
  String? _ocupadoPor(
      PlacedComponent actual, String pinId, int modulo, int puerto) {
    for (final c in componentesColocados) {
      for (final e in c.asignaciones.entries) {
        final esMismo = c.instanceId == actual.instanceId && e.key == pinId;
        if (!esMismo &&
            e.value.modulo == modulo &&
            e.value.puerto == puerto) {
          return '${c.component.name} ${c.instanceNumber} (${e.key})';
        }
      }
    }
    return null;
  }

  // Abre el datasheet de FESTO del componente seleccionado (el mismo
  // link de su QR).
  Future<void> _abrirDatasheet(PlacedComponent componente) async {

    final enlace = CatalogoComponentes.datasheetDe(componente.component);

    if (enlace == null || enlace.isEmpty) {
      _mensaje('Este componente no tiene datasheet.');
      return;
    }

    try {

      final uri = Uri.parse(enlace);

      var abierto = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );

      // Si no hay navegador externo, se prueba el modo por defecto.
      if (!abierto) {
        abierto = await launchUrl(
          uri,
          mode: LaunchMode.platformDefault,
        );
      }

      if (!abierto) {
        _mensaje('No se pudo abrir el datasheet.');
      }

    } catch (e) {

      print('ERROR AL ABRIR EL DATASHEET: $e');

      _mensaje('No se pudo abrir el datasheet.');
    }
  }

  // Muestra el cuadro para asignar un pin de un componente a un módulo y puerto físico.
  Future<void> _asignarPin() async {
    final comp = componenteSeleccionado;
    if (comp == null) return;

    final pines = <PinModel>[...comp.inputs, ...comp.outputs];

    if (pines.isEmpty) {
      _mensaje('Este componente no tiene pines para asignar.');
      return;
    }

    // PASO 1: ELEGIR PIN DEL COMPONENTE
    PinModel? pin;

    if (pines.length == 1) {
      pin = pines.first;
    } else {
      pin = await showDialog<PinModel>(
        context: context,
        builder: (dialogContext) {
          return SimpleDialog(
            title: const Text('¿Qué pin desea asignar?'),
            children: [
              for (final p in pines)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(dialogContext, p),
                  child: Text(
                    '${p.label} (${p.tipoTexto})'
                        '${_textoAsignacion(comp, p)}',
                    style: const TextStyle(fontSize: 18),
                  ),
                ),
            ],
          );
        },
      );
    }

    if (pin == null || !mounted) return;

    final tipoNecesario = _tipoModuloRequerido(pin);

    if (tipoNecesario == null) {
      _mensaje('Las entradas analógicas aún no se pueden asignar a un módulo.');
      return;
    }

    // PASO 2: ELEGIR MÓDULO
    final modulos = BluetoothManager.instance.modulos;

    final moduloElegido = await showDialog<ModuloPin>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: Text('${pin!.label}: elija un módulo'),
          children: [
            for (final m in modulos)
              Builder(builder: (_) {
                final compatible = m.conectado && m.tipo == tipoNecesario;

                String detalle;
                if (!m.conectado) {
                  detalle = 'No conectado';
                } else if (m.tipo != tipoNecesario) {
                  detalle = '${m.tipoTexto} (no compatible, se necesita '
                      '${tipoNecesario == 'DO' ? 'salida' : tipoNecesario == 'DI' ? 'entrada digital' : 'entrada analógica'})';
                } else {
                  detalle = '${m.tipoTexto}, ${m.cantidadPines} puertos';
                }

                return SimpleDialogOption(
                  onPressed: compatible
                      ? () => Navigator.pop(dialogContext, m)
                      : null,
                  child: Opacity(
                    opacity: compatible ? 1.0 : 0.4,
                    child: Text(
                      'Módulo ${m.numero}: $detalle',
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
                );
              }),
            if (pin.id.isNotEmpty && comp.asignaciones.containsKey(pin.id))
              SimpleDialogOption(
                onPressed: () => Navigator.pop(
                  dialogContext,
                  ModuloPin(numero: -1),
                ),
                child: const Text(
                  'Quitar asignación actual',
                  style: TextStyle(fontSize: 18, color: Colors.red),
                ),
              ),
          ],
        );
      },
    );

    if (moduloElegido == null || !mounted) return;

    if (moduloElegido.numero == -1) {
      setState(() {
        comp.asignaciones.remove(pin!.id);
      });
      _mensaje('Asignación de ${pin.label} eliminada.');
      return;
    }

    // PASO 3: ELEGIR PUERTO
    final puerto = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: Text('Módulo ${moduloElegido.numero}: elija un puerto'),
          children: [
            for (int i = 1; i <= moduloElegido.cantidadPines; i++)
              Builder(builder: (_) {
                final ocupado =
                _ocupadoPor(comp, pin!.id, moduloElegido.numero, i);

                // Los puertos deshabilitados (botón junto a "Pines"
                // en Prueba de pines) no se pueden elegir.
                final habilitado = moduloElegido.puertoHabilitado(i);

                final disponible = ocupado == null && habilitado;

                return SimpleDialogOption(
                  onPressed:
                  disponible ? () => Navigator.pop(dialogContext, i) : null,
                  child: Opacity(
                    opacity: disponible ? 1.0 : 0.4,
                    child: Text(
                      !habilitado
                          ? 'Puerto $i (deshabilitado)'
                          : (ocupado == null
                          ? 'Puerto $i'
                          : 'Puerto $i (ocupado por $ocupado)'),
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
                );
              }),
          ],
        );
      },
    );

    if (puerto == null || !mounted) return;

    final asignacionPrevia = comp.asignaciones[pin.id];

    comp.asignaciones[pin.id] = AsignacionPin(
      modulo: moduloElegido.numero,
      puerto: puerto,
    );

    // Una conexión no puede existir a la vez en Diseño y Conexiones y
    // en la programación por bloques.
    final conflicto = conflictoDisenoProgramacion();
    if (conflicto != null) {
      if (asignacionPrevia == null) {
        comp.asignaciones.remove(pin.id);
      } else {
        comp.asignaciones[pin.id] = asignacionPrevia;
      }
      _mensaje(conflicto);
      return;
    }

    setState(() {});

    _mensaje('${pin.label} asignado a Módulo ${moduloElegido.numero}, '
        'Puerto $puerto.');
  }

  bool _modoCable = false;

  // MODO MOVER / MODO CABLE POR TOQUES (alternativa al arrastre)

  bool _modoMover = false;

  // Modo eliminar: toque un componente para eliminarlo.
  bool _modoEliminar = false;

  // Componente que se va a mover (ya tocado, falta tocar el destino).
  String? _nodoAMoverId;

  // Origen del cable (componente + puerto DO ya elegidos).
  String? _cableOrigenNodoId;
  PinModel? _cableOrigenPin;

  // Última posición tocada en pantalla (coordenadas globales).
  Offset _ultimoToqueGlobal = Offset.zero;

  // Muestra un mensaje corto en la parte inferior de la pantalla.
  void _mensaje(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(texto),
        ),
      );
  }

  String get _textoModoActivo {
    if (_modoEliminar) {
      return 'ELIMINAR: toque el componente que quiere eliminar';
    }
    if (_modoMover) {
      return _nodoAMoverId == null
          ? 'MOVER: toque el componente que quiere mover'
          : 'MOVER: ahora toque el lugar vacío de destino';
    }
    if (_modoCable) {
      return _cableOrigenPin == null
          ? 'CABLE: toque el componente de ORIGEN (salida DO)'
          : 'CABLE: toque el componente de DESTINO (entrada DI)';
    }
    return '';
  }

  // Activa o desactiva el modo Mover.
  void _alternarModoMover() {
    setState(() {
      _modoMover = !_modoMover;
      _nodoAMoverId = null;
      if (_modoMover) {
        _modoCable = false;
        _modoEliminar = false;
        _cableOrigenNodoId = null;
        _cableOrigenPin = null;
      }
    });
  }

  // Activa o desactiva el modo Cable.
  void _alternarModoCable() {
    setState(() {
      _modoCable = !_modoCable;
      _cableOrigenNodoId = null;
      _cableOrigenPin = null;
      if (_modoCable) {
        _modoMover = false;
        _modoEliminar = false;
        _nodoAMoverId = null;
      }
    });
  }

  // Activa o desactiva el modo Eliminar.
  void _alternarModoEliminar() {
    setState(() {
      _modoEliminar = !_modoEliminar;
      if (_modoEliminar) {
        _modoCable = false;
        _modoMover = false;
        _nodoAMoverId = null;
        _cableOrigenNodoId = null;
        _cableOrigenPin = null;
      }
    });
  }

  // Coloca el centro del componente donde se tocó.
  void _moverNodoA(String nodeId, Offset posicionGlobal) {
    final destino = _flowController
        .globalToGraph(ScreenPosition(posicionGlobal))
        .offset;

    _flowController.setNodePosition(
      nodeId,
      Offset(destino.dx - 130, destino.dy - 130),
    );
  }

  // Muestra un cuadro para elegir uno de los pines de un componente.
  Future<PinModel?> _elegirPin(String titulo, List<PinModel> pines) {
    return showDialog<PinModel>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: Text(titulo),
          children: [
            for (final p in pines)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, p),
                child: Text(
                  p.label,
                  style: const TextStyle(fontSize: 18),
                ),
              ),
          ],
        );
      },
    );
  }

  // Revisa si una conexión entre dos pines es válida (entrada con salida, mismo tipo de señal) y devuelve el motivo si no lo es.
  String? _validarConexionManual(
      PlacedComponent origen,
      PinModel pinO,
      PlacedComponent destino,
      PinModel pinD) {

    if (origen.instanceId == destino.instanceId) {
      return 'No se puede conectar un componente consigo mismo.';
    }
    if (pinO.type != PinType.digitalOutput) {
      return 'El origen debe ser una salida digital DO.';
    }
    if (pinD.type != PinType.digitalInput) {
      return 'El destino debe ser una entrada digital DI.';
    }
    if (!pinD.conexionesPermitidas.contains(pinO.type)) {
      return 'Este tipo de entrada no acepta este tipo de salida.';
    }

    int enOrigen = 0;
    int enDestino = 0;

    for (final c in _flowController.connections) {
      if (c.sourceNodeId == origen.instanceId && c.sourcePortId == pinO.id) {
        enOrigen++;
      }
      if (c.targetNodeId == destino.instanceId && c.targetPortId == pinD.id) {
        enDestino++;
      }
    }

    if (pinO.maxConnections > 0 && enOrigen >= pinO.maxConnections) {
      return '${pinO.label} ya tiene una conexión.';
    }
    if (pinD.maxConnections > 0 && enDestino >= pinD.maxConnections) {
      return '${pinD.label} ya tiene una conexión.';
    }
    final conflicto = conflictoDisenoProgramacion(
      disenoOrigen: origen,
      disenoOrigenPin: pinO.id,
      disenoDestino: destino,
      disenoDestinoPin: pinD.id,
    );
    if (conflicto != null) {
      return conflicto;
    }

    return null;
  }

  // Crea un cable tocando primero un componente y después el otro (modo Cable).
  Future<void> _cableConToques(Node<PlacedComponent> node) async {
    final comp = node.data;
    final nombre = '${comp.component.name} ${comp.instanceNumber}';

    // PASO 1: ORIGEN
    if (_cableOrigenPin == null) {
      final salidas = comp.outputs
          .where((p) => p.type == PinType.digitalOutput)
          .toList();

      if (salidas.isEmpty) {
        _mensaje('$nombre no tiene salidas DO. Toque un componente con salida.');
        return;
      }

      final pin = await _elegirPin('Puerto de salida de $nombre', salidas);
      if (pin == null) return;

      setState(() {
        _cableOrigenNodoId = node.id;
        _cableOrigenPin = pin;
      });
      _mensaje('Origen: $nombre (${pin.label}). Ahora toque el componente destino.');
      return;
    }

    // PASO 2: DESTINO
    if (node.id == _cableOrigenNodoId) {
      _mensaje('Elija un componente distinto al de origen.');
      return;
    }

    final entradas = comp.inputs
        .where((p) => p.type == PinType.digitalInput)
        .toList();

    if (entradas.isEmpty) {
      _mensaje('$nombre no tiene entradas DI.');
      return;
    }

    final pinDestino =
    await _elegirPin('Puerto de entrada de $nombre', entradas);
    if (pinDestino == null) return;

    PlacedComponent? origenComp;
    for (final c in componentesColocados) {
      if (c.instanceId == _cableOrigenNodoId) {
        origenComp = c;
      }
    }
    if (origenComp == null) {
      setState(() {
        _cableOrigenNodoId = null;
        _cableOrigenPin = null;
      });
      return;
    }

    final error = _validarConexionManual(
        origenComp, _cableOrigenPin!, comp, pinDestino);

    if (error != null) {
      _mensaje(error);
      return;
    }

    _flowController.addConnection(
      Connection(
        id: 'cable_${DateTime.now().microsecondsSinceEpoch}',
        sourceNodeId: _cableOrigenNodoId!,
        sourcePortId: _cableOrigenPin!.id,
        targetNodeId: node.id,
        targetPortId: pinDestino.id,
      ),
    );

    setState(() {
      _cableOrigenNodoId = null;
      _cableOrigenPin = null;
    });
    _mensaje('Conexión creada.');
  }

  // ELIMINAR UN CABLE (con el botón Cable activado, toque el cable)

  // Devuelve un texto que describe el extremo de un cable (componente y pin).
  String _describirPuertoCable(String nodoId, String puertoId) {

    for (final c in componentesColocados) {

      if (c.instanceId == nodoId) {

        final pin = _buscarPin(c, puertoId);

        return '${c.component.name} ${c.instanceNumber} '
            '(${pin?.label ?? puertoId})';
      }
    }

    return puertoId;
  }


  // Pide confirmación antes de eliminar un cable.
  Future<void> _confirmarEliminarCable(Connection conexion) async {

    final origen = _describirPuertoCable(
      conexion.sourceNodeId,
      conexion.sourcePortId,
    );

    final destino = _describirPuertoCable(
      conexion.targetNodeId,
      conexion.targetPortId,
    );

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {

        return AlertDialog(

          title: const Text('Eliminar conexión'),

          content: Text(
            '¿Desea eliminar la conexión?\n\n$origen\n→ $destino',
          ),

          actions: [

            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),

            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, true),
              child: const Text('Eliminar'),
            ),
          ],
        );
      },
    );

    if (confirmar != true || !mounted) return;

    _flowController.removeConnection(conexion.id);

    setState(() {});

    _mensaje('Conexión eliminada.');
  }


  // Decide qué hacer cuando se toca un componente según el modo activo (mover, cable o eliminar).
  Future<void> _manejarToqueNodo(Node<PlacedComponent> node) async {
    setState(() {
      componenteSeleccionado = node.data;
    });

    if (_modoMover) {
      setState(() {
        _nodoAMoverId = node.id;
      });
      return;
    }

    if (_modoEliminar) {
      await eliminarComponenteSeleccionado();
      return;
    }

    if (_modoCable) {
      await _cableConToques(node);
    }
  }


  // ESCALA RESPONSIVA


  // Factor de escala según el tamaño de la pantalla.
  double escala(BuildContext context) {

    final ancho = MediaQuery.of(context).size.width;
    return (ancho / 2521.0).clamp(0.55, 1.0);
  }


  // Escala un valor con ese factor.
  double w(BuildContext context, double valor,) {

    return valor * escala(context);
  }


  // CATEGORÍAS


  List<ComponentModel> get componentesCategoria {

    return componentRegistry.values.where(
          (componente) => componente.category == tipoSeleccionado,
    ).toList();
  }


  // OBTENER COMPONENTE DESDE EL REGISTRO


  ComponentModel? obtenerComponente(String id) {return componentRegistry[id];}


  // CREAR PUERTO NODE FLOW

  // Crea el puerto visual (punto de conexión) de un pin para el área de nodos y cables.
  static Port _crearPuertoNodeFlow({
    required PinModel pin,
    required bool esSalida,
    required int indice,
    required int cantidad,
    required PortPosition posicion,
  }) {
    final Color colorBorde = esSalida ? Colors.red : Colors.blue;
    final Color colorRelleno =
    esSalida ? Colors.red.shade100 : Colors.blue.shade100;
    final Color colorConectado =
    esSalida ? Colors.red.shade300 : Colors.blue.shade300;

    // POSICIÓN DEL PUERTO
    //
    // El offset indica dónde va el CENTRO del puerto medido desde
    // la esquina superior izquierda del componente:
    //  - Puertos abajo/arriba: dx = posición horizontal, dy = 0 (sobre el borde)
    //  - Puertos izquierda/derecha: dy = posición vertical, dx = 0
    // Así los puertos quedan centrados en la parte de abajo del cuadrado.

    final Offset offset;

    if (posicion == PortPosition.bottom || posicion == PortPosition.top) {

      double separacion = 0;

      if (cantidad > 1) {
        final maxima = (_nodoAncho - _puertoTam - 24) / (cantidad - 1);
        separacion = maxima < 80 ? maxima : 80;
      }

      offset = Offset(
        _nodoAncho / 2 + (indice - (cantidad - 1) / 2) * separacion,
        0,
      );

    } else {

      double separacion = 0;

      if (cantidad > 1) {
        final maxima = (_nodoAlto - _puertoTam - 24) / (cantidad - 1);
        separacion = maxima < 70 ? maxima : 70;
      }

      offset = Offset(
        0,
        _nodoAlto / 2 + (indice - (cantidad - 1) / 2) * separacion,
      );
    }

    return Port(
      id: pin.id,
      name: pin.label,

      type: esSalida
          ? PortType.output
          : PortType.input,

      position: posicion,

      offset: offset,

      multiConnections:
      pin.maxConnections > 1,

      // Puerto grande para poder presionarlo con el dedo.
      size: const Size(_puertoTam, _puertoTam),

      // Muestra el nombre del puerto (DI 1, DO 1...).
      showLabel: true,

      shape: MarkerShapes.circle,

      theme: PortTheme.light.copyWith(
        size: const Size(_puertoTam, _puertoTam),
        color: colorRelleno,
        connectedColor: colorConectado,
        highlightColor: Colors.orange,
        highlightBorderColor: Colors.black,
        borderColor: colorBorde,
        borderWidth: 3,
        labelTextStyle: _estiloEtiquetaPuerto,
        labelOffset: 4,
      ),
    );
  }

// BUSCAR PIN

  // Busca un pin de un componente por su identificador.
  PinModel? _buscarPin(
      PlacedComponent componente,
      String pinId) {

    for (final pin
    in componente.inputs) {

      if (pin.id == pinId) {
        return pin;
      }
    }

    for (final pin
    in componente.outputs) {

      if (pin.id == pinId) {
        return pin;
      }
    }

    return null;
  }

  ConnectionValidationResult
  _validarInicioConexion(
      ConnectionStartContext<PlacedComponent> context,
      ) {

    // EL BOTÓN CABLE DEBE ESTAR ACTIVADO

    if (!_modoCable) {

      return ConnectionValidationResult.deny(

        reason:
        'Active el botón Cable para realizar una conexión.',

        showMessage:
        true,
      );
    }

    // SOLAMENTE SE PUEDE EMPEZAR DESDE UNA SALIDA

    if (!context.isOutputPort) {

      return ConnectionValidationResult.deny(

        reason:
        'Debe comenzar la conexión desde un puerto DO.',

        showMessage:
        true,
      );
    }

    // BUSCAR PIN

    final pin =
    _buscarPin(
      context.sourceNode.data,
      context.sourcePort.id,
    );

    if (pin == null) {

      return ConnectionValidationResult.deny(

        reason:
        'Puerto no válido.',

        showMessage:
        true,
      );
    }

    // EL ORIGEN DEBE SER DIGITAL OUTPUT

    if (pin.type !=
        PinType.digitalOutput) {

      return ConnectionValidationResult.deny(

        reason:
        'Solo se puede comenzar desde una salida digital DO.',

        showMessage:
        true,
      );
    }

    // LÍMITE DE CONEXIONES DEL DO

    if (pin.maxConnections > 0 &&
        context.existingConnections.length >=
            pin.maxConnections) {

      return ConnectionValidationResult.deny(

        reason:
        '${pin.label} ya tiene una conexión.',

        showMessage:
        true,
      );
    }

    return ConnectionValidationResult.allow();
  }

  // VALIDAR CONEXIÓN

  ConnectionValidationResult
  _validarConexion(ConnectionCompleteContext<PlacedComponent>   context) {

    // No permitir conexión del componente consigo mismo

    if (context.isSelfConnection) {

      return ConnectionValidationResult.deny(
        reason:
        'No se puede conectar un componente consigo mismo.',

        showMessage:
        true,
      );
    }

    // Solamente salida → entrada

    if (!context.isOutputToInput) {

      return ConnectionValidationResult.deny(
        reason:
        'Solo se permite conectar una salida con una entrada.',

        showMessage:
        true,
      );
    }

    final origen =
        context.sourceNode.data;

    final destino =
        context.targetNode.data;

    final pinOrigen =
    _buscarPin(
      origen,
      context.sourcePort.id,
    );

    final pinDestino =
    _buscarPin(
      destino,
      context.targetPort.id,
    );

    if (pinOrigen == null ||
        pinDestino == null) {

      return ConnectionValidationResult.deny(
        reason:
        'Puerto no válido.',

        showMessage:
        true,
      );
    }

    // Verificar que realmente sea DO → DI

    if (pinOrigen.type !=
        PinType.digitalOutput) {

      return ConnectionValidationResult.deny(
        reason:
        'El puerto de origen debe ser una salida digital.',

        showMessage:
        true,
      );
    }

    if (pinDestino.type !=
        PinType.digitalInput) {

      return ConnectionValidationResult.deny(
        reason:
        'El puerto de destino debe ser una entrada digital.',

        showMessage:
        true,
      );
    }

    // Verificar compatibilidad definida por el componente

    if (!pinDestino
        .conexionesPermitidas
        .contains(
      pinOrigen.type,
    )) {

      return ConnectionValidationResult.deny(
        reason:
        'Este tipo de entrada no acepta este tipo de salida.',

        showMessage:
        true,
      );
    }

    // LÍMITE DE CONEXIONES DEL DESTINO

    if (pinDestino.maxConnections > 0 &&
        context.existingTargetConnections.length >=
            pinDestino.maxConnections) {

      return ConnectionValidationResult.deny(
        reason:
        '${pinDestino.label} ya tiene una conexión.',

        showMessage:
        true,
      );
    }

    // LÍMITE DE CONEXIONES DEL ORIGEN

    if (pinOrigen.maxConnections > 0 &&
        context.existingSourceConnections.length >=
            pinOrigen.maxConnections) {

      return ConnectionValidationResult.deny(
        reason:
        '${pinOrigen.label} ya tiene una conexión.',

        showMessage:
        true,
      );
    }

    // La misma conexión no puede existir en la programación
    // por bloques (conflicto Diseño <-> Programación)
    final conflicto = conflictoDisenoProgramacion(
      disenoOrigen: origen,
      disenoOrigenPin: pinOrigen.id,
      disenoDestino: destino,
      disenoDestinoPin: pinDestino.id,
    );
    if (conflicto != null) {
      return ConnectionValidationResult.deny(
        reason: conflicto,
        showMessage: true,
      );
    }

    return ConnectionValidationResult.allow();
  }

// AGREGAR PINES A COMPONENTES "OTROS"

  // Muestra el cuadro para agregar pines extra a un componente.
  Future<void> mostrarDialogoAgregarPines(
      Node<PlacedComponent> node) async {

    final componente =
        node.data;

    if (componente.component.category !=
        'Otros') {
      return;
    }

    final accion =
    await showDialog<String>(
      context: context,

      builder:
          (dialogContext) {

        return AlertDialog(
          title:
          const Text(
            'Agregar conexión',
          ),

          content:
          const Text(
            'Seleccione qué tipo de puerto desea agregar:',
          ),

          actions: [

            TextButton(
              onPressed: () {
                Navigator.pop(
                  dialogContext,
                  'entrada',
                );
              },

              child:
              const Text(
                'Entrada digital',
              ),
            ),

            TextButton(
              onPressed: () {
                Navigator.pop(
                  dialogContext,
                  'salida',
                );
              },

              child:
              const Text(
                'Salida digital',
              ),
            ),

            TextButton(
              onPressed: () {
                Navigator.pop(
                  dialogContext,
                );
              },

              child:
              const Text(
                'Cancelar',
              ),
            ),
          ],
        );
      },
    );

    if (accion == null) {
      return;
    }

    if (accion == 'entrada') {

      final numero =
          componente.inputs.length + 1;

      componente.inputs.add(
        PinModel(
          id:
          'di_$numero',

          label:
          'DI $numero',

          type:
          PinType.digitalInput,

          maxConnections:
          1,

          conexionesPermitidas: {
            PinType.digitalOutput,
          },
        ),
      );
    }

    if (accion == 'salida') {

      final numero =
          componente.outputs.length + 1;

      componente.outputs.add(
        PinModel(
          id:
          'do_$numero',

          label:
          'DO $numero',

          type:
          PinType.digitalOutput,

          maxConnections:
          1,
        ),
      );
    }

    _flowController.setNodePorts(
      node.id,
      _crearPuertosNodeFlow(
        componente,
      ),
    );

    _flowController.notifyNodeDataChanged(
      node.id,
    );

    setState(() {});
  }

  // CREAR PUERTOS DEL COMPONENTE


  // Crea todos los puertos visuales de un componente colocado.
  static List<Port> _crearPuertosNodeFlow(PlacedComponent componente) {

    final List<Port> puertos = [];

    final bool soloEntradas = componente.outputs.isEmpty;

    final bool soloSalidas = componente.inputs.isEmpty;

    // ENTRADAS

    final posicionEntradas = soloEntradas
        ? PortPosition.bottom
        : PortPosition.left;

    for (int i = 0; i < componente.inputs.length; i++) {

      puertos.add(
        _crearPuertoNodeFlow(
          pin: componente.inputs[i],
          esSalida: false,
          indice: i,
          cantidad: componente.inputs.length,
          posicion: posicionEntradas,
        ),
      );
    }

    // SALIDAS

    final posicionSalidas = soloSalidas
        ? PortPosition.bottom
        : PortPosition.right;

    for (int i = 0; i < componente.outputs.length; i++) {

      puertos.add(
        _crearPuertoNodeFlow(
          pin: componente.outputs[i],
          esSalida: true,
          indice: i,
          cantidad: componente.outputs.length,
          posicion: posicionSalidas,
        ),
      );
    }

    return puertos;
  }


  // CREAR NODE

  // Crea el nodo que representa un componente en el área de trabajo.
  static Node<PlacedComponent> _crearNode(PlacedComponent componente, Offset posicion) {
    final puertos = _crearPuertosNodeFlow(componente);

    return Node<PlacedComponent>(
      id: componente.instanceId,
      type: componente.component.id,
      position: posicion,
      size: const Size(260, 260),
      data: componente,
      ports: puertos, // Se pasa la lista completa de puertos aquí
    );
  }

  // AÑADIR UN COMPONENTE DESDE LA PANTALLA DE ESCANEO DE QR
  //
  // Es estático porque la pantalla de Diseño y conexiones no está
  // abierta en ese momento: el componente se guarda en la lista
  // persistente y en el controlador estático, y aparece al abrirla.

  // Cantidad de componentes añadidos por QR (para no apilarlos).
  static int _anadidosPorQR = 0;

  // Crea un componente colocado a partir de uno escaneado con el QR.
  static PlacedComponent anadirComponenteDesdeQR(ComponentModel componente) {

    int siguienteNumero = 1;

    for (final existente in _componentesPersistentes) {
      if (existente.component.id == componente.id &&
          existente.instanceNumber >= siguienteNumero) {
        siguienteNumero = existente.instanceNumber + 1;
      }
    }

    final nuevo = PlacedComponent(
      instanceId: '${componente.id}_${DateTime.now().microsecondsSinceEpoch}',
      component: componente,
      instanceNumber: siguienteNumero,
    );

    final n = _anadidosPorQR++;

    final posicion = Offset(
      60.0 + (n % 4) * 320.0,
      60.0 + (n ~/ 4) * 320.0,
    );

    _componentesPersistentes.add(nuevo);

    _flowController.addNode(_crearNode(nuevo, posicion));

    _componenteSeleccionadoPersistente = nuevo;

    return nuevo;
  }

  // Coloca un componente nuevo en el área de trabajo en la posición donde se soltó.
  void colocarComponenteEnCanvas(ComponentModel componente, Offset posicionGlobal,) {

    final posicion = _flowController.globalToGraph(
      ScreenPosition(posicionGlobal,),
    )
        .offset;

    // CALCULAR EL SIGUIENTE NÚMERO DE ESTE TIPO DE COMPONENTE

    int siguienteNumero = 1;

    for (final existente in componentesColocados) {

      if (existente.component.id == componente.id) {

        if (existente.instanceNumber >= siguienteNumero) {

          siguienteNumero = existente.instanceNumber + 1;
        }
      }
    }

    // CREAR COMPONENTE

    final nuevo = PlacedComponent(

      instanceId: '${componente.id}_${DateTime.now().microsecondsSinceEpoch}',

      component: componente,

      instanceNumber: siguienteNumero,

    );

    // GUARDAR COMPONENTE

    componentesColocados.add(nuevo,);

    // POSICIÓN

    final posicionNodo = Offset(posicion.dx - 130, posicion.dy - 130,);

    // AÑADIR AL NODE FLOW

    _flowController.addNode(_crearNode(
      nuevo,
      posicionNodo,
    ),
    );

    setState(() {componenteSeleccionado = nuevo;});
  }


  // CABECERA

  // Construye la cabecera de la pantalla de Diseño y Conexiones.
  Widget construirCabecera(BuildContext context) {

    final size = MediaQuery.of(context).size;

    final alto = (size.height * 0.105).clamp(65.0, 110.0);

    final iconSize =(alto * 0.48).clamp(28.0, 52.0);

    final margen = (size.width * 0.015).clamp(12.0, 30.0);

    return Container(

      height: alto,

      decoration:
      const BoxDecoration(

        border:
        Border(
          bottom:
          BorderSide(
            color:
            Colors.black,
            width:
            1.5,
          ),
        ),
      ),

      child:
      Row(

        children: [

          // VOLVER

          SizedBox(

            width:
            (size.width * 0.055)
                .clamp(
              65.0,
              120.0,
            ),

            child:
            IconButton(

              iconSize:
              iconSize,

              padding:
              EdgeInsets.only(
                left:
                margen,
              ),

              icon:
              const Icon(
                Icons.arrow_back,
                color:
                Colors.black,
              ),

              tooltip:
              'Volver a inicio',

              onPressed: () {
                AppNav.irAInicio(context);
              },
            ),
          ),


          // PROGRAMACIÓN

          Expanded(

            child:
            IconButton(

              iconSize:
              iconSize,

              icon:
              const Icon(
                Icons.code,
                color:
                Colors.black,
              ),

              tooltip:
              'Programación por bloques',

              onPressed: () {
                AppNav.cambiarA(
                  context,
                  const ProgrammingScreen(),
                );
              },
            ),
          ),


          // MONITOREO

          Expanded(

            child:
            IconButton(

              iconSize:
              iconSize,

              icon:
              const Icon(
                Icons.monitor_heart_outlined,
                color:
                Colors.black,
              ),

              tooltip:
              'Monitoreo síncrono',

              onPressed: () {
                AppNav.cambiarA(
                  context,
                  const MonitoreoScreen(),
                );
              },
            ),
          ),


          // TÍTULO

          Expanded(

            flex:
            2,

            child:
            Center(

              child:
              Text(

                'Diseño y Conexiones',

                textAlign:
                TextAlign.center,

                style:
                TextStyle(

                  fontSize:
                  (alto * 0.30)
                      .clamp(
                    18.0,
                    32.0,
                  ),

                  fontWeight:
                  FontWeight.w500,

                  color:
                  Colors.black,
                ),
              ),
            ),
          ),


          // COMPONENTES

          Expanded(

            child:
            IconButton(

              iconSize:
              iconSize,

              icon:
              const Icon(
                Icons.list,
                color:
                Colors.black,
              ),

              tooltip:
              'Componentes',

              onPressed: () {

                setState(() {

                  mostrarComponentes =
                  !mostrarComponentes;

                });

              },
            ),
          ),


          // COMENZAR

          SizedBox(
            width:
            (size.width * 0.07)
                .clamp(
              80.0,
              140.0,
            ),
            child: AnimatedBuilder(
              animation: EjecutorGlobal.instance,
              builder: (context, _) {
                final corriendo = EjecutorGlobal.instance.corriendo;
                return Tooltip(
                  message: corriendo ? 'Parar' : 'Comenzar',
                  child: InkWell(
                    onTap: _alternarEjecucion,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          corriendo
                              ? Icons.stop_circle_outlined
                              : Icons.play_circle_outline,
                          size: iconSize,
                          color: corriendo ? Colors.red : Colors.black,
                        ),
                        Text(
                          corriendo ? 'Parar' : 'Comenzar',
                          style: TextStyle(
                            fontSize: (alto * 0.17).clamp(10.0, 14.0),
                            fontWeight: FontWeight.w500,
                            color: corriendo ? Colors.red : Colors.black,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }


  // BARRA DE HERRAMIENTAS

  // Construye la barra de herramientas (mover, cable, eliminar, comenzar).
  Widget construirHerramientas(
      BuildContext context) {

    final ancho =
        MediaQuery.of(context).size.width;

    final anchoBoton =
    (ancho * 0.045)
        .clamp(
      48.0,
      75.0,
    );

    final tamanoIcono =
    (ancho * 0.018)
        .clamp(
      20.0,
      32.0,
    );


    return Container(

      height:
      w(
        context,
        65,
      ).clamp(
        48.0,
        75.0,
      ),

      decoration:
      const BoxDecoration(

        border:
        Border(
          bottom:
          BorderSide(
            color:
            Colors.black,
            width:
            1.5,
          ),
        ),
      ),

      child:
      Row(

        children: [

          // DESHACER

          SizedBox(

            width:
            anchoBoton,

            child:
            IconButton(

              padding:
              EdgeInsets.zero,

              iconSize:
              tamanoIcono,

              icon:
              const Icon(
                Icons.undo,
                color:
                Colors.black,
              ),

              tooltip:
              'Deshacer',

              onPressed: () {},
            ),
          ),


          // REHACER

          SizedBox(

            width:
            anchoBoton,

            child:
            IconButton(

              padding:
              EdgeInsets.zero,

              iconSize:
              tamanoIcono,

              icon:
              const Icon(
                Icons.redo,
                color:
                Colors.black,
              ),

              tooltip:
              'Rehacer',

              onPressed: () {},
            ),
          ),


          // NOMBRE DEL COMPONENTE

          Expanded(

            child:
            Container(

              decoration:
              mostrarComponentes

                  ? const BoxDecoration(
                border:
                Border(
                  right:
                  BorderSide(
                    color:
                    Colors.black,
                    width:
                    1.5,
                  ),
                ),
              )

                  : null,

              padding:
              EdgeInsets.symmetric(
                horizontal:
                w(
                  context,
                  20,
                ).clamp(
                  10.0,
                  25.0,
                ),
              ),

              alignment:
              Alignment.centerLeft,

              child:
              Text(

                componenteSeleccionado
                    ?.component.name ??
                    'Nombre del componente',

                maxLines:
                1,

                overflow:
                TextOverflow.ellipsis,

                style:
                TextStyle(

                  fontSize:
                  w(
                    context,
                    22,
                  ).clamp(
                    14.0,
                    24.0,
                  ),

                  color:
                  Colors.black,

                  fontWeight:
                  FontWeight.w500,
                ),
              ),
            ),
          ),


          // CATEGORÍAS

          if (mostrarComponentes) ...[

            Expanded(
              child:
              construirBotonCategoria(
                context,
                'Sensores',
              ),
            ),

            Expanded(
              child:
              construirBotonCategoria(
                context,
                'Actuadores',
              ),
            ),

            Expanded(
              child:
              construirBotonCategoria(
                context,
                'Otros',
              ),
            ),
          ],
        ],
      ),
    );
  }


  // BOTÓN DE CATEGORÍA

  // Construye el botón de una categoría de componentes.
  Widget construirBotonCategoria(
      BuildContext context,
      String nombre) {

    final seleccionado =
        tipoSeleccionado ==
            nombre;


    return GestureDetector(

      onTap: () {

        setState(() {

          tipoSeleccionado =
              nombre;

        });

      },

      child:
      Container(

        decoration:
        BoxDecoration(

          color:
          seleccionado
              ? Colors.black
              : Colors.white,
        ),

        alignment:
        Alignment.center,

        child:
        Text(

          nombre,

          textAlign:
          TextAlign.center,

          style:
          TextStyle(

            fontSize:
            w(
              context,
              17,
            ).clamp(
              11.0,
              18.0,
            ),

            color:
            seleccionado
                ? Colors.white
                : Colors.black,

            fontWeight:
            seleccionado
                ? FontWeight.bold
                : FontWeight.normal,
          ),
        ),
      ),
    );
  }


  // LISTA LATERAL DE COMPONENTES

  // Construye la lista de componentes de la categoría seleccionada.
  Widget construirListaComponentes(
      BuildContext context) {

    final componentes =
        componentesCategoria;


    return Expanded(

      child:
      ListView.builder(

        padding:
        EdgeInsets.all(
          w(
            context,
            12,
          ).clamp(
            8.0,
            15.0,
          ),
        ),

        itemCount:
        componentes.length,

        itemBuilder:
            (context, index) {

          final componente =
          componentes[index];


          return Padding(

            padding:
            EdgeInsets.only(
              bottom:
              w(
                context,
                12,
              ).clamp(
                8.0,
                14.0,
              ),
            ),

            child:
            LongPressDraggable<ComponentModel>(

              data:
              componente,

              dragAnchorStrategy:
              pointerDragAnchorStrategy,

              feedback:
              Material(

                color:
                Colors.transparent,

                child:
                construirVistaComponente(
                  context,
                  componente,
                  false,
                ),
              ),

              child:
              Container(

                padding:
                EdgeInsets.all(
                  w(
                    context,
                    10,
                  ).clamp(
                    7.0,
                    12.0,
                  ),
                ),

                decoration:
                BoxDecoration(

                  border:
                  Border.all(
                    color:
                    Colors.black,
                    width:
                    1.5,
                  ),
                ),

                child:
                Row(

                  children: [

                    construirMiniatura(
                      context,
                      componente,
                    ),

                    SizedBox(
                      width:
                      w(
                        context,
                        12,
                      ).clamp(
                        8.0,
                        14.0,
                      ),
                    ),

                    Expanded(

                      child:
                      Text(

                        componente.name,

                        style:
                        TextStyle(

                          fontSize:
                          w(
                            context,
                            18,
                          ).clamp(
                            12.0,
                            20.0,
                          ),

                          color:
                          Colors.black,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }


  // MINIATURA

  // Construye la imagen en miniatura de un componente.
  Widget construirMiniatura(
      BuildContext context,
      ComponentModel componente) {

    return SizedBox(

      width:
      w(
        context,
        70,
      ).clamp(
        45.0,
        75.0,
      ),

      height:
      w(
        context,
        55,
      ).clamp(
        40.0,
        60.0,
      ),

      child:
      ImagenComponente(
        modelo: componente,
        tamanoIcono: w(context, 40).clamp(28.0, 42.0),
      ),
    );
  }


  // PANEL LATERAL

  // Construye el panel lateral con los componentes disponibles para arrastrar.
  Widget construirPanelComponentes(
      BuildContext context) {

    return Container(

      decoration:
      const BoxDecoration(

        border:
        Border(
          left:
          BorderSide(
            color:
            Colors.black,
            width:
            1.5,
          ),
        ),
      ),

      child:
      Column(

        children: [

          construirListaComponentes(
            context,
          ),

        ],
      ),
    );
  }


  // VISTA DEL COMPONENTE EN EL ÁREA DE TRABAJO

  Widget construirVistaComponente(BuildContext context,
      ComponentModel componente, bool mostrarEstado) {

    return Container(

      width:
      230,

      padding:
      const EdgeInsets.all(10),

      decoration:
      BoxDecoration(

        color:
        Colors.white,

        border:
        Border.all(
          color:
          Colors.black,
          width:
          1.5,
        ),
      ),

      child:
      Column(

        mainAxisSize:
        MainAxisSize.min,

        children: [

          if (mostrarEstado)

            Container(

              width:
              double.infinity,

              padding:
              const EdgeInsets.symmetric(
                vertical:
                4,
              ),

              child:
              const Text(

                'OFF',

                textAlign:
                TextAlign.center,

                style:
                TextStyle(

                  fontSize:
                  14,

                  fontWeight:
                  FontWeight.bold,

                  color:
                  Colors.black,
                ),
              ),
            ),


          SizedBox(

            height:
            105,

            child:
            ImagenComponente(
              modelo: componente,
              tamanoIcono: 65,
            ),
          ),


          const SizedBox(
            height:
            5,
          ),


          Text(

            componente.name,

            textAlign:
            TextAlign.center,

            maxLines:
            2,

            overflow:
            TextOverflow.ellipsis,

            style:
            const TextStyle(

              fontSize:
              14,

              fontWeight:
              FontWeight.w500,

              color:
              Colors.black,
            ),
          ),


          const SizedBox(
            height:
            8,
          ),


          // PINES

          Row(

            mainAxisAlignment:
            MainAxisAlignment.center,

            children: [

              ...componente.inputs.map(
                    (pin) =>
                    _construirIndicadorPin(
                      pin,
                    ),
              ),

              ...componente.outputs.map(
                    (pin) =>
                    _construirIndicadorPin(
                      pin,
                    ),
              ),
            ],
          ),
        ],
      ),
    );
  }

// VISTA VISUAL DEL NODE FLOW

  // Construye el widget de un nodo para el área de trabajo.
  Widget construirNodeFlow(BuildContext context, Node<PlacedComponent> node) {
    // Se redibuja solo cuando cambia el estado del sistema (ON/OFF).
    return AnimatedBuilder(
      animation: EjecutorGlobal.instance,
      builder: (context, _) => _construirContenidoNodo(context, node),
    );
  }

  // Construye el contenido de un componente: su imagen, nombre, estado y pines.
  Widget _construirContenidoNodo(BuildContext context, Node<PlacedComponent> node) {

    final componente = node.data;

    final modelo = componente.component;

    final bool activo = componente.activo;

    // Sensor analógico (presión): una sola imagen y la medida
    // (en bar) arriba del bloque, en lugar de ON/OFF.
    final String? medidaAnalogica =
    EjecutorGlobal.instance.textoMedidaAnalogica(componente);

    // Imagen según el estado: apagado / encendido.
    final String imagen = activo && modelo.imageOnAsset != null
        ? modelo.imageOnAsset!
        : modelo.imageAsset;

    return Container(

      width: 260,

      height: 260,

      padding: const EdgeInsets.all(10),

      // ISA-101: fondo gris claro y borde de bajo contraste. El estado
      // se ve en la imagen, no en el color del bloque.
      decoration: BoxDecoration(

        color: kIsaFondo,

        border: Border.all(
          color: node.isSelected ? Colors.black : kIsaBorde,
          width: node.isSelected ? 2.5 : 1.5,
        ),
      ),

      child: Column(

        mainAxisAlignment: MainAxisAlignment.start,

        children: [

          // MEDIDA ANALÓGICA (arriba del bloque)

          if (medidaAnalogica != null) ...[

            Container(

              width: double.infinity,

              height: 30,

              alignment: Alignment.center,

              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: kIsaBorde, width: 1.2),
              ),

              child: Text(
                medidaAnalogica == '--'
                    ? '-- ${componente.unidadMedida}'
                    : medidaAnalogica,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: kIsaTexto,
                ),
              ),
            ),

            const SizedBox(height: 4),
          ],

          // NOMBRE + NÚMERO

          SizedBox(

            width: double.infinity,

            height: 28,

            child: Text(

              '${modelo.name} ${componente.instanceNumber}',

              textAlign: TextAlign.center,

              maxLines: 1,

              overflow: TextOverflow.ellipsis,

              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: kIsaTexto,
              ),
            ),
          ),

          // CUADRADO DE IMAGEN

          Container(

            width: 145,

            height: 145,

            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: kIsaBorde, width: 1.2),
            ),

            alignment: Alignment.center,

            child: Padding(

              padding: const EdgeInsets.all(8),

              child: ImagenComponente(
                modelo: modelo,
                asset: imagen,
                encendido: activo,
                colorLed: componente.colorLed,
                tamanoIcono: 70,
              ),
            ),
          ),

          // ESTADO ON / OFF (los sensores analógicos no lo llevan)

          if (medidaAnalogica == null) ...[

            const SizedBox(height: 6),

            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 3,
              ),
              decoration: BoxDecoration(
                color: activo ? kIsaOn : Colors.grey.shade300,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                activo ? 'ON' : 'OFF',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: activo ? Colors.white : kIsaTexto,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // INDICADOR DE PIN

  // Construye el indicador de un pin (nombre, puerto asignado y estado).
  Widget _construirIndicadorPin(
      PinModel pin) {

    final bool esEntrada =
        pin.type ==
            PinType.digitalInput ||
            pin.type ==
                PinType.analogInput;


    return Container(

      margin:
      const EdgeInsets.symmetric(
        horizontal:
        4,
      ),

      child:
      Column(

        children: [

          Container(

            width:
            14,

            height:
            14,

            decoration:
            BoxDecoration(

              shape:
              BoxShape.circle,

              border:
              Border.all(
                color:
                esEntrada
                    ? Colors.black
                    : Colors.blue,
                width:
                2,
              ),
            ),
          ),

          const SizedBox(
            height:
            3,
          ),

          Text(

            pin.label,

            style:
            TextStyle(

              fontSize:
              10,

              fontWeight:
              FontWeight.bold,

              color:
              esEntrada
                  ? Colors.black
                  : Colors.blue,
            ),
          ),
        ],
      ),
    );
  }

  // CALIBRAR EL SENSOR DE PRESIÓN

  // Abre el cuadro para calibrar el sensor de presión (parámetros A y B).
  Future<void> _abrirCalibracion(PlacedComponent componente) async {

    final resultado = await showDialog<_ResultadoCalibracion>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return _DialogoCalibracion(componente: componente);
      },
    );

    if (resultado == null || !mounted) {
      return;
    }

    setState(() {
      componente.calibA = resultado.a;
      componente.calibB = resultado.b;
      componente.calibR2 = resultado.r2;
      componente.calibPuntos = resultado.puntos;
      componente.calibManual = resultado.manual;
    });

    if (resultado.restablecer) {

      _mensaje('Calibración restablecida a los valores de fábrica.');

    } else if (resultado.manual) {

      _mensaje(
        'Valores elegidos: A = ${resultado.a.toStringAsFixed(4)}, '
            'B = ${resultado.b.toStringAsFixed(4)}.',
      );

    } else {

      _mensaje(
        'Calibración aplicada: A = ${resultado.a.toStringAsFixed(4)}, '
            'B = ${resultado.b.toStringAsFixed(4)}, '
            'R² = ${(resultado.r2! * 100).toStringAsFixed(2)} %.',
      );
    }
  }

  // Elimina el componente seleccionado junto con sus cables, previa confirmación.
  Future<void> eliminarComponenteSeleccionado() async {

    final componente =
        componenteSeleccionado;

    if (componente == null) {
      return;
    }

    final confirmar =
    await showDialog<bool>(

      context:
      context,

      builder:
          (dialogContext) {

        return AlertDialog(

          title:
          const Text(
            'Eliminar componente',
          ),

          content:
          Text(
            '¿Desea eliminar '
                '${componente.component.name} '
                '${componente.instanceNumber}?',
          ),

          actions: [

            TextButton(

              onPressed: () {

                Navigator.pop(
                  dialogContext,
                  false,
                );
              },

              child:
              const Text(
                'Cancelar',
              ),
            ),

            TextButton(

              onPressed: () {

                Navigator.pop(
                  dialogContext,
                  true,
                );
              },

              child:
              const Text(
                'Eliminar',
              ),
            ),
          ],
        );
      },
    );

    if (confirmar != true) {
      return;
    }

    // ELIMINAR DEL NODE FLOW

    _flowController.removeNode(
      componente.instanceId,
    );

    // ELIMINAR DE LA LISTA PERSISTENTE

    componentesColocados.removeWhere(
          (elemento) =>
      elemento.instanceId ==
          componente.instanceId,
    );

    // QUITAR SELECCIÓN

    setState(() {

      componenteSeleccionado =
      null;
    });
  }

  // INFORMACIÓN DEL COMPONENTE

  // Selector del color del LED (aparece en su información).
  List<Widget> _construirSelectorColorLed(
      BuildContext context,
      PlacedComponent componente) {

    return [

      Text(
        'Color:',
        style: TextStyle(
          fontSize: w(context, 18).clamp(13.0, 20.0),
          fontWeight: FontWeight.bold,
        ),
      ),

      const SizedBox(height: 8),

      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (int i = 0; i < kColoresLed.length; i++)
            Tooltip(
              message: kColoresLed[i].nombre,
              child: GestureDetector(
                onTap: () {
                  setState(() {
                    componente.indiceColorLed = i;
                  });
                },
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: kColoresLed[i].color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: componente.indiceColorLed == i
                          ? Colors.black
                          : Colors.grey.shade500,
                      width: componente.indiceColorLed == i ? 3.5 : 1.5,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),

      const SizedBox(height: 20),
    ];
  }

  // Selector del sonido del Buzzer (aparece en su información).
  List<Widget> _construirSelectorSonido(
      BuildContext context,
      PlacedComponent componente) {

    final seleccionado =
    BuzzerManager.sonidos.containsKey(componente.sonido)
        ? componente.sonido
        : BuzzerManager.sonidoPorDefecto;

    return [

      Text(
        'Sonido:',
        style: TextStyle(
          fontSize: w(context, 18).clamp(13.0, 20.0),
          fontWeight: FontWeight.bold,
        ),
      ),

      const SizedBox(height: 6),

      Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          border: Border.all(
            color: Colors.black,
            width: 1.5,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            isExpanded: true,
            value: seleccionado,
            items: [
              for (final entrada in BuzzerManager.sonidos.entries)
                DropdownMenuItem<String>(
                  value: entrada.key,
                  child: Text(entrada.value.nombre),
                ),
            ],
            onChanged: (nuevo) {
              if (nuevo == null) return;
              setState(() {
                componente.sonido = nuevo;
              });
              // Se escucha un momento el sonido elegido.
              BuzzerManager.instance.probar(nuevo);
            },
          ),
        ),
      ),

      const SizedBox(height: 8),

      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: () {
            BuzzerManager.instance.probar(seleccionado);
          },
          icon: const Icon(
            Icons.volume_up_outlined,
            color: Colors.black,
          ),
          label: const Text(
            'Probar sonido',
            style: TextStyle(color: Colors.black),
          ),
          style: OutlinedButton.styleFrom(
            side: const BorderSide(
              color: Colors.black,
              width: 1.5,
            ),
          ),
        ),
      ),

      const SizedBox(height: 20),
    ];
  }

  // Construye el panel con la información del componente seleccionado.
  Widget construirInformacionComponente(BuildContext context) {
    // Se redibuja cuando cambia el estado (ON/OFF) del sistema.
    return AnimatedBuilder(
      animation: EjecutorGlobal.instance,
      builder: (context, _) =>
          _construirInformacionComponenteInterna(context),
    );
  }

  // Contenido interno del panel de información: datos, pines, asignaciones y opciones del componente.
  Widget _construirInformacionComponenteInterna(BuildContext context) {

    final componente = componenteSeleccionado;

    if (componente == null) {

      return Container(

        decoration:
        const BoxDecoration(

          border:
          Border(
            left:
            BorderSide(
              color:
              Colors.black,
              width:
              1.5,
            ),
          ),
        ),

        child:
        const Center(

          child:
          Text(

            'Seleccione un componente\n'
                'para ver su información',

            textAlign:
            TextAlign.center,

            style:
            TextStyle(

              fontSize:
              20,

              color:
              Colors.grey,
            ),
          ),
        ),
      );
    }

    final modelo = componente.component;

    final entradas =
        componente.inputs;

    final salidas =
        componente.outputs;

    return Container(

      decoration: const BoxDecoration(

        border:
        Border(
          left:
          BorderSide(
            color:
            Colors.black,
            width:
            1.5,
          ),
        ),
      ),

      child: SingleChildScrollView(

        physics:
        const BouncingScrollPhysics(),

        child: Padding(

          padding:
          EdgeInsets.all(
            w(
              context,
              20,
            ).clamp(
              12.0,
              25.0,
            ),
          ),

          child: Column(

            crossAxisAlignment:
            CrossAxisAlignment.start,

            children: [

              Text(

                'Información del componente',

                style:
                TextStyle(

                  fontSize:
                  w(
                    context,
                    20,
                  ).clamp(
                    14.0,
                    22.0,
                  ),

                  fontWeight:
                  FontWeight.bold,

                  color:
                  Colors.black,
                ),
              ),


              SizedBox(
                height:
                w(
                  context,
                  20,
                ).clamp(
                  12.0,
                  22.0,
                ),
              ),


              Text(

                modelo.name,

                style:
                TextStyle(

                  fontSize:
                  w(
                    context,
                    19,
                  ).clamp(
                    13.0,
                    21.0,
                  ),

                  fontWeight:
                  FontWeight.w600,

                  color:
                  Colors.black,
                ),
              ),


              SizedBox(
                height:
                w(
                  context,
                  15,
                ).clamp(
                  10.0,
                  18.0,
                ),
              ),


              Text(

                'Tipo: ${modelo.category}',

                style:
                TextStyle(

                  fontSize:
                  w(
                    context,
                    17,
                  ).clamp(
                    13.0,
                    19.0,
                  ),
                ),
              ),


              SizedBox(
                height:
                w(
                  context,
                  15,
                ).clamp(
                  10.0,
                  18.0,
                ),
              ),

              Text(

                EjecutorGlobal.instance.textoMedidaAnalogica(componente) !=
                    null
                    ? 'Medida: '
                    '${EjecutorGlobal.instance.textoMedidaAnalogica(componente)}'
                    : 'Estado: '
                    '${componente.activo ? 'ON' : 'OFF'}',

                style:
                TextStyle(

                  fontSize:
                  w(
                    context,
                    18,
                  ).clamp(
                    13.0,
                    20.0,
                  ),

                  fontWeight:
                  FontWeight.bold,
                ),
              ),


              SizedBox(
                height:
                w(
                  context,
                  20,
                ).clamp(
                  12.0,
                  20.0,
                ),
              ),


              // SONIDO (solo Buzzer)

              if (modelo.id == 'buzzer')
                ..._construirSelectorSonido(context, componente),

              // COLOR (solo LED)

              if (modelo.id == 'led')
                ..._construirSelectorColorLed(context, componente),

              // ENTRADAS

              Text(

                'Entradas:',

                style:
                TextStyle(

                  fontSize:
                  w(
                    context,
                    18,
                  ).clamp(
                    13.0,
                    20.0,
                  ),

                  fontWeight:
                  FontWeight.bold,
                ),
              ),


              if (entradas.isEmpty)

                const Padding(

                  padding:
                  EdgeInsets.only(
                    top:
                    5,
                  ),

                  child:
                  Text(
                    'Ninguna',
                  ),
                )

              else

                ...entradas.map(
                      (pin) => Padding(

                    padding:
                    const EdgeInsets.only(
                      top:
                      6,
                    ),

                    child: Text(
                      '${pin.label}: '
                          '${pin.tipoTexto}${_textoAsignacion(componente, pin)}',
                    ),
                  ),
                ),


              SizedBox(
                height:
                w(
                  context,
                  18,
                ).clamp(
                  10.0,
                  18.0,
                ),
              ),


              // SALIDAS

              Text(

                'Salidas:',

                style:
                TextStyle(

                  fontSize:
                  w(
                    context,
                    18,
                  ).clamp(
                    13.0,
                    20.0,
                  ),

                  fontWeight:
                  FontWeight.bold,
                ),
              ),


              if (salidas.isEmpty)

                const Padding(

                  padding:
                  EdgeInsets.only(
                    top:
                    5,
                  ),

                  child:
                  Text(
                    'Ninguna',
                  ),
                )

              else

                ...salidas.map(
                      (pin) =>
                      Padding(

                        padding:
                        const EdgeInsets.only(
                          top:
                          6,
                        ),

                        child:
                        Text(
                          '${pin.label}: '
                              '${pin.tipoTexto}${_textoAsignacion(componente, pin)}',
                        ),
                      ),
                ),


              const SizedBox(
                height: 25,
              ),

              // BOTÓN ASIGNAR

              SizedBox(

                width:
                double.infinity,

                height:
                w(
                  context,
                  55,
                ).clamp(
                  42.0,
                  60.0,
                ),

                child:
                OutlinedButton(

                  onPressed:
                  _asignarPin,

                  style:
                  OutlinedButton.styleFrom(

                    side:
                    const BorderSide(
                      color:
                      Colors.black,
                      width:
                      2,
                    ),

                    shape:
                    RoundedRectangleBorder(
                      borderRadius:
                      BorderRadius.circular(
                        25,
                      ),
                    ),
                  ),

                  child:
                  Text(

                    'Asignar',

                    style: TextStyle(

                      fontSize:
                      w(
                        context,
                        18,
                      ).clamp(
                        13.0,
                        20.0,
                      ),

                      color:
                      Colors.black,
                    ),
                  ),
                ),
              ),

              const SizedBox(
                height:
                12,
              ),

              // BOTÓN DATASHEET (abre el datasheet de FESTO)

              SizedBox(

                width:
                double.infinity,

                height:
                w(
                  context,
                  55,
                ).clamp(
                  42.0,
                  60.0,
                ),

                child:
                OutlinedButton(

                  onPressed: () {
                    _abrirDatasheet(componente);
                  },

                  style:
                  OutlinedButton.styleFrom(

                    foregroundColor:
                    Colors.black,

                    side:
                    const BorderSide(
                      color:
                      Colors.black,
                      width:
                      2,
                    ),

                    shape:
                    RoundedRectangleBorder(
                      borderRadius:
                      BorderRadius.circular(
                        25,
                      ),
                    ),
                  ),

                  child:
                  Text(

                    'Datasheet',

                    textAlign:
                    TextAlign.center,

                    style: TextStyle(

                      fontSize:
                      w(
                        context,
                        18,
                      ).clamp(
                        13.0,
                        20.0,
                      ),

                      color:
                      Colors.black,
                    ),
                  ),
                ),
              ),

              const SizedBox(
                height:
                12,
              ),

// BOTÓN CALIBRAR (solo sensor de presión)

              if (modelo.id == kIdSensorPresion)

                SizedBox(

                  width:
                  double.infinity,

                  height:
                  w(
                    context,
                    55,
                  ).clamp(
                    42.0,
                    60.0,
                  ),

                  child:
                  OutlinedButton(

                    onPressed: () {
                      _abrirCalibracion(componente);
                    },

                    style:
                    OutlinedButton.styleFrom(

                      foregroundColor:
                      Colors.black,

                      side:
                      const BorderSide(

                        color:
                        Colors.black,

                        width:
                        2,
                      ),

                      shape:
                      RoundedRectangleBorder(

                        borderRadius:
                        BorderRadius.circular(
                          25,
                        ),
                      ),
                    ),

                    child:
                    Text(

                      'Calibrar',

                      textAlign:
                      TextAlign.center,

                      style:
                      TextStyle(

                        fontSize:
                        w(
                          context,
                          18,
                        ).clamp(
                          13.0,
                          20.0,
                        ),

                        color:
                        Colors.black,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ÁREA DE TRABAJO NODE FLOW

  // Construye el área de trabajo donde se colocan los componentes y se dibujan los cables.
  Widget construirEspacioTrabajo(
      BuildContext context) {

    final theme =
    NodeFlowTheme.light.copyWith(
      portTheme:
      PortTheme.light.copyWith(
        size: const Size(_puertoTam, _puertoTam),
        labelTextStyle: _estiloEtiquetaPuerto,
        labelOffset: 4,
      ),
    );

    return Stack(
      children: [

        // NODE FLOW

        DragTarget<ComponentModel>(

          onWillAcceptWithDetails:
              (details) {
            return true;
          },

          onAcceptWithDetails:
              (details) {

            colocarComponenteEnCanvas(
              details.data,
              details.offset,
            );
          },

          builder:
              (
              context,
              candidateData,
              rejectedData,
              ) {

            return Stack(
              children: [

                Positioned.fill(
                  child:
                  Listener(
                      behavior: HitTestBehavior.translucent,
                      onPointerDown: (evento) {
                        _ultimoToqueGlobal = evento.position;
                      },
                      child:
                      NodeFlowEditor<
                          PlacedComponent,
                          dynamic>(
                        controller:
                        _flowController,

                        theme:
                        theme,

                        behavior:
                        NodeFlowBehavior.design,

                        nodeBuilder:
                        construirNodeFlow,

                        events:
                        NodeFlowEvents<
                            PlacedComponent,
                            dynamic>(

                          // NODOS
                          node:
                          NodeEvents<PlacedComponent>(
                            onTap: (node) {
                              _DesignScreenState._activo
                                  ?._manejarToqueNodo(node);
                            },
                            onDoubleTap: (node) async {
                              await _DesignScreenState._activo
                                  ?._dobleToqueNodo(node);
                            },
                          ),

                          // CONEXIONES
                          connection:
                          ConnectionEvents<
                              PlacedComponent,
                              dynamic>(
                            // COMPROBAR SI SE PUEDE INICIAR EL CABLE
                            onBeforeStart: (context) {
                              return _DesignScreenState._activo
                                  ?._validarInicioConexion(context) ??
                                  ConnectionValidationResult.deny(
                                    reason: 'La pantalla no está lista.',
                                    showMessage: false,
                                  );
                            },

                            // COMPROBAR SI SE PUEDE TERMINAR EL CABLE
                            onBeforeComplete: (context) {
                              return _DesignScreenState._activo
                                  ?._validarConexion(context) ??
                                  ConnectionValidationResult.deny(
                                    reason: 'La pantalla no está lista.',
                                    showMessage: false,
                                  );
                            },

                            // CONEXIÓN CREADA
                            onCreated: (connection) {
                              _DesignScreenState._activo
                                  ?._alCrearConexion();
                            },

                            // TOCAR UN CABLE (solo con el botón Cable activo)
                            onTap: (connection) {
                              _DesignScreenState._activo
                                  ?._tocarCable(connection);
                            },
                          ),

                          // CANVAS
                          viewport:
                          ViewportEvents(
                            onCanvasTap: (position) {
                              _DesignScreenState._activo?._tocarCanvas();
                            },
                          ),
                        ),
                      )
                  ),
                ),

                // MENSAJE INICIAL

                if (_flowController.nodes.isEmpty)

                  const IgnorePointer(
                    child:
                    Center(
                      child:
                      Text(
                        'Arrastre un componente aquí',

                        style:
                        TextStyle(
                          fontSize:
                          22,

                          color:
                          Colors.grey,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),

        // AVISO DE MODO ACTIVO

        if (_modoMover || _modoCable || _modoEliminar)
          Positioned(
            top: 12,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: Colors.blue, width: 2),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    _textoModoActivo,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.blue,
                    ),
                  ),
                ),
              ),
            ),
          ),

        // BOTÓN ELIMINAR COMPONENTE

        Positioned(
          left: w(context, 20).clamp(12.0, 25.0) +
              (w(context, 90).clamp(65.0, 100.0) + 12) * 2,
          bottom: w(context, 20).clamp(12.0, 25.0),
          child: Material(
            color: Colors.white,
            child: InkWell(
              onTap: _alternarModoEliminar,
              borderRadius: BorderRadius.circular(15),
              child: Container(
                width: w(context, 90).clamp(65.0, 100.0),
                height: w(context, 90).clamp(65.0, 100.0),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: _modoEliminar ? Colors.blue : Colors.black,
                    width: _modoEliminar ? 3 : 1.5,
                  ),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(
                  Icons.delete_outline,
                  size: w(context, 48).clamp(32.0, 55.0),
                  color: _modoEliminar ? Colors.blue : Colors.black,
                ),
              ),
            ),
          ),
        ),

        // BOTÓN MOVER

        Positioned(
          left: w(context, 20).clamp(12.0, 25.0) +
              w(context, 90).clamp(65.0, 100.0) +
              12,
          bottom: w(context, 20).clamp(12.0, 25.0),
          child: Material(
            color: Colors.white,
            child: InkWell(
              onTap: _alternarModoMover,
              borderRadius: BorderRadius.circular(15),
              child: Container(
                width: w(context, 90).clamp(65.0, 100.0),
                height: w(context, 90).clamp(65.0, 100.0),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: _modoMover ? Colors.blue : Colors.black,
                    width: _modoMover ? 3 : 1.5,
                  ),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(
                  Icons.open_with,
                  size: w(context, 48).clamp(32.0, 55.0),
                  color: _modoMover ? Colors.blue : Colors.black,
                ),
              ),
            ),
          ),
        ),

        // BOTÓN CABLE

        Positioned(
          left:
          w(
            context,
            20,
          ).clamp(
            12.0,
            25.0,
          ),

          bottom:
          w(
            context,
            20,
          ).clamp(
            12.0,
            25.0,
          ),

          child:
          Material(
            color:
            Colors.white,

            child:
            InkWell(
              onTap: _alternarModoCable,

              borderRadius:
              BorderRadius.circular(
                15,
              ),

              child:
              Container(
                width:
                w(
                  context,
                  90,
                ).clamp(
                  65.0,
                  100.0,
                ),

                height:
                w(
                  context,
                  90,
                ).clamp(
                  65.0,
                  100.0,
                ),

                decoration:
                BoxDecoration(
                  border:
                  Border.all(
                    color:
                    _modoCable
                        ? Colors.blue
                        : Colors.black,

                    width:
                    _modoCable
                        ? 3
                        : 1.5,
                  ),

                  borderRadius:
                  BorderRadius.circular(
                    15,
                  ),
                ),

                child:
                Icon(
                  Icons.cable,

                  size:
                  w(
                    context,
                    48,
                  ).clamp(
                    32.0,
                    55.0,
                  ),

                  color:
                  _modoCable
                      ? Colors.blue
                      : Colors.black,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }


  // BUILD

  @override
  // Construye la pantalla completa de Diseño y Conexiones.
  Widget build(
      BuildContext context) {

    return Scaffold(

      backgroundColor:
      Colors.white,

      body:
      SafeArea(

        child:
        Column(

          children: [

            // CABECERA

            construirCabecera(
              context,
            ),


            // HERRAMIENTAS

            construirHerramientas(
              context,
            ),


            // CONTENIDO

            Expanded(

              child:
              Row(

                children: [

                  // ÁREA DE TRABAJO

                  Expanded(

                    flex:
                    mostrarComponentes
                        ? 70
                        : 68,

                    child:
                    construirEspacioTrabajo(
                      context,
                    ),
                  ),


                  // INFORMACIÓN (oculta si el panel de
                  // componentes está abierto)

                  if (!mostrarComponentes)

                    Expanded(

                      flex: 32,

                      child:
                      construirInformacionComponente(
                        context,
                      ),
                    ),


                  // COMPONENTES

                  if (mostrarComponentes)

                    Expanded(
                      flex:
                      30,

                      child:
                      construirPanelComponentes(
                        context,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}


// FONDO DEL ESPACIO DE TRABAJO

// Dibuja la cuadrícula de fondo del área de trabajo de Diseño y Conexiones.
class EspacioTrabajoPainter extends CustomPainter {

  @override
  // Dibuja las líneas de la cuadrícula en el lienzo.
  void paint(
      Canvas canvas,
      Size size) {

    // Pincel gris muy suave de 1 píxel de grosor.
    final paint =
    Paint()
      ..color =
      Colors.grey.withOpacity(
        0.12,
      )
      ..strokeWidth =
      1;

    // Separación entre líneas de la cuadrícula, en píxeles.
    const double separacion = 50;


    // Dibuja las líneas verticales.
    for (
    double x = 0;
    x < size.width;
    x += separacion
    ) {

      canvas.drawLine(

        Offset(
          x,
          0,
        ),

        Offset(
          x,
          size.height,
        ),

        paint,
      );
    }


    // Dibuja las líneas horizontales.
    for (
    double y = 0;
    y < size.height;
    y += separacion
    ) {

      canvas.drawLine(

        Offset(
          0,
          y,
        ),

        Offset(
          size.width,
          y,
        ),

        paint,
      );
    }
  }


  @override
  // Indica si hay que volver a dibujar la cuadrícula. Como nunca cambia, siempre devuelve false.
  bool shouldRepaint(
      covariant
      EspacioTrabajoPainter
      oldDelegate) {

    return false;
  }
}


// PANTALLA DE PROGRAMACIÓN POR BLOQUES

// Pantalla de Programación por bloques: aquí se arman programas conectando bloques lógicos.
class ProgrammingScreen extends StatefulWidget {
  const ProgrammingScreen({super.key});

  @override
  State<ProgrammingScreen> createState() =>
      _ProgrammingScreenState();
}


// MODELO VISUAL DE LOS BLOQUES DE PROGRAMACIÓN
//
// Estos modelos describen la apariencia y los tipos de
// entradas/salidas de cada bloque. La ejecución de la lógica,
// las comparaciones y los temporizadores se realiza en EjecutorGlobal.

// Tipos de señal que puede tener un puerto de un bloque.
enum ProgramPinType {
  digitalInput,
  digitalOutput,
  analogInput,
  analogOutput,
}

// Cantidad de variables temporales disponibles (VT 1 ... VT 16).
const int kVariablesTemporales = 16;

// Define un tipo de bloque (nombre, categoría, puertos de entrada y salida).
class ProgramBlockDefinition {
  final String id;
  final String nombre;
  final String categoria;
  final int entradas;
  final int salidas;
  final ProgramPinType tipoEntrada;
  final ProgramPinType tipoSalida;

  const ProgramBlockDefinition({
    required this.id,
    required this.nombre,
    required this.categoria,
    required this.entradas,
    required this.salidas,
    required this.tipoEntrada,
    required this.tipoSalida,
  });

  // Los bloques DI, DO y AI representan un puerto físico de un
  // módulo y se asignan a módulo + puerto.
  bool get esES =>
      id == 'IN_DI' || id == 'OUT_DO' || id == 'IN_AI';

  // Los bloques V DI y V DO representan un Switch/Botón o un LED
  // virtual de Diseño y Conexiones (no usan módulos físicos).
  bool get esVirtual =>
      id == 'V_DI' || id == 'V_DO';

  // Los bloques VT DI y VT DO son variables temporales del programa
  // (memoria interna: no usan módulos ni componentes de Diseño).
  //   VT DI = variable temporal de ENTRADA: entrega su valor.
  //   VT DO = variable temporal de SALIDA: guarda el valor que recibe.
  bool get esVariableTemporal =>
      id == 'VT_DI' || id == 'VT_DO';
}


// Bloque colocado en el espacio de trabajo. La posición NO se
// guarda aquí: la administra el NodeFlowController (igual que en
// Diseño y Conexiones), por eso mover un bloque ya no lo duplica.
class ProgramBlockInstance {
  final String id;
  final ProgramBlockDefinition definition;

  // Número de esta instancia. Ejemplo: AND 1, AND 2, TON 1...
  final int numero;

  // Asignación (solo bloques de E/S): módulo 1-4 y puerto 1..N.
  // null = sin asignar.
  int? modulo;
  int? puerto;

  // Asignación (solo bloques V DI / V DO): clave de la variable
  // virtual de Diseño y Conexiones ('instanceId|pinId').
  String? varClave;

  // Si no es null, este bloque representa un componente de una conexión
  // hecha en Diseño y Conexiones (id de esa conexión).
  final String? espejoDe;

  // Nombre del componente que representa (solo bloques espejo).
  String? etiqueta;

  // Valor de comparación (solo bloques >= y <). Está en la unidad
  // final de la entrada: bar para el sensor de presión, V para el
  // resto. null = sin configurar.
  double? umbral;

  // Tiempo preestablecido de TON/TOF, expresado en segundos.
  // Se limita en el diálogo a valores entre 1 y 20 segundos.
  double? tiempoSegundos;

  bool get esEspejo => espejoDe != null;

  bool get asignado =>
      (definition.esVirtual || definition.esVariableTemporal)
          ? varClave != null
          : (modulo != null && puerto != null);

  // Constructor del bloque colocado.
  ProgramBlockInstance({
    required this.id,
    required this.definition,
    required this.numero,
    this.modulo,
    this.puerto,
    this.varClave,
    this.espejoDe,
    this.etiqueta,
  });

  String get nombreCompleto =>
      etiqueta ?? '${definition.nombre} $numero';
}


// Puerto (entrada o salida) de un bloque.
class _PuertoBloque {
  final String id;
  final String label;
  final ProgramPinType tipo;

  const _PuertoBloque({
    required this.id,
    required this.label,
    required this.tipo,
  });
}


// Devuelve el nombre del tipo de puerto en texto.
String _textoTipoPuerto(ProgramPinType tipo) {

  switch (tipo) {

    case ProgramPinType.digitalInput:
      return 'DI';

    case ProgramPinType.digitalOutput:
      return 'DO';

    case ProgramPinType.analogInput:
      return 'AI';

    case ProgramPinType.analogOutput:
      return 'AO';
  }
}


// Variables virtuales de Diseño y Conexiones (pines sin asignar de
// componentes de la categoría 'Otros': Switch, Botón, LED).
//   V DI n = señal de un Switch/Botón
//   V DO n = entrada de un LED
// La numeración es la misma que usa la pantalla de Monitoreo.
List<VariableMonitoreo> variablesVirtualesDeDiseno() {

  final lista = <VariableMonitoreo>[];

  int contadorDI = 0;
  int contadorDO = 0;

  for (final comp
  in _DesignScreenState._componentesPersistentes) {

    final pines = <PinModel>[
      ...comp.inputs,
      ...comp.outputs,
    ];

    for (final pin in pines) {

      if (comp.asignaciones[pin.id] != null) continue;

      if (comp.component.category != 'Otros') continue;

      String tag;

      if (pin.type == PinType.digitalOutput) {
        contadorDI++;
        tag = 'V DI $contadorDI';
      } else if (pin.type == PinType.digitalInput) {
        contadorDO++;
        tag = 'V DO $contadorDO';
      } else {
        continue;
      }

      lista.add(
        VariableMonitoreo(
          componente: comp,
          pin: pin,
          tagVirtual: tag,
          asignacion: null,
        ),
      );
    }
  }

  return lista;
}

// Estado de la pantalla de Programación por bloques.
class _ProgrammingScreenState extends State<ProgrammingScreen> {
  // Instancia activa de la pantalla. El NodeFlowEditor usa un controlador
  // estático que puede conservar los eventos de una instancia vieja ya
  // destruida; por eso los eventos llaman siempre a la instancia activa.
  static _ProgrammingScreenState? _activo;

  // BLOQUES ESPEJO DE DISEÑO Y CONEXIONES
  //
  // Cada cable hecho en Diseño y Conexiones aparece aquí como dos
  // bloques unidos (origen -> destino). Eliminar uno de esos bloques
  // o la unión también elimina el cable de Diseño y Conexiones.
  ProgramBlockDefinition? _definicionEspejo(
      PlacedComponent comp,
      String pinId,
      bool esOrigen,
      ) {
    final fisico = comp.asignaciones[pinId] != null;
    String id;
    if (fisico) {
      id = esOrigen ? 'IN_DI' : 'OUT_DO';
    } else if (comp.component.category == 'Otros') {
      id = esOrigen ? 'V_DI' : 'V_DO';
    } else {
      return null;
    }
    for (final d in _bloquesIOs) {
      if (d.id == id) return d;
    }
    return null;
  }

  // Quita un bloque del área de programación junto con sus cables.
  void _quitarBloqueYCables(String bloqueId) {
    final cables = _flowController.connections
        .where((c) =>
    c.sourceNodeId == bloqueId || c.targetNodeId == bloqueId)
        .map((c) => c.id)
        .toList();
    for (final id in cables) {
      _flowController.removeConnection(id);
    }
    _flowController.removeNode(bloqueId);
    _bloquesColocados.removeWhere((b) => b.id == bloqueId);
  }

  // Crea o actualiza el bloque que representa a un componente.
  String _asegurarBloqueEspejo({
    required String conexionId,
    required String rol,
    required ProgramBlockDefinition definicion,
    required PlacedComponent comp,
    required String pinId,
    required Offset posicion,
  }) {
    final idBloque = 'espejo_${rol}_$conexionId';
    ProgramBlockInstance? actual;
    for (final b in _bloquesColocados) {
      if (b.id == idBloque) actual = b;
    }

    // Si cambió de físico a virtual (o al revés), se vuelve a crear.
    if (actual != null && actual.definition.id != definicion.id) {
      _quitarBloqueYCables(idBloque);
      actual = null;
    }

    final asignacion = comp.asignaciones[pinId];
    final etiqueta = '${comp.component.name} ${comp.instanceNumber}';

    if (actual == null) {
      final nuevo = ProgramBlockInstance(
        id: idBloque,
        definition: definicion,
        numero: 1,
        modulo: asignacion?.modulo,
        puerto: asignacion?.puerto,
        varClave: asignacion == null
            ? '${comp.instanceId}|$pinId'
            : null,
        espejoDe: conexionId,
        etiqueta: etiqueta,
      );
      _bloquesColocados.add(nuevo);
      _flowController.addNode(_crearNode(nuevo, posicion));
    } else {
      actual.modulo = asignacion?.modulo;
      actual.puerto = asignacion?.puerto;
      actual.varClave =
      asignacion == null ? '${comp.instanceId}|$pinId' : null;
      actual.etiqueta = etiqueta;
      _flowController.notifyNodeDataChanged(idBloque);
    }
    return idBloque;
  }

  // Sincroniza los bloques espejo con los componentes virtuales de Diseño y Conexiones (crea los que faltan y quita los sobrantes).
  void _sincronizarEspejos() {
    final componentes = <String, PlacedComponent>{
      for (final c in _DesignScreenState._componentesPersistentes)
        c.instanceId: c,
    };
    final cablesDiseno =
    _DesignScreenState._flowController.connections.toList();

    final vigentes = <String>{};
    int fila = _bloquesColocados.where((b) => b.espejoDe != null).length ~/ 2;

    for (final c in cablesDiseno) {
      final origen = componentes[c.sourceNodeId];
      final destino = componentes[c.targetNodeId];
      if (origen == null || destino == null) continue;

      final defO = _definicionEspejo(origen, c.sourcePortId, true);
      final defD = _definicionEspejo(destino, c.targetPortId, false);
      if (defO == null || defD == null) continue;

      vigentes.add(c.id);

      final y = 80.0 + fila * 220.0;
      final idO = _asegurarBloqueEspejo(
        conexionId: c.id,
        rol: 'o',
        definicion: defO,
        comp: origen,
        pinId: c.sourcePortId,
        posicion: Offset(80, y),
      );
      final idD = _asegurarBloqueEspejo(
        conexionId: c.id,
        rol: 'd',
        definicion: defD,
        comp: destino,
        pinId: c.targetPortId,
        posicion: Offset(460, y),
      );
      fila++;

      final idUnion = 'espejo_${c.id}';
      final existe =
      _flowController.connections.any((x) => x.id == idUnion);
      if (!existe) {
        _flowController.addConnection(
          Connection(
            id: idUnion,
            sourceNodeId: idO,
            sourcePortId: 'out_1',
            targetNodeId: idD,
            targetPortId: 'in_1',
          ),
        );
      }
    }

    // Bloques cuyo cable ya no existe en Diseño y Conexiones.
    final huerfanos = _bloquesColocados
        .where((b) => b.espejoDe != null && !vigentes.contains(b.espejoDe))
        .map((b) => b.id)
        .toList();
    for (final id in huerfanos) {
      _quitarBloqueYCables(id);
    }
  }

  // Pide confirmación antes de eliminar un bloque espejo.
  Future<bool> _confirmarEliminarEspejo() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Advertencia'),
          content: const Text(
            'Esta conexión viene de Diseño y Conexiones. Eliminar la '
                'conexión o alguno de los bloques provocará que la '
                'conexión hecha en Diseño y Conexiones también se '
                'elimine.\n\n¿Desea continuar?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Eliminar'),
            ),
          ],
        );
      },
    );
    return ok == true;
  }

  // Elimina el cable de Diseño y Conexiones y sus bloques espejo.
  void _eliminarConexionDeDiseno(String conexionDisenoId) {
    _DesignScreenState._flowController
        .removeConnection(conexionDisenoId);
    _sincronizarEspejos();
    if (mounted) {
      setState(() {});
    }
    _mensaje('Conexión eliminada también en Diseño y Conexiones.');
  }

  @override
  // Se ejecuta al abrir la pantalla: prepara el controlador del área de trabajo.
  void initState() {
    super.initState();
    _activo = this;
    AppNav.herramientasVivas++;

    // Fuerza un segundo build justo después del primero para que el
    // editor tome los eventos de ESTA instancia (así se puede configurar
    // un V DI sin abrir y cerrar la pestaña de selección de bloques).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        // Muestra como bloques unidos los cables de Diseño y Conexiones.
        _sincronizarEspejos();
        setState(() {});
      }
    });
  }

  @override
  // Se ejecuta al cerrar la pantalla: libera los recursos.
  void dispose() {
    AppNav.herramientasVivas--;
    if (_activo == this) {
      _activo = null;
    }
    super.dispose();
  }

  // Se ejecuta cuando se crea una conexión nueva entre dos bloques.
  void _alCrearConexion() {
    if (mounted) {
      setState(() {});
    }
  }

  // Con el botón Cable activo, tocar un cable ofrece eliminarlo.
  void _tocarCable(Connection conexion) {
    if (_modoCable) {
      _confirmarEliminarCable(conexion);
    }
  }

  // Se ejecuta al tocar el área vacía: deselecciona lo que estaba seleccionado.
  void _tocarCanvas() {
    // Modo mover: mover el bloque elegido al lugar tocado.
    if (_modoMover && _nodoAMoverId != null) {
      _moverNodoA(
        _nodoAMoverId!,
        _ultimoToqueGlobal,
      );

      setState(() {
        _nodoAMoverId = null;
      });

      _mensaje('Bloque movido.');
    }
  }

  // MOTOR NODE FLOW (mismo que Diseño y Conexiones)
  //
  // Es estático para que los bloques y sus cables se conserven
  // al salir y volver a esta pantalla.

  // Tamaño (en unidades del gráfico) de cada bloque.
  // La altura adicional evita el desbordamiento de TON/TOF, que
  // muestran tanto el contador como el tiempo configurado.
  static const double _nodoAncho = 220;
  static const double _nodoAlto = 170;

  // Diámetro de los puertos.
  static const double _puertoTam = 40;

  static const TextStyle _estiloEtiquetaPuerto = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.bold,
    color: Colors.black,
  );

  // Tamaño de la ficha que se ve al arrastrar desde el panel.
  static const double _fichaAlto = 56;
  static const double _feedbackAncho = 170;

  static final NodeFlowController<ProgramBlockInstance, dynamic>
  _flowController =
  NodeFlowController<ProgramBlockInstance, dynamic>(
    config: NodeFlowConfig(
      minZoom: 0.2,
      maxZoom: 2.0,
    ),
    initialViewport: GraphViewport(x: 0, y: 0, zoom: 0.6),
  );

  static final List<ProgramBlockInstance> _bloquesColocados =
  [];


  // ESTADOS VISUALES

  bool mostrarProgramacion = false;

  String categoriaSeleccionada = 'Lógicos';

  final GlobalKey _workspaceKey =
  GlobalKey();


  // MODO CABLE / MODO MOVER

  bool _modoCable = false;

  bool _modoMover = false;

  // Modo eliminar: toque un bloque para eliminarlo.
  bool _modoEliminar = false;

  // Bloque que se va a mover (ya tocado, falta tocar el destino).
  String? _nodoAMoverId;

  // Origen del cable (bloque + puerto de salida ya elegidos).
  String? _cableOrigenNodoId;
  _PuertoBloque? _cableOrigenPuerto;

  // Última posición tocada en pantalla (coordenadas globales).
  Offset _ultimoToqueGlobal = Offset.zero;

  // DEFINICIÓN DE BLOQUES
  //
  // I/Os (en este orden):
  // DI = 1 DO (lee una entrada digital de un módulo)
  // DO = 1 DI (escribe una salida digital de un módulo)
  // AI = 1 AO (lee una entrada analógica de un módulo)
  // V DI = 1 DO (Switch/Botón virtual)
  // V DO = 1 DI (LED virtual)
  // VT DI = 1 DO (lee una variable temporal)
  // VT DO = 1 DI (guarda una variable temporal)
  // Set-Reset (SET, RESET) = 2 DI / 1 DO (Q)
  //
  // LÓGICOS:
  // AND, OR, XOR, NAND y NOR = 2 DI / 1 DO
  // NOT = 1 DI / 1 DO
  //
  // TEMPORALES:
  // TON y TOF = 1 DI / 1 DO
  //
  // COMPARACIÓN:
  // >= y < = 1 AI / 1 DO
  //
  // La lógica de funcionamiento se implementa en EjecutorGlobal.

  // I/Os (entradas, salidas, variables y memoria)
  //
  // Orden en la pestaña: DI, DO, AI, V DI, V DO, VT DI, VT DO y
  // Set-Reset.
  //
  // ENTRADAS / SALIDAS (puertos físicos de módulos)
  //   DI: lee una entrada digital de un módulo DI → salida digital
  //   DO: escribe una salida digital de un módulo DO ← entrada digital
  //   AI: lee una entrada analógica de un módulo AI → salida analógica
  //   Se asignan a módulo + puerto tocándolos.
  //
  // VIRTUALES (Switch / Botón / LED de Diseño y Conexiones)
  //   V DI: señal de un Switch o Botón virtual → salida digital
  //   V DO: entrada digital → enciende un LED virtual
  //
  // VARIABLES TEMPORALES (memoria interna del programa)
  //   Sirven para llevar una señal de una parte del programa a otra
  //   sin dibujar el cable, y para programas más complejos:
  //   VT DO n = variable temporal de SALIDA: guarda en VT n el valor
  //             que recibe en su entrada.
  //   VT DI n = variable temporal de ENTRADA: entrega el valor
  //             guardado en la variable VT que tenga asignada.
  //   El valor guardado por un VT DO lo leen los VT DI en el ciclo
  //   siguiente (alrededor de 0.25 s después).
  //
  // SET-RESET (memoria de 1 bit): 2 entradas y 1 salida.
  //   SET   (in_1): con ON, la salida Q pasa a ON y se mantiene.
  //   RESET (in_2): con ON, la salida Q pasa a OFF.
  //   Si SET y RESET están en ON a la vez, domina RESET.
  static const List<ProgramBlockDefinition>
  _bloquesIOs = [

    ProgramBlockDefinition(
      id: 'IN_DI',
      nombre: 'DI',
      categoria: 'I/Os',
      entradas: 0,
      salidas: 1,
      tipoEntrada: ProgramPinType.digitalInput,
      tipoSalida: ProgramPinType.digitalOutput,
    ),

    ProgramBlockDefinition(
      id: 'OUT_DO',
      nombre: 'DO',
      categoria: 'I/Os',
      entradas: 1,
      salidas: 0,
      tipoEntrada: ProgramPinType.digitalInput,
      tipoSalida: ProgramPinType.digitalOutput,
    ),

    ProgramBlockDefinition(
      id: 'IN_AI',
      nombre: 'AI',
      categoria: 'I/Os',
      entradas: 0,
      salidas: 1,
      tipoEntrada: ProgramPinType.analogInput,
      tipoSalida: ProgramPinType.analogOutput,
    ),

    ProgramBlockDefinition(
      id: 'V_DI',
      nombre: 'V DI',
      categoria: 'I/Os',
      entradas: 0,
      salidas: 1,
      tipoEntrada: ProgramPinType.digitalInput,
      tipoSalida: ProgramPinType.digitalOutput,
    ),

    ProgramBlockDefinition(
      id: 'V_DO',
      nombre: 'V DO',
      categoria: 'I/Os',
      entradas: 1,
      salidas: 0,
      tipoEntrada: ProgramPinType.digitalInput,
      tipoSalida: ProgramPinType.digitalOutput,
    ),

    ProgramBlockDefinition(
      id: 'VT_DI',
      nombre: 'VT DI',
      categoria: 'I/Os',
      entradas: 0,
      salidas: 1,
      tipoEntrada: ProgramPinType.digitalInput,
      tipoSalida: ProgramPinType.digitalOutput,
    ),

    ProgramBlockDefinition(
      id: 'VT_DO',
      nombre: 'VT DO',
      categoria: 'I/Os',
      entradas: 1,
      salidas: 0,
      tipoEntrada: ProgramPinType.digitalInput,
      tipoSalida: ProgramPinType.digitalOutput,
    ),

    ProgramBlockDefinition(
      id: 'SR',
      nombre: 'Set-Reset',
      categoria: 'I/Os',
      entradas: 2,
      salidas: 1,
      tipoEntrada: ProgramPinType.digitalInput,
      tipoSalida: ProgramPinType.digitalOutput,
    ),
  ];


  // LÓGICOS (compuertas)
  static const List<ProgramBlockDefinition>
  _bloquesLogicos = [

    ProgramBlockDefinition(
      id: 'AND',
      nombre: 'AND',
      categoria: 'Lógicos',
      entradas: 2,
      salidas: 1,
      tipoEntrada: ProgramPinType.digitalInput,
      tipoSalida: ProgramPinType.digitalOutput,
    ),

    ProgramBlockDefinition(
      id: 'OR',
      nombre: 'OR',
      categoria: 'Lógicos',
      entradas: 2,
      salidas: 1,
      tipoEntrada: ProgramPinType.digitalInput,
      tipoSalida: ProgramPinType.digitalOutput,
    ),

    ProgramBlockDefinition(
      id: 'NOT',
      nombre: 'NOT',
      categoria: 'Lógicos',
      entradas: 1,
      salidas: 1,
      tipoEntrada: ProgramPinType.digitalInput,
      tipoSalida: ProgramPinType.digitalOutput,
    ),

    ProgramBlockDefinition(
      id: 'XOR',
      nombre: 'XOR',
      categoria: 'Lógicos',
      entradas: 2,
      salidas: 1,
      tipoEntrada: ProgramPinType.digitalInput,
      tipoSalida: ProgramPinType.digitalOutput,
    ),

    ProgramBlockDefinition(
      id: 'NAND',
      nombre: 'NAND',
      categoria: 'Lógicos',
      entradas: 2,
      salidas: 1,
      tipoEntrada: ProgramPinType.digitalInput,
      tipoSalida: ProgramPinType.digitalOutput,
    ),

    ProgramBlockDefinition(
      id: 'NOR',
      nombre: 'NOR',
      categoria: 'Lógicos',
      entradas: 2,
      salidas: 1,
      tipoEntrada: ProgramPinType.digitalInput,
      tipoSalida: ProgramPinType.digitalOutput,
    ),
  ];


  static const List<ProgramBlockDefinition>
  _bloquesTemporales = [

    ProgramBlockDefinition(
      id: 'TON',
      nombre: 'TON',
      categoria: 'Temporales',
      entradas: 1,
      salidas: 1,
      tipoEntrada: ProgramPinType.digitalInput,
      tipoSalida: ProgramPinType.digitalOutput,
    ),

    ProgramBlockDefinition(
      id: 'TOF',
      nombre: 'TOF',
      categoria: 'Temporales',
      entradas: 1,
      salidas: 1,
      tipoEntrada: ProgramPinType.digitalInput,
      tipoSalida: ProgramPinType.digitalOutput,
    ),
  ];


  static const List<ProgramBlockDefinition>
  _bloquesComparacion = [

    ProgramBlockDefinition(
      id: 'MAYOR_IGUAL',
      nombre: '>=',
      categoria: 'Comparación',
      entradas: 1,
      salidas: 1,
      tipoEntrada: ProgramPinType.analogInput,
      tipoSalida: ProgramPinType.digitalOutput,
    ),

    ProgramBlockDefinition(
      id: 'MENOR',
      nombre: '<',
      categoria: 'Comparación',
      entradas: 1,
      salidas: 1,
      tipoEntrada: ProgramPinType.analogInput,
      tipoSalida: ProgramPinType.digitalOutput,
    ),
  ];


  // Tipo de módulo físico que corresponde a un bloque de E/S.
  String _tipoModuloDe(ProgramBlockDefinition d) {

    switch (d.id) {

      case 'IN_DI':
        return 'DI';

      case 'OUT_DO':
        return 'DO';

      case 'IN_AI':
      default:
        return 'AI';
    }
  }


  // Devuelve la descripción en español de un bloque.
  String _descripcionES(ProgramBlockDefinition d) {

    switch (d.id) {

      case 'IN_DI':
        return 'Entrada digital';

      case 'OUT_DO':
        return 'Salida digital';
      case 'V_DI':
        return 'Switch / Botón virtual';
      case 'V_DO':
        return 'LED virtual';
      case 'VT_DI':
        return 'Temporal de entrada';
      case 'VT_DO':
        return 'Temporal de salida';
      case 'IN_AI':
      default:
        return 'Entrada analógica';
    }
  }


  List<ProgramBlockDefinition>
  obtenerBloquesCategoria() {

    switch (categoriaSeleccionada) {

      case 'Temporales':
        return _bloquesTemporales;

      case 'Comparación':
        return _bloquesComparacion;

      case 'I/Os':
        return _bloquesIOs;

      case 'Lógicos':
      default:
        return _bloquesLogicos;
    }
  }

  // ESCALA RESPONSIVA
  //
  // Se conserva la referencia horizontal utilizada en Diseño
  // y Conexiones: 2524 px.

  // Factor de escala según el tamaño de la pantalla.
  double escala(BuildContext context) {

    final ancho =
        MediaQuery.of(context).size.width;

    return (ancho / 2524.0)
        .clamp(0.55, 1.0);
  }


  // Escala un valor con ese factor.
  double w(
      BuildContext context,
      double valor,
      ) {

    return valor * escala(context);
  }


  // PUERTOS DE CADA BLOQUE
  //
  // Entradas: in_1, in_2...   Salida: out_1

  // Devuelve los puertos de entrada de un bloque.
  static List<_PuertoBloque> _entradasDe(
      ProgramBlockDefinition definicion,
      ) {

    if (definicion.id == 'SR') {
      return const [
        _PuertoBloque(
          id: 'in_1',
          label: 'SET',
          tipo: ProgramPinType.digitalInput,
        ),
        _PuertoBloque(
          id: 'in_2',
          label: 'RESET',
          tipo: ProgramPinType.digitalInput,
        ),
      ];
    }

    return [
      for (int i = 1; i <= definicion.entradas; i++)
        _PuertoBloque(
          id: 'in_$i',
          label: '${_textoTipoPuerto(definicion.tipoEntrada)} $i',
          tipo: definicion.tipoEntrada,
        ),
    ];
  }


  // Devuelve los puertos de salida de un bloque.
  static List<_PuertoBloque> _salidasDe(
      ProgramBlockDefinition definicion,
      ) {

    if (definicion.id == 'SR') {
      return const [
        _PuertoBloque(
          id: 'out_1',
          label: 'Q',
          tipo: ProgramPinType.digitalOutput,
        ),
      ];
    }

    return [
      for (int i = 1; i <= definicion.salidas; i++)
        _PuertoBloque(
          id: 'out_$i',
          label: '${_textoTipoPuerto(definicion.tipoSalida)} $i',
          tipo: definicion.tipoSalida,
        ),
    ];
  }


  _PuertoBloque? _buscarPuerto(
      ProgramBlockInstance bloque,
      String puertoId,
      ) {

    for (final p in _entradasDe(bloque.definition)) {
      if (p.id == puertoId) {
        return p;
      }
    }

    for (final p in _salidasDe(bloque.definition)) {
      if (p.id == puertoId) {
        return p;
      }
    }

    return null;
  }


  // Una salida solo puede conectarse a una entrada del mismo tipo
  // de señal: DO → DI  o  AO → AI.
  bool _tiposCompatibles(
      ProgramPinType origen,
      ProgramPinType destino,
      ) {

    return (origen == ProgramPinType.digitalOutput &&
        destino == ProgramPinType.digitalInput) ||
        (origen == ProgramPinType.analogOutput &&
            destino == ProgramPinType.analogInput);
  }


  // Devuelve el color de un puerto según su tipo de señal.
  static MaterialColor _colorPuerto(ProgramPinType tipo) {

    switch (tipo) {

      case ProgramPinType.digitalInput:
        return Colors.blue;

      case ProgramPinType.digitalOutput:
        return Colors.red;

      case ProgramPinType.analogInput:
        return Colors.green;

      case ProgramPinType.analogOutput:
        return Colors.purple;
    }
  }


  // CREAR PUERTO NODE FLOW

  // Crea el puerto visual de un bloque para el área de nodos y cables.
  static Port _crearPuertoNodeFlow({
    required _PuertoBloque puerto,
    required bool esSalida,
    required int indice,
    required int cantidad,
  }) {

    final MaterialColor color =
    _colorPuerto(puerto.tipo);

    double separacion = 0;

    if (cantidad > 1) {
      final maxima =
          (_nodoAlto - _puertoTam - 24) / (cantidad - 1);
      separacion = maxima < 60 ? maxima : 60;
    }

    // Igual que en Diseño y Conexiones: para puertos a la
    // izquierda/derecha, dx = 0 y dy = posición vertical.
    final offset = Offset(
      0,
      _nodoAlto / 2 +
          (indice - (cantidad - 1) / 2) * separacion,
    );

    return Port(
      id: puerto.id,
      name: puerto.label,

      type: esSalida
          ? PortType.output
          : PortType.input,

      position: esSalida
          ? PortPosition.right
          : PortPosition.left,

      offset: offset,

      // Una salida puede alimentar varias entradas.
      // Cada entrada admite una sola conexión.
      multiConnections: esSalida,

      size: const Size(_puertoTam, _puertoTam),

      showLabel: true,

      shape: MarkerShapes.circle,

      theme: PortTheme.light.copyWith(
        size: const Size(_puertoTam, _puertoTam),
        color: color.shade100,
        connectedColor: color.shade300,
        highlightColor: Colors.orange,
        highlightBorderColor: Colors.black,
        borderColor: color,
        borderWidth: 3,
        labelTextStyle: _estiloEtiquetaPuerto,
        labelOffset: 4,
      ),
    );
  }


  // Crea todos los puertos visuales de un bloque.
  static List<Port> _crearPuertosNodeFlow(
      ProgramBlockInstance bloque,
      ) {

    final entradas =
    _entradasDe(bloque.definition);

    final salidas =
    _salidasDe(bloque.definition);

    return [

      for (int i = 0; i < entradas.length; i++)
        _crearPuertoNodeFlow(
          puerto: entradas[i],
          esSalida: false,
          indice: i,
          cantidad: entradas.length,
        ),

      for (int i = 0; i < salidas.length; i++)
        _crearPuertoNodeFlow(
          puerto: salidas[i],
          esSalida: true,
          indice: i,
          cantidad: salidas.length,
        ),
    ];
  }


  // Crea el nodo que representa un bloque en el área de programación.
  static Node<ProgramBlockInstance> _crearNode(
      ProgramBlockInstance bloque,
      Offset posicion,
      ) {

    return Node<ProgramBlockInstance>(
      id: bloque.id,
      type: bloque.definition.id,
      position: posicion,
      size: const Size(_nodoAncho, _nodoAlto),
      data: bloque,
      ports: _crearPuertosNodeFlow(bloque),
    );
  }


  // MENSAJES

  // Muestra un mensaje corto en la parte inferior de la pantalla.
  void _mensaje(String texto) {

    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(texto),
        ),
      );
  }


  String get _textoModoActivo {

    if (_modoMover) {
      return _nodoAMoverId == null
          ? 'MOVER: toque el bloque que quiere mover'
          : 'MOVER: ahora toque el lugar vacío de destino';
    }

    if (_modoEliminar) {
      return 'ELIMINAR: toque el bloque que quiere eliminar';
    }

    if (_modoCable) {
      return _cableOrigenPuerto == null
          ? 'CABLE: toque el ORIGEN (salida) o un cable para eliminarlo'
          : 'CABLE: toque el bloque de DESTINO (entrada)';
    }

    return '';
  }


  // ALTERNAR MODOS

  // Activa o desactiva el modo Mover.
  void _alternarModoMover() {

    setState(() {

      _modoMover = !_modoMover;
      _nodoAMoverId = null;

      if (_modoMover) {
        _modoCable = false;
        _modoEliminar = false;
        _cableOrigenNodoId = null;
        _cableOrigenPuerto = null;
      }
    });
  }


  // Activa o desactiva el modo Cable.
  void _alternarModoCable() {

    setState(() {

      _modoCable = !_modoCable;
      _cableOrigenNodoId = null;
      _cableOrigenPuerto = null;

      if (_modoCable) {
        _modoMover = false;
        _modoEliminar = false;
        _nodoAMoverId = null;
      }
    });
  }


  // Activa o desactiva el modo Eliminar.
  void _alternarModoEliminar() {

    setState(() {

      _modoEliminar = !_modoEliminar;

      if (_modoEliminar) {
        _modoCable = false;
        _modoMover = false;
        _nodoAMoverId = null;
        _cableOrigenNodoId = null;
        _cableOrigenPuerto = null;
      }
    });
  }


  // ELIMINAR UN BLOQUE (y los cables conectados a él)

  // Elimina un bloque del programa, previa confirmación.
  Future<void> _eliminarBloque(
      Node<ProgramBlockInstance> node,
      ) async {

    final bloque = node.data;

    // Bloque que viene de Diseño y Conexiones: advertencia especial.
    if (bloque.espejoDe != null) {
      final aceptar = await _confirmarEliminarEspejo();
      if (!aceptar || !mounted) return;
      _eliminarConexionDeDiseno(bloque.espejoDe!);
      return;
    }

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {

        return AlertDialog(

          title: const Text('Eliminar bloque'),

          content: Text(
            '¿Desea eliminar ${bloque.nombreCompleto}? '
                'También se eliminarán sus conexiones.',
          ),

          actions: [

            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),

            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, true),
              child: const Text('Eliminar'),
            ),
          ],
        );
      },
    );

    if (confirmar != true || !mounted) return;

    // Primero los cables conectados a este bloque.
    final cables = _flowController.connections
        .where(
          (c) =>
      c.sourceNodeId == bloque.id ||
          c.targetNodeId == bloque.id,
    )
        .map((c) => c.id)
        .toList();

    for (final id in cables) {
      _flowController.removeConnection(id);
    }

    _flowController.removeNode(bloque.id);

    _bloquesColocados.removeWhere(
          (b) => b.id == bloque.id,
    );

    setState(() {});

    _mensaje('Bloque eliminado.');
  }


  // ELIMINAR UN CABLE (con el botón Cable activado, toque el cable)

  // Devuelve un texto que describe el extremo de un cable (bloque y puerto).
  String _describirPuertoCable(
      String nodoId,
      String puertoId,
      ) {

    for (final b in _bloquesColocados) {

      if (b.id == nodoId) {

        final p = _buscarPuerto(b, puertoId);

        return '${b.nombreCompleto} (${p?.label ?? puertoId})';
      }
    }

    return puertoId;
  }


  // Pide confirmación antes de eliminar un cable.
  Future<void> _confirmarEliminarCable(
      Connection conexion,
      ) async {
    // Unión que viene de Diseño y Conexiones: advertencia especial.
    if (conexion.id.startsWith('espejo_')) {
      final aceptar = await _confirmarEliminarEspejo();
      if (!aceptar || !mounted) return;
      _eliminarConexionDeDiseno(conexion.id.substring(7));
      return;
    }

    final origen = _describirPuertoCable(
      conexion.sourceNodeId,
      conexion.sourcePortId,
    );

    final destino = _describirPuertoCable(
      conexion.targetNodeId,
      conexion.targetPortId,
    );

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {

        return AlertDialog(

          title: const Text('Eliminar conexión'),

          content: Text(
            '¿Desea eliminar la conexión?\n\n$origen\n→ $destino',
          ),

          actions: [

            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),

            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, true),
              child: const Text('Eliminar'),
            ),
          ],
        );
      },
    );

    if (confirmar != true || !mounted) return;

    _flowController.removeConnection(conexion.id);

    setState(() {});

    _mensaje('Conexión eliminada.');
  }


  // Coloca el centro del bloque donde se tocó.
  void _moverNodoA(
      String nodeId,
      Offset posicionGlobal,
      ) {

    final destino = _flowController
        .globalToGraph(ScreenPosition(posicionGlobal))
        .offset;

    _flowController.setNodePosition(
      nodeId,
      Offset(
        destino.dx - _nodoAncho / 2,
        destino.dy - _nodoAlto / 2,
      ),
    );
  }


  // AÑADIR BLOQUE AL ESPACIO DE TRABAJO

  // Agrega un bloque nuevo al área de programación.
  void agregarBloque(
      ProgramBlockDefinition definicion,
      Offset posicionNodo,
      ) {

    int numero = 1;

    for (final existente in _bloquesColocados) {

      if (existente.definition.id == definicion.id &&
          existente.numero >= numero) {

        numero = existente.numero + 1;
      }
    }

    final nuevo = ProgramBlockInstance(
      id:
      '${definicion.id}_${DateTime.now().microsecondsSinceEpoch}',
      definition: definicion,
      numero: numero,
    );

    _bloquesColocados.add(nuevo);

    _flowController.addNode(
      _crearNode(nuevo, posicionNodo),
    );

    setState(() {});
  }


  // Suelta desde el panel lateral (arrastrar y soltar).
  void colocarBloqueDesdeArrastre(
      ProgramBlockDefinition definicion,
      Offset posicionGlobal,
      ) {

    // details.offset es la esquina de la ficha que se arrastra;
    // se usa su centro para colocar el bloque bajo el dedo.
    final centro = posicionGlobal +
        const Offset(_feedbackAncho / 2, _fichaAlto / 2);

    final posicion = _flowController
        .globalToGraph(ScreenPosition(centro))
        .offset;

    agregarBloque(
      definicion,
      Offset(
        posicion.dx - _nodoAncho / 2,
        posicion.dy - _nodoAlto / 2,
      ),
    );
  }


  // Un toque en la ficha añade el bloque al centro visible.
  void agregarBloqueAlCentro(
      ProgramBlockDefinition definicion,
      ) {

    final renderBox =
    _workspaceKey.currentContext
        ?.findRenderObject();

    Offset posicion = const Offset(100, 100);

    if (renderBox is RenderBox) {

      final centroGlobal = renderBox.localToGlobal(
        renderBox.size.center(Offset.zero),
      );

      final centro = _flowController
          .globalToGraph(ScreenPosition(centroGlobal))
          .offset;

      // Pequeño desplazamiento para que los bloques añadidos
      // seguidos no queden exactamente uno sobre otro.
      final desfase =
          (_bloquesColocados.length % 5) * 30.0;

      posicion = Offset(
        centro.dx - _nodoAncho / 2 + desfase,
        centro.dy - _nodoAlto / 2 + desfase,
      );
    }

    agregarBloque(definicion, posicion);
  }


  // VALIDAR CONEXIÓN ARRASTRANDO EL CABLE

  // Revisa si se puede iniciar una conexión desde un puerto (al arrastrar un cable).
  ConnectionValidationResult _validarInicioConexion(
      ConnectionStartContext<ProgramBlockInstance> context,
      ) {

    if (!_modoCable) {

      return ConnectionValidationResult.deny(
        reason:
        'Active el botón Cable para realizar una conexión.',
        showMessage: true,
      );
    }

    if (!context.isOutputPort) {

      return ConnectionValidationResult.deny(
        reason:
        'Debe comenzar la conexión desde un puerto de salida.',
        showMessage: true,
      );
    }

    final puerto = _buscarPuerto(
      context.sourceNode.data,
      context.sourcePort.id,
    );

    if (puerto == null) {

      return ConnectionValidationResult.deny(
        reason: 'Puerto no válido.',
        showMessage: true,
      );
    }

    return ConnectionValidationResult.allow();
  }


  // Revisa si una conexión entre dos puertos de bloques es válida.
  ConnectionValidationResult _validarConexion(
      ConnectionCompleteContext<ProgramBlockInstance> context,
      ) {

    if (context.isSelfConnection) {

      return ConnectionValidationResult.deny(
        reason:
        'No se puede conectar un bloque consigo mismo.',
        showMessage: true,
      );
    }

    if (!context.isOutputToInput) {

      return ConnectionValidationResult.deny(
        reason:
        'Solo se permite conectar una salida con una entrada.',
        showMessage: true,
      );
    }

    final pOrigen = _buscarPuerto(
      context.sourceNode.data,
      context.sourcePort.id,
    );

    final pDestino = _buscarPuerto(
      context.targetNode.data,
      context.targetPort.id,
    );

    if (pOrigen == null || pDestino == null) {

      return ConnectionValidationResult.deny(
        reason: 'Puerto no válido.',
        showMessage: true,
      );
    }

    if (!_tiposCompatibles(pOrigen.tipo, pDestino.tipo)) {

      return ConnectionValidationResult.deny(
        reason:
        'No se puede conectar ${_textoTipoPuerto(pOrigen.tipo)} '
            'con ${_textoTipoPuerto(pDestino.tipo)}.',
        showMessage: true,
      );
    }

    if (context.existingTargetConnections.isNotEmpty) {

      return ConnectionValidationResult.deny(
        reason: '${pDestino.label} ya tiene una conexión.',
        showMessage: true,
      );
    }

    // La misma conexión no puede existir en Diseño y Conexiones
    // (ni directa ni pasando por otros bloques).
    final conflicto = conflictoDisenoProgramacion(
      programaOrigen: context.sourceNode.data,
      programaDestino: context.targetNode.data,
    );
    if (conflicto != null) {
      return ConnectionValidationResult.deny(
        reason: conflicto,
        showMessage: true,
      );
    }

    return ConnectionValidationResult.allow();
  }


  // CABLE POR TOQUES (alternativa al arrastre)

  // Muestra un cuadro para elegir uno de los puertos de un bloque.
  Future<_PuertoBloque?> _elegirPuerto(
      String titulo,
      List<_PuertoBloque> puertos,
      ) {

    return showDialog<_PuertoBloque>(
      context: context,
      builder: (dialogContext) {

        return SimpleDialog(
          title: Text(titulo),
          children: [

            for (final p in puertos)
              SimpleDialogOption(
                onPressed: () =>
                    Navigator.pop(dialogContext, p),
                child: Text(
                  p.label,
                  style: const TextStyle(fontSize: 18),
                ),
              ),
          ],
        );
      },
    );
  }


  // Revisa si una conexión hecha con toques es válida y devuelve el motivo si no lo es.
  String? _validarConexionManual(
      ProgramBlockInstance origen,
      _PuertoBloque pOrigen,
      ProgramBlockInstance destino,
      _PuertoBloque pDestino,
      ) {

    if (origen.id == destino.id) {
      return 'No se puede conectar un bloque consigo mismo.';
    }

    if (!_tiposCompatibles(pOrigen.tipo, pDestino.tipo)) {
      return 'No se puede conectar '
          '${_textoTipoPuerto(pOrigen.tipo)} con '
          '${_textoTipoPuerto(pDestino.tipo)}.';
    }

    for (final c in _flowController.connections) {

      if (c.targetNodeId == destino.id &&
          c.targetPortId == pDestino.id) {

        return '${pDestino.label} ya tiene una conexión.';
      }
    }

    final conflicto = conflictoDisenoProgramacion(
      programaOrigen: origen,
      programaDestino: destino,
    );
    if (conflicto != null) {
      return conflicto;
    }

    return null;
  }


  // Crea un cable tocando primero un bloque y después el otro (modo Cable).
  Future<void> _cableConToques(
      Node<ProgramBlockInstance> node,
      ) async {

    final bloque = node.data;

    final nombre = bloque.nombreCompleto;

    // PASO 1: ORIGEN

    if (_cableOrigenPuerto == null) {

      final salidas = _salidasDe(bloque.definition);

      if (salidas.isEmpty) {
        _mensaje('$nombre no tiene salidas.');
        return;
      }

      final puerto = salidas.length == 1
          ? salidas.first
          : await _elegirPuerto(
        'Puerto de salida de $nombre',
        salidas,
      );

      if (puerto == null || !mounted) return;

      setState(() {
        _cableOrigenNodoId = node.id;
        _cableOrigenPuerto = puerto;
      });

      _mensaje(
        'Origen: $nombre (${puerto.label}). '
            'Ahora toque el bloque destino.',
      );

      return;
    }

    // PASO 2: DESTINO

    if (node.id == _cableOrigenNodoId) {
      _mensaje('Elija un bloque distinto al de origen.');
      return;
    }

    final entradas = _entradasDe(bloque.definition);

    if (entradas.isEmpty) {
      _mensaje('$nombre no tiene entradas.');
      return;
    }

    final pDestino = entradas.length == 1
        ? entradas.first
        : await _elegirPuerto(
      'Puerto de entrada de $nombre',
      entradas,
    );

    if (pDestino == null || !mounted) return;

    ProgramBlockInstance? origen;

    for (final b in _bloquesColocados) {
      if (b.id == _cableOrigenNodoId) {
        origen = b;
      }
    }

    if (origen == null || _cableOrigenPuerto == null) {

      setState(() {
        _cableOrigenNodoId = null;
        _cableOrigenPuerto = null;
      });

      return;
    }

    final error = _validarConexionManual(
      origen,
      _cableOrigenPuerto!,
      bloque,
      pDestino,
    );

    if (error != null) {
      _mensaje(error);
      return;
    }

    _flowController.addConnection(
      Connection(
        id: 'cable_${DateTime.now().microsecondsSinceEpoch}',
        sourceNodeId: _cableOrigenNodoId!,
        sourcePortId: _cableOrigenPuerto!.id,
        targetNodeId: node.id,
        targetPortId: pDestino.id,
      ),
    );

    setState(() {
      _cableOrigenNodoId = null;
      _cableOrigenPuerto = null;
    });

    _mensaje('Conexión creada.');
  }


  // Decide qué hacer cuando se toca un bloque según el modo activo (mover, cable o eliminar).
  Future<void> _manejarToqueNodo(
      Node<ProgramBlockInstance> node,
      ) async {

    if (_modoMover) {

      setState(() {
        _nodoAMoverId = node.id;
      });

      return;
    }

    if (_modoEliminar) {
      await _eliminarBloque(node);
      return;
    }

    if (_modoCable) {
      await _cableConToques(node);
      return;
    }

    // Sin ningún modo activo: los bloques de E/S abren la
    // asignación de módulo y puerto.
    if (node.data.espejoDe != null) {
      _mensaje(
        'Este bloque representa un componente de Diseño y Conexiones. '
            'Cambie su asignación allí.',
      );
      return;
    }

    if (node.data.definition.esES) {
      await _asignarPuerto(node);
    } else if (node.data.definition.esVirtual) {
      await _asignarVirtual(node);
    } else if (node.data.definition.esVariableTemporal) {
      await _asignarVariableTemporal(node);
    } else if (node.data.definition.categoria == 'Comparación') {
      await _configurarComparacion(node);
    } else if (node.data.definition.categoria == 'Temporales') {
      await _configurarTemporizador(node);
    }
  }


  // CONFIGURACIÓN DE LOS BLOQUES DE COMPARACIÓN (>= y <)
  //
  // Se compara el valor FINAL de la entrada analógica (por ejemplo
  // bar si el bloque AI está asignado al sensor de presión), no el
  // voltaje que muestra la app.

  // Unidad del valor que recibe el bloque ('' si todavía no hay un
  // bloque AI asignado conectado a su entrada).
  String _unidadDeComparacion(ProgramBlockInstance bloque) {

    final origen = _GrafoPrograma().origenDeEntrada(bloque, 'in_1');

    if (origen == null ||
        origen.definition.id != 'IN_AI' ||
        !origen.asignado) {
      return '';
    }

    return EjecutorGlobal.instance.unidadDePuerto(
      origen.modulo!,
      origen.puerto!,
    );
  }

  // Muestra el cuadro para configurar el valor de comparación de los bloques >= y <.
  Future<void> _configurarComparacion(
      Node<ProgramBlockInstance> node,
      ) async {

    final bloque = node.data;

    final ejecutor = EjecutorGlobal.instance;

    final origen = _GrafoPrograma().origenDeEntrada(bloque, 'in_1');

    String unidad = '';
    String fuente = 'sin entrada. Conecte un bloque AI a este bloque.';
    String actual = '--';

    if (origen != null &&
        origen.definition.id == 'IN_AI' &&
        origen.asignado) {

      final m = origen.modulo!;
      final p = origen.puerto!;

      unidad = ejecutor.unidadDePuerto(m, p);

      final comp = ejecutor.componenteAnalogicoEnPuerto(m, p);

      fuente = '${origen.nombreCompleto} (Módulo $m, Puerto $p)';

      if (comp != null) {
        fuente += ' - ${comp.component.name} ${comp.instanceNumber}';
      }

      final lectura = ejecutor.valorFinalDePuerto(m, p);

      if (lectura != null) {
        actual = '${lectura.toStringAsFixed(2)} $unidad';
      }

    } else if (origen != null) {

      fuente = 'la entrada debe venir de un bloque AI asignado a un '
          'módulo.';
    }

    final esMayor = bloque.definition.id == 'MAYOR_IGUAL';

    final valor = await showDialog<double>(
      context: context,
      builder: (dialogContext) {
        return _DialogoUmbral(
          titulo: 'Configurar ${bloque.nombreCompleto}',
          condicion: esMayor
              ? 'La salida se activa (ON) cuando el valor medido es '
              'mayor o igual al valor de comparación.'
              : 'La salida se activa (ON) cuando el valor medido es '
              'menor que el valor de comparación.',
          fuente: fuente,
          valorActual: actual,
          unidad: unidad,
          umbralActual: bloque.umbral,
        );
      },
    );

    if (valor == null || !mounted) {
      return;
    }

    bloque.umbral = valor;

    _flowController.notifyNodeDataChanged(node.id);

    setState(() {});

    _mensaje(
      '${bloque.nombreCompleto}: valor de comparación '
          '${_formatoNumero(valor)}${unidad.isEmpty ? '' : ' $unidad'}.',
    );
  }


  // CONFIGURACIÓN DE LOS TEMPORIZADORES TON Y TOF
  //
  // El tiempo preestablecido se introduce en segundos y se valida
  // para que permanezca dentro del intervalo de 1 a 20 segundos.
  Future<void> _configurarTemporizador(
      Node<ProgramBlockInstance> node,
      ) async {
    final bloque = node.data;
    final esTon = bloque.definition.id == 'TON';

    final valor = await showDialog<double>(
      context: context,
      builder: (dialogContext) {
        return _DialogoTiempoTemporizador(
          titulo: 'Configurar ${bloque.nombreCompleto}',
          tipo: bloque.definition.nombre,
          tiempoActual: bloque.tiempoSegundos,
          condicion: esTon
              ? 'La salida se activa cuando la entrada permanece en ON '
              'durante el tiempo configurado.'
              : 'La salida se mantiene en ON durante el tiempo configurado '
              'después de que la entrada pasa a OFF.',
        );
      },
    );

    if (valor == null || !mounted) return;

    bloque.tiempoSegundos = valor;
    EjecutorGlobal.instance.reiniciarTemporizador(bloque.id);
    _flowController.notifyNodeDataChanged(node.id);
    setState(() {});

    _mensaje(
      '${bloque.nombreCompleto}: tiempo configurado en '
          '${_formatoNumero(valor)} s.',
    );
  }


  // ASIGNACIÓN DE MÓDULO Y PUERTO (bloques DI / DO / AI)
  //
  // DI y DO pueden reutilizar un mismo puerto físico en varias
  // instancias del mismo bloque. AI conserva la asignación única.

  // Devuelve el nombre del bloque que impide usar ese puerto, o null.
  // Las instancias DI pueden compartir una entrada DI y las instancias
  // DO pueden compartir una salida DO. Los demás tipos mantienen la
  // exclusividad para no cambiar su comportamiento.
  String? _ocupadoPor(
      ProgramBlockInstance bloque,
      int modulo,
      int puerto,
      ) {
    final permiteCompartir =
        bloque.definition.id == 'IN_DI' ||
            bloque.definition.id == 'OUT_DO';

    for (final otro in _bloquesColocados) {
      if (otro.id == bloque.id ||
          otro.espejoDe != null ||
          otro.modulo != modulo ||
          otro.puerto != puerto) {
        continue;
      }

      // Se permite compartir únicamente entre bloques del mismo tipo
      // de E/S digital: DI con DI u DO con DO.
      if (permiteCompartir &&
          otro.definition.id == bloque.definition.id) {
        continue;
      }

      return otro.nombreCompleto;
    }

    return null;
  }

  // Nombres de otras instancias DI/DO que ya utilizan el puerto.
  // Solo informa al usuario: no deshabilita la selección.
  List<String> _bloquesQueCompartenPuerto(
      ProgramBlockInstance bloque,
      int modulo,
      int puerto,
      ) {
    final esCompartible =
        bloque.definition.id == 'IN_DI' ||
            bloque.definition.id == 'OUT_DO';
    if (!esCompartible) return const <String>[];

    return _bloquesColocados
        .where((otro) =>
    otro.id != bloque.id &&
        otro.espejoDe == null &&
        otro.definition.id == bloque.definition.id &&
        otro.modulo == modulo &&
        otro.puerto == puerto)
        .map((otro) => otro.nombreCompleto)
        .toList();
  }


  // Componente de Diseño y Conexiones que tiene asignado ese mismo
  // puerto físico (solo informativo: un bloque DI/DO puede leer o
  // escribir el puerto al que está conectado un componente).
  String? _componenteEnPuerto(
      int modulo,
      int puerto,
      ) {

    for (final c in _DesignScreenState._componentesPersistentes) {

      for (final e in c.asignaciones.entries) {

        if (e.value.modulo == modulo &&
            e.value.puerto == puerto) {

          return '${c.component.name} ${c.instanceNumber} (${e.key})';
        }
      }
    }

    return null;
  }


  // Muestra el cuadro para asignar un bloque DI, DO o AI a un módulo y puerto físico.
  Future<void> _asignarPuerto(
      Node<ProgramBlockInstance> node,
      ) async {

    final bloque = node.data;

    final tipoNecesario =
    _tipoModuloDe(bloque.definition);

    final modulos =
        BluetoothManager.instance.modulos;

    // PASO 1: ELEGIR MÓDULO

    final moduloElegido = await showDialog<ModuloPin>(
      context: context,
      builder: (dialogContext) {

        return SimpleDialog(

          title: Text(
            '${bloque.nombreCompleto}: elija un módulo',
          ),

          children: [

            for (final m in modulos)
              Builder(builder: (_) {

                final compatible =
                    m.conectado && m.tipo == tipoNecesario;

                String detalle;

                if (!m.conectado) {

                  detalle = 'No conectado';

                } else if (m.tipo != tipoNecesario) {

                  detalle = '${m.tipoTexto} (no compatible, se necesita '
                      '${tipoNecesario == 'DO' ? 'salida' : tipoNecesario == 'DI' ? 'entrada digital' : 'entrada analógica'})';

                } else {

                  detalle =
                  '${m.tipoTexto}, ${m.cantidadPines} puertos';
                }

                return SimpleDialogOption(

                  onPressed: compatible
                      ? () => Navigator.pop(dialogContext, m)
                      : null,

                  child: Opacity(

                    opacity: compatible ? 1.0 : 0.4,

                    child: Text(
                      'Módulo ${m.numero}: $detalle',
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
                );
              }),

            if (bloque.asignado)
              SimpleDialogOption(

                onPressed: () => Navigator.pop(
                  dialogContext,
                  ModuloPin(numero: -1),
                ),

                child: const Text(
                  'Quitar asignación actual',
                  style: TextStyle(
                    fontSize: 18,
                    color: Colors.red,
                  ),
                ),
              ),
          ],
        );
      },
    );

    if (moduloElegido == null || !mounted) return;

    if (moduloElegido.numero == -1) {

      bloque.modulo = null;
      bloque.puerto = null;

      _flowController.notifyNodeDataChanged(node.id);

      setState(() {});

      _mensaje(
        'Asignación de ${bloque.nombreCompleto} eliminada.',
      );

      return;
    }

    // PASO 2: ELEGIR PUERTO

    final puerto = await showDialog<int>(
      context: context,
      builder: (dialogContext) {

        return SimpleDialog(

          title: Text(
            'Módulo ${moduloElegido.numero}: elija un puerto',
          ),

          children: [

            for (int i = 1; i <= moduloElegido.cantidadPines; i++)
              Builder(builder: (_) {

                final ocupado = _ocupadoPor(
                  bloque,
                  moduloElegido.numero,
                  i,
                );

                final compartidos = _bloquesQueCompartenPuerto(
                  bloque,
                  moduloElegido.numero,
                  i,
                );

                final componente = _componenteEnPuerto(
                  moduloElegido.numero,
                  i,
                );

                String texto = 'Puerto $i';

                // Los puertos deshabilitados (botón junto a "Pines"
                // en Prueba de pines) no se pueden elegir.
                final habilitado = moduloElegido.puertoHabilitado(i);

                final disponible = ocupado == null && habilitado;

                if (!habilitado) {
                  texto += ' (deshabilitado)';
                } else if (ocupado != null) {
                  texto += ' (ocupado por $ocupado)';
                } else {
                  if (compartidos.isNotEmpty) {
                    texto += ' (compartido con ${compartidos.join(', ')})';
                  }
                  if (componente != null) {
                    texto += ' (conectado a $componente)';
                  }
                }

                return SimpleDialogOption(

                  onPressed: disponible
                      ? () => Navigator.pop(dialogContext, i)
                      : null,

                  child: Opacity(

                    opacity: disponible ? 1.0 : 0.4,

                    child: Text(
                      texto,
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
                );
              }),
          ],
        );
      },
    );

    if (puerto == null || !mounted) return;

    final moduloPrevio = bloque.modulo;
    final puertoPrevio = bloque.puerto;

    bloque.modulo = moduloElegido.numero;
    bloque.puerto = puerto;

    // Una conexión no puede existir a la vez en Diseño y Conexiones y
    // en la programación por bloques.
    final conflicto = conflictoDisenoProgramacion();
    if (conflicto != null) {
      bloque.modulo = moduloPrevio;
      bloque.puerto = puertoPrevio;
      _mensaje(conflicto);
      return;
    }

    _flowController.notifyNodeDataChanged(node.id);

    setState(() {});

    _mensaje(
      '${bloque.nombreCompleto} asignado a Módulo '
          '${moduloElegido.numero}, Puerto $puerto.',
    );
  }

  // ASIGNACIÓN DE VARIABLE VIRTUAL (bloques V DI / V DO)
  //
  // V DI: se asigna a un Switch/Botón colocado en Diseño y
  //       Conexiones (variable V DI n).
  // V DO: se asigna a un LED colocado en Diseño y Conexiones
  //       (variable V DO n).

  // Texto de la variable asignada (null = sin asignar o ya no existe).
  String? _etiquetaVirtual(ProgramBlockInstance bloque) {
    if (bloque.varClave == null) return null;

    for (final v in variablesVirtualesDeDiseno()) {
      if (v.clave == bloque.varClave) {
        return v.tagVirtual;
      }
    }
    return null;
  }

  // Muestra el cuadro para ligar un bloque virtual (V DI o V DO) a un componente de Diseño.
  Future<void> _asignarVirtual(
      Node<ProgramBlockInstance> node,
      ) async {

    final bloque = node.data;
    final esDI = bloque.definition.id == 'V_DI';

    // Variables compatibles: V DI = pines de salida de Switch/Botón,
    // V DO = pines de entrada de LED.
    final candidatas = variablesVirtualesDeDiseno()
        .where((v) => esDI
        ? v.pin!.type == PinType.digitalOutput
        : v.pin!.type == PinType.digitalInput)
        .toList();

    if (candidatas.isEmpty) {
      _mensaje(
        esDI
            ? 'No hay Switch ni Botones en Diseño y Conexiones.'
            : 'No hay LED en Diseño y Conexiones.',
      );
      return;
    }

    // Variables ya usadas por otro bloque del mismo tipo.
    String? ocupadaPor(String clave) {
      for (final otro in _bloquesColocados) {
        if (otro.id != bloque.id &&
            otro.espejoDe == null &&
            otro.definition.id == bloque.definition.id &&
            otro.varClave == clave) {
          return otro.nombreCompleto;
        }
      }
      return null;
    }

    final elegida = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: Text(
            '${bloque.nombreCompleto}: elija '
                '${esDI ? 'un Switch / Botón' : 'un LED'}',
          ),
          children: [
            for (final v in candidatas)
              Builder(builder: (_) {
                final ocupada = ocupadaPor(v.clave);
                final texto =
                    '${v.tagVirtual} · ${v.textoComponente}'
                    '${ocupada != null ? ' (ocupado por $ocupada)' : ''}';
                return SimpleDialogOption(
                  onPressed: ocupada == null
                      ? () => Navigator.pop(dialogContext, v.clave)
                      : null,
                  child: Opacity(
                    opacity: ocupada == null ? 1.0 : 0.4,
                    child: Text(
                      texto,
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
                );
              }),
            if (bloque.varClave != null)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, ''),
                child: const Text(
                  'Quitar asignación actual',
                  style: TextStyle(
                    fontSize: 18,
                    color: Colors.red,
                  ),
                ),
              ),
          ],
        );
      },
    );

    if (elegida == null || !mounted) return;

    if (elegida.isEmpty) {
      bloque.varClave = null;
      _flowController.notifyNodeDataChanged(node.id);
      setState(() {});
      _mensaje(
        'Asignación de ${bloque.nombreCompleto} eliminada.',
      );
      return;
    }

    bloque.varClave = elegida;
    _flowController.notifyNodeDataChanged(node.id);
    setState(() {});

    _mensaje(
      '${bloque.nombreCompleto} asignado a '
          '${_etiquetaVirtual(bloque) ?? elegida}.',
    );
  }

  // ASIGNACIÓN DE VARIABLE TEMPORAL (bloques VT DI / VT DO)
  //
  // Se elige una de las variables VT 1 ... VT 16. Varios VT DO
  // pueden escribir la misma variable (queda ON si alguno entrega
  // ON) y varios VT DI pueden leerla.

  // 'VT3' -> 'VT 3'
  static String _textoVariableTemporal(String clave) {
    return clave.startsWith('VT') ? 'VT ${clave.substring(2)}' : clave;
  }

  // Nota informativa: qué otros bloques escriben o leen la variable.
  String _notaVariableTemporal(
      ProgramBlockInstance bloque,
      String clave,
      ) {

    List<String> nombres(String idDefinicion) {
      return _bloquesColocados
          .where((otro) =>
      otro.id != bloque.id &&
          otro.definition.id == idDefinicion &&
          otro.varClave == clave)
          .map((otro) => otro.nombreCompleto)
          .toList();
    }

    final escritores = nombres('VT_DO');
    final lectores = nombres('VT_DI');

    final partes = <String>[
      if (escritores.isNotEmpty) 'la escribe ${escritores.join(', ')}',
      if (lectores.isNotEmpty) 'la lee ${lectores.join(', ')}',
    ];

    return partes.isEmpty ? '' : '  ·  ${partes.join('  ·  ')}';
  }

  // Muestra el cuadro para elegir la variable temporal de un bloque VT DI o VT DO.
  Future<void> _asignarVariableTemporal(
      Node<ProgramBlockInstance> node,
      ) async {

    final bloque = node.data;

    final elegida = await showDialog<String>(
      context: context,
      builder: (dialogContext) {

        return SimpleDialog(

          title: Text(
            '${bloque.nombreCompleto}: elija una variable temporal',
          ),

          children: [

            for (int i = 1; i <= kVariablesTemporales; i++)
              SimpleDialogOption(

                onPressed: () => Navigator.pop(dialogContext, 'VT$i'),

                child: Text(
                  'VT $i'
                      '${_notaVariableTemporal(bloque, 'VT$i')}'
                      '${bloque.varClave == 'VT$i' ? '   ✓' : ''}',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: bloque.varClave == 'VT$i'
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
              ),

            if (bloque.varClave != null)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, ''),
                child: const Text(
                  'Quitar asignación actual',
                  style: TextStyle(
                    fontSize: 18,
                    color: Colors.red,
                  ),
                ),
              ),
          ],
        );
      },
    );

    if (elegida == null || !mounted) return;

    bloque.varClave = elegida.isEmpty ? null : elegida;

    _flowController.notifyNodeDataChanged(node.id);

    setState(() {});
  }

  // CABECERA PRINCIPAL

  // Construye la cabecera de la pantalla de Programación por bloques.
  Widget construirCabecera(
      BuildContext context,
      ) {

    final size =
        MediaQuery.of(context).size;

    final alto =
    (size.height * 0.105)
        .clamp(65.0, 110.0);

    final iconSize =
    (alto * 0.48)
        .clamp(28.0, 52.0);

    final margen =
    (size.width * 0.015)
        .clamp(12.0, 30.0);

    return Container(

      height:
      alto,

      decoration:
      const BoxDecoration(

        border:
        Border(
          bottom:
          BorderSide(
            color:
            Colors.black,
            width:
            1.5,
          ),
        ),

      ),

      child:
      Row(

        children: [

          // VOLVER A INICIO

          SizedBox(

            width:
            (size.width * 0.055)
                .clamp(65.0, 120.0),

            child:
            IconButton(

              iconSize:
              iconSize,

              padding:
              EdgeInsets.only(
                left:
                margen,
              ),

              icon:
              const Icon(
                Icons.arrow_back,
                color:
                Colors.black,
              ),

              tooltip:
              'Volver a inicio',

              onPressed: () {
                AppNav.irAInicio(context);
              },

            ),

          ),

          // DISEÑO Y CONEXIONES

          Expanded(

            child:
            IconButton(

              iconSize:
              iconSize,

              icon:
              const Icon(
                Icons.touch_app_outlined,
                color:
                Colors.black,
              ),

              tooltip:
              'Diseño y conexiones',

              onPressed: () {
                AppNav.cambiarA(
                  context,
                  const DesignScreen(),
                );
              },

            ),

          ),

          // MONITOREO SÍNCRONO

          Expanded(

            child:
            IconButton(

              iconSize:
              iconSize,

              icon:
              const Icon(
                Icons.monitor_heart_outlined,
                color:
                Colors.black,
              ),

              tooltip:
              'Monitoreo síncrono',

              onPressed: () {
                AppNav.cambiarA(
                  context,
                  const MonitoreoScreen(),
                );
              },

            ),

          ),

          // TÍTULO

          Expanded(

            flex:
            4,

            child:
            Center(

              child:
              Text(

                'Programación por bloques',

                textAlign:
                TextAlign.center,

                style:
                TextStyle(

                  fontSize:
                  (alto * 0.30)
                      .clamp(
                    18.0,
                    32.0,
                  ),

                  fontWeight:
                  FontWeight.w500,

                  color:
                  Colors.black,

                ),

              ),

            ),

          ),

          // DESHACER

          Expanded(

            child:
            IconButton(

              iconSize:
              iconSize,

              icon:
              const Icon(
                Icons.undo,
                color:
                Colors.black,
              ),

              tooltip:
              'Deshacer',

              onPressed: () {

                // La lógica de historial se implementará
                // posteriormente.

              },

            ),

          ),

          // REHACER

          Expanded(

            child:
            IconButton(

              iconSize:
              iconSize,

              icon:
              const Icon(
                Icons.redo,
                color:
                Colors.black,
              ),

              tooltip:
              'Rehacer',

              onPressed: () {

                // La lógica de historial se implementará
                // posteriormente.

              },

            ),

          ),

          // ABRIR/CERRAR PANEL DE BLOQUES

          SizedBox(

            width:
            (size.width * 0.055)
                .clamp(65.0, 120.0),

            child:
            IconButton(

              iconSize:
              iconSize,

              icon:
              const Icon(
                Icons.code,
                color:
                Colors.black,
              ),

              tooltip:
              'Abrir/cerrar selección de bloques',

              onPressed: () {

                setState(() {

                  mostrarProgramacion =
                  !mostrarProgramacion;

                });

              },

            ),

          ),

        ],

      ),

    );

  }


  // PESTAÑAS DE CATEGORÍAS

  // Construye las pestañas de categorías de bloques.
  Widget construirPestanasCategorias(
      BuildContext context,
      ) {

    return SizedBox(

      height:
      w(context, 60)
          .clamp(
        45.0,
        65.0,
      ),

      child:
      Row(

        children: [

          Expanded(
            child:
            construirPestanaCategoria(
              context,
              'Lógicos',
            ),
          ),

          Expanded(
            child:
            construirPestanaCategoria(
              context,
              'Temporales',
            ),
          ),

          Expanded(
            child:
            construirPestanaCategoria(
              context,
              'Comparación',
            ),
          ),

          Expanded(
            child:
            construirPestanaCategoria(
              context,
              'I/Os',
            ),
          ),

        ],

      ),

    );

  }


  // PESTAÑA INDIVIDUAL

  // Construye una pestaña de categoría.
  Widget construirPestanaCategoria(
      BuildContext context,
      String nombre,
      ) {

    final seleccionada =
        categoriaSeleccionada ==
            nombre;

    return GestureDetector(

      onTap: () {

        setState(() {

          categoriaSeleccionada =
              nombre;

        });

      },

      child:
      Container(

        alignment:
        Alignment.center,

        decoration:
        BoxDecoration(

          color:
          seleccionada
              ? Colors.black
              : Colors.white,

          border:
          const Border(

            right:
            BorderSide(
              color:
              Colors.black,
              width:
              1.0,
            ),

          ),

        ),

        // FittedBox: con 4 pestañas el texto se reduce si no cabe.
        child:
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(

              nombre,

              textAlign:
              TextAlign.center,

              style:
              TextStyle(

                fontSize:
                w(context, 18)
                    .clamp(
                  11.0,
                  19.0,
                ),

                color:
                seleccionada
                    ? Colors.white
                    : Colors.black,

                fontWeight:
                seleccionada
                    ? FontWeight.bold
                    : FontWeight.normal,

              ),

            ),
          ),
        ),

      ),

    );

  }


  // FICHA COMPACTA DE LA PALETA
  //
  // Una fila por bloque (antes se dibujaba el bloque completo
  // dentro de una cuadrícula y se veía apretado).

  // Construye la ficha de un bloque en la paleta.
  Widget _construirFichaBloque(
      BuildContext context,
      ProgramBlockDefinition definicion,
      ) {

    return Container(

      height: _fichaAlto,

      padding: const EdgeInsets.symmetric(
        horizontal: 14,
      ),

      decoration: BoxDecoration(

        color: Colors.white,

        border: Border.all(
          color: Colors.black,
          width: 1.2,
        ),

        borderRadius: BorderRadius.circular(8),
      ),

      child: Row(

        children: [

          Expanded(

            child: Text(

              definicion.nombre,

              maxLines: 1,

              overflow: TextOverflow.ellipsis,

              style: TextStyle(
                fontSize:
                w(context, 22).clamp(15.0, 22.0),
                fontWeight: FontWeight.bold,
                color: Colors.black,
              ),
            ),
          ),

          Text(

            (definicion.esES ||
                definicion.esVirtual ||
                definicion.esVariableTemporal)
                ? _descripcionES(definicion)
                : '${definicion.entradas} '
                '${_textoTipoPuerto(definicion.tipoEntrada)}'
                '  •  '
                '${definicion.salidas} '
                '${_textoTipoPuerto(definicion.tipoSalida)}',

            style: TextStyle(
              fontSize:
              w(context, 14).clamp(10.0, 14.0),
              color: Colors.grey[700],
            ),
          ),
        ],
      ),
    );
  }


  // ELEMENTO DE LA PALETA
  //
  // Mantener presionado y arrastrar al espacio de trabajo.
  // Un toque también añade el bloque al centro visible.

  // Construye un elemento de la paleta que se puede arrastrar al área de trabajo.
  Widget construirElementoPaleta(
      BuildContext context,
      ProgramBlockDefinition definicion,
      ) {

    final ficha =
    _construirFichaBloque(context, definicion);

    return Padding(

      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 5,
      ),

      child: LongPressDraggable<ProgramBlockDefinition>(

        data: definicion,

        feedback: Material(

          color: Colors.transparent,

          child: Opacity(

            opacity: 0.9,

            child: SizedBox(
              width: _feedbackAncho,
              height: _fichaAlto,
              child: _construirFichaBloque(
                context,
                definicion,
              ),
            ),
          ),
        ),

        childWhenDragging: Opacity(
          opacity: 0.35,
          child: ficha,
        ),

        child: GestureDetector(

          onTap: () {
            agregarBloqueAlCentro(definicion);
          },

          child: ficha,
        ),
      ),
    );
  }


  // PANEL LATERAL DE SELECCIÓN DE BLOQUES

  // Construye el panel con la paleta de bloques.
  Widget construirPanelProgramacion(
      BuildContext context,
      ) {

    final bloques =
    obtenerBloquesCategoria();

    return Container(

      decoration: const BoxDecoration(
        border: Border(
          left: BorderSide(
            color: Colors.black,
            width: 1.5,
          ),
        ),
      ),

      child: Column(

        children: [

          // CATEGORÍAS

          construirPestanasCategorias(
            context,
          ),

          // LISTA DE BLOQUES

          Expanded(

            child: Container(

              decoration: const BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: Colors.black,
                    width: 1.0,
                  ),
                ),
              ),

              child: Scrollbar(

                child: ListView.builder(

                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                  ),

                  itemCount: bloques.length,

                  itemBuilder: (context, index) {

                    return construirElementoPaleta(
                      context,
                      bloques[index],
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }


  // VISTA DEL BLOQUE DENTRO DEL NODE FLOW
  //
  // No calcula AND/OR/etc. Solo representa el bloque; los
  // puertos los dibuja el NodeFlow en los bordes.

  // Construye el widget de un bloque dentro del área de trabajo (nombre, puertos, estado y valores).
  Widget construirBloqueNodeFlow(
      BuildContext context,
      Node<ProgramBlockInstance> node,
      ) {
    final bloque = node.data;
    final esTemporizador =
        bloque.definition.id == 'TON' || bloque.definition.id == 'TOF';

    // Los nombres largos (por ejemplo "Set-Reset 1") usan letra menor.
    final tamanoTitulo = esTemporizador
        ? 23.0
        : (bloque.nombreCompleto.length > 9 ? 22.0 : 28.0);
    final tamanoTexto = esTemporizador ? 13.0 : 16.0;
    final espacio = esTemporizador ? 3.0 : 6.0;

    // Estado de la salida Q de un Set-Reset.
    final esSR = bloque.definition.id == 'SR';
    final estadoQ =
        esSR && EjecutorGlobal.instance.estadoSR(bloque.id);

    // SET-RESET: distribución propia.
    //
    // Las etiquetas de los puertos (SET y RESET a la izquierda,
    // Q a la derecha) ocupan la franja central del bloque. Por
    // eso los textos se reparten así:
    //   - arriba: el nombre (por encima de la etiqueta SET),
    //   - al centro: "Retención" con margen lateral amplio
    //     (queda entre las etiquetas SET/RESET y la etiqueta Q),
    //   - abajo: el estado de Q (por debajo de la etiqueta RESET).
    if (esSR) {
      return Container(
        width: _nodoAncho,
        height: _nodoAlto,
        padding: const EdgeInsets.symmetric(
          horizontal: 30,
          vertical: 8,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(
            color: node.isSelected
                ? Colors.black
                : Colors.grey.shade700,
            width: node.isSelected ? 2.5 : 1.5,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Nombre (arriba, sobre la etiqueta SET).
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                bloque.nombreCompleto,
                textAlign: TextAlign.center,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 22,
                  height: 1.0,
                  fontWeight: FontWeight.bold,
                  color: Colors.black,
                ),
              ),
            ),

            // Descripción (al centro, entre las etiquetas laterales).
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 36),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Retención',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.0,
                    color: Colors.grey.shade700,
                  ),
                ),
              ),
            ),

            // Estado de la salida Q (abajo, bajo la etiqueta RESET).
            Text(
              'Q: ${estadoQ ? 'ON' : 'OFF'}',
              textAlign: TextAlign.center,
              maxLines: 1,
              style: TextStyle(
                fontSize: 16,
                height: 1.0,
                fontWeight: FontWeight.bold,
                color: estadoQ
                    ? Colors.green.shade700
                    : Colors.grey.shade700,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      width: _nodoAncho,
      height: _nodoAlto,
      // Margen lateral para no chocar con los puertos. En los
      // temporizadores se reduce el padding vertical para evitar overflow.
      padding: EdgeInsets.symmetric(
        horizontal: 30,
        vertical: esTemporizador ? 6 : 10,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(
          color: node.isSelected
              ? Colors.black
              : (bloque.espejoDe != null
              ? Colors.blue.shade700
              : Colors.grey.shade700),
          width: node.isSelected ? 2.5 : 1.5,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Cuenta ascendente en segundos, situada encima del TON/TOF.
          if (esTemporizador) ...[
            Text(
              bloque.tiempoSegundos == null
                  ? 'Cuenta: ${EjecutorGlobal.instance.textoCuentaTemporizador(bloque.id)} s'
                  : 'Cuenta: ${EjecutorGlobal.instance.textoCuentaTemporizador(bloque.id)} / ${_formatoNumero(bloque.tiempoSegundos!)} s',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.0,
                fontWeight: FontWeight.bold,
                color: Colors.blue.shade800,
              ),
            ),
            const SizedBox(height: 2),
          ],

          Text(
            bloque.nombreCompleto,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: tamanoTitulo,
              height: 1.0,
              fontWeight: FontWeight.bold,
              color: Colors.black,
            ),
          ),

          SizedBox(height: espacio),

          Text(
            (bloque.definition.esES ||
                bloque.definition.esVirtual ||
                bloque.definition.esVariableTemporal)
                ? _descripcionES(bloque.definition)
                : bloque.definition.categoria,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: tamanoTexto,
              height: 1.0,
              color: Colors.grey.shade700,
            ),
          ),

          // Tiempo configurado de los bloques TON/TOF.
          if (esTemporizador) ...[
            SizedBox(height: espacio),
            Text(
              bloque.tiempoSegundos == null
                  ? 'Toque para configurar (1–20 s)'
                  : 'Tiempo: ${_formatoNumero(bloque.tiempoSegundos!)} s',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.0,
                fontWeight: FontWeight.bold,
                color: bloque.tiempoSegundos == null
                    ? Colors.red.shade700
                    : Colors.green.shade700,
              ),
            ),
          ],

          // Asignación de módulo y puerto (bloques de E/S).
          if (bloque.definition.esES || bloque.definition.esVirtual) ...[
            const SizedBox(height: 6),
            Text(
              bloque.definition.esVirtual
                  ? (_etiquetaVirtual(bloque) ?? 'Sin asignar')
                  : (bloque.asignado
                  ? 'Módulo ${bloque.modulo} • Puerto ${bloque.puerto}'
                  : 'Sin asignar'),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: (bloque.definition.esVirtual
                    ? _etiquetaVirtual(bloque) != null
                    : bloque.asignado)
                    ? Colors.green.shade700
                    : Colors.red.shade700,
              ),
            ),
          ],

          // Variable temporal asignada (bloques VT DI y VT DO).
          if (bloque.definition.esVariableTemporal) ...[
            const SizedBox(height: 6),
            Text(
              bloque.varClave == null
                  ? 'Sin asignar'
                  : '${_textoVariableTemporal(bloque.varClave!)}'
                  '${EjecutorGlobal.instance.corriendo ? (EjecutorGlobal.instance.valorVariableTemporal(bloque.varClave) ? '  ·  ON' : '  ·  OFF') : ''}',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: bloque.varClave != null
                    ? Colors.green.shade700
                    : Colors.red.shade700,
              ),
            ),
          ],

          // Valor de comparación (bloques >= y <).
          if (bloque.definition.categoria == 'Comparación') ...[
            const SizedBox(height: 6),
            Text(
              bloque.umbral == null
                  ? 'Toque para configurar'
                  : '${bloque.definition.nombre} '
                  '${_formatoNumero(bloque.umbral!)} '
                  '${_unidadDeComparacion(bloque)}'.trim(),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: bloque.umbral == null
                    ? Colors.red.shade700
                    : Colors.green.shade700,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ÁREA DE TRABAJO (NODE FLOW)

  // Construye el área de trabajo donde se colocan los bloques y se dibujan los cables.
  Widget construirEspacioTrabajo(
      BuildContext context,
      ) {

    final theme =
    NodeFlowTheme.light.copyWith(
      portTheme: PortTheme.light.copyWith(
        size: const Size(_puertoTam, _puertoTam),
        labelTextStyle: _estiloEtiquetaPuerto,
        labelOffset: 4,
      ),
    );

    final tamBoton =
    w(context, 90).clamp(65.0, 100.0);

    final margenBoton =
    w(context, 20).clamp(12.0, 25.0);

    return Stack(

      key: _workspaceKey,

      children: [

        // NODE FLOW

        DragTarget<ProgramBlockDefinition>(

          onWillAcceptWithDetails: (details) {
            return true;
          },

          onAcceptWithDetails: (details) {

            colocarBloqueDesdeArrastre(
              details.data,
              details.offset,
            );
          },

          builder: (
              context,
              candidateData,
              rejectedData,
              ) {

            return Stack(

              children: [

                Positioned.fill(

                  child: Listener(

                    behavior: HitTestBehavior.translucent,

                    onPointerDown: (evento) {
                      _ultimoToqueGlobal = evento.position;
                    },

                    child: NodeFlowEditor<
                        ProgramBlockInstance,
                        dynamic>(

                      controller: _flowController,

                      theme: theme,

                      behavior: NodeFlowBehavior.design,

                      nodeBuilder: construirBloqueNodeFlow,

                      events: NodeFlowEvents<
                          ProgramBlockInstance,
                          dynamic>(

                        // BLOQUES
                        node: NodeEvents<ProgramBlockInstance>(
                          onTap: (node) {
                            _ProgrammingScreenState._activo
                                ?._manejarToqueNodo(node);
                          },
                        ),

                        // CONEXIONES
                        connection: ConnectionEvents<
                            ProgramBlockInstance,
                            dynamic>(
                          onBeforeStart: (context) {
                            return _ProgrammingScreenState._activo
                                ?._validarInicioConexion(context) ??
                                ConnectionValidationResult.deny(
                                  reason: 'La pantalla no está lista.',
                                  showMessage: false,
                                );
                          },

                          onBeforeComplete: (context) {
                            return _ProgrammingScreenState._activo
                                ?._validarConexion(context) ??
                                ConnectionValidationResult.deny(
                                  reason: 'La pantalla no está lista.',
                                  showMessage: false,
                                );
                          },

                          onCreated: (connection) {
                            _ProgrammingScreenState._activo
                                ?._alCrearConexion();
                          },

                          // Con el botón Cable activo, tocar un
                          // cable ofrece eliminarlo.
                          onTap: (connection) {
                            _ProgrammingScreenState._activo
                                ?._tocarCable(connection);
                          },
                        ),

                        // CANVAS
                        viewport: ViewportEvents(
                          onCanvasTap: (position) {
                            _ProgrammingScreenState._activo
                                ?._tocarCanvas();
                          },
                        ),
                      ),
                    ),
                  ),
                ),

                // MENSAJE INICIAL

                if (_bloquesColocados.isEmpty)

                  Center(

                    child: IgnorePointer(

                      child: Text(

                        'Espacio de trabajo',

                        style: TextStyle(
                          fontSize: w(context, 28)
                              .clamp(18.0, 30.0),
                          color: Colors.grey,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),

        // AVISO DE MODO ACTIVO

        if (_modoMover || _modoCable || _modoEliminar)

          Positioned(

            top: 12,
            left: 0,
            right: 0,

            child: IgnorePointer(

              child: Center(

                child: Container(

                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),

                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(
                      color: Colors.blue,
                      width: 2,
                    ),
                    borderRadius:
                    BorderRadius.circular(20),
                  ),

                  child: Text(

                    _textoModoActivo,

                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.blue,
                    ),
                  ),
                ),
              ),
            ),
          ),

        // BOTÓN CABLE

        Positioned(

          left: margenBoton,
          bottom: margenBoton,

          child: _construirBotonModo(
            context: context,
            icono: Icons.cable,
            activo: _modoCable,
            tamano: tamBoton,
            onTap: _alternarModoCable,
          ),
        ),

        // BOTÓN MOVER

        Positioned(

          left: margenBoton + tamBoton + 12,
          bottom: margenBoton,

          child: _construirBotonModo(
            context: context,
            icono: Icons.open_with,
            activo: _modoMover,
            tamano: tamBoton,
            onTap: _alternarModoMover,
          ),
        ),

        // BOTÓN ELIMINAR BLOQUE

        Positioned(

          left: margenBoton + (tamBoton + 12) * 2,
          bottom: margenBoton,

          child: _construirBotonModo(
            context: context,
            icono: Icons.delete_outline,
            activo: _modoEliminar,
            tamano: tamBoton,
            onTap: _alternarModoEliminar,
          ),
        ),
      ],
    );
  }


  // Botón cuadrado de modo (cable / mover), igual al de Diseño
  // y Conexiones.
  Widget _construirBotonModo({
    required BuildContext context,
    required IconData icono,
    required bool activo,
    required double tamano,
    required VoidCallback onTap,
  }) {

    return Material(

      color: Colors.white,

      child: InkWell(

        onTap: onTap,

        borderRadius: BorderRadius.circular(15),

        child: Container(

          width: tamano,
          height: tamano,

          decoration: BoxDecoration(

            border: Border.all(
              color: activo ? Colors.blue : Colors.black,
              width: activo ? 3 : 1.5,
            ),

            borderRadius: BorderRadius.circular(15),
          ),

          child: Icon(
            icono,
            size: w(context, 48).clamp(32.0, 55.0),
            color: activo ? Colors.blue : Colors.black,
          ),
        ),
      ),
    );
  }


  // INTERFAZ PRINCIPAL

  @override
  // Construye la pantalla completa de Programación por bloques.
  Widget build(
      BuildContext context,
      ) {

    return Scaffold(

      backgroundColor: Colors.white,

      body: SafeArea(

        child: Column(

          children: [

            // CABECERA

            construirCabecera(
              context,
            ),

            // CONTENIDO

            Expanded(

              child: Row(

                children: [

                  // ESPACIO DE TRABAJO

                  Expanded(

                    flex: mostrarProgramacion
                        ? 70
                        : 100,

                    child: construirEspacioTrabajo(
                      context,
                    ),
                  ),

                  // PANEL LATERAL

                  if (mostrarProgramacion)

                    Expanded(

                      flex: 30,

                      child: construirPanelProgramacion(
                        context,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}


// PANTALLA DE MONITOREO SÍNCRONO

// Variable que se puede monitorear: un pin de un componente
// colocado en Diseño y Conexiones.
//
//  - Pin asignado a Módulo/Puerto  -> variable FÍSICA.
//  - Pin sin asignar de un componente de la categoría 'Otros'
//    (Switch, Botón, LED)           -> variable VIRTUAL:
//        V DI n = señal que genera un Switch/Botón (se puede accionar)
//        V DO n = entrada de un LED (solo se observa su estado)
class VariableMonitoreo {
  // Componente y pin de Diseño y Conexiones. Son null cuando la
  // variable es un puerto de un módulo que NO está conectado a
  // ningún componente.
  final PlacedComponent? componente;

  final PinModel? pin;

  // Solo para variables virtuales. Ejemplo: 'V DI 2'.
  final String tagVirtual;

  final AsignacionPin? asignacion;

  VariableMonitoreo({
    this.componente,
    this.pin,
    required this.tagVirtual,
    required this.asignacion,
  });

  // Puerto de un módulo sin componente conectado.
  bool get sinComponente => componente == null || pin == null;

  bool get esVirtual => !sinComponente && asignacion == null;

  // Switch / Botón virtual: se puede accionar desde esta pantalla.
  bool get esEntradaVirtual =>
      esVirtual && pin!.type == PinType.digitalOutput;

  bool get esAnalogica {
    if (sinComponente) {
      final a = asignacion;
      final modulos = BluetoothManager.instance.modulos;
      if (a == null || a.modulo < 1 || a.modulo > modulos.length) {
        return false;
      }
      return modulos[a.modulo - 1].tipo == 'AI';
    }
    return pin!.type == PinType.analogOutput ||
        pin!.type == PinType.analogInput;
  }

  // Clave única y estable de la variable.
  String get clave {
    if (sinComponente) {
      return 'MOD|${asignacion!.modulo}|${asignacion!.puerto}';
    }
    return '${componente!.instanceId}|${pin!.id}';
  }

  String get textoVariable {
    if (esVirtual) {
      return tagVirtual;
    }

    return 'Módulo ${asignacion!.modulo}\n'
        'Pin ${asignacion!.puerto}';
  }

  String get textoVariableLinea =>
      textoVariable.replaceAll('\n', ' · ');

  String get textoComponente {
    if (sinComponente) {
      return 'No conectado';
    }

    final base =
        '${componente!.component.name} '
        '${componente!.instanceNumber}';

    final cantidadPines =
        componente!.inputs.length +
            componente!.outputs.length;

    // Si el componente tiene varios pines, se indica cuál es.
    return cantidadPines > 1
        ? '$base (${pin!.label})'
        : base;
  }
}


// Pantalla de Monitoreo: tabla con el estado en vivo de las variables del sistema.
class MonitoreoScreen extends StatefulWidget {

  const MonitoreoScreen({
    super.key,
  });

  @override
  State<MonitoreoScreen> createState() =>
      _MonitoreoScreenState();
}


// Estado de la pantalla de Monitoreo.
class _MonitoreoScreenState extends State<MonitoreoScreen> {

  final BluetoothManager bluetooth =
      BluetoothManager.instance;

  // ESTADO PERSISTENTE (se conserva al salir y volver)

  // Claves de las variables que están en la lista de monitoreo.
  static final List<String> _clavesMonitoreadas = [];

  // El ejecutor global corre el programa y los cables de Diseño y
  // Conexiones aunque esta pantalla esté cerrada.
  final EjecutorGlobal ejecutor = EjecutorGlobal.instance;

  // Modo eliminar: toque una fila para quitarla de la lista.
  bool _modoEliminar = false;

  // INICIO / CIERRE

  @override
  // Se ejecuta al abrir la pantalla: se suscribe a los cambios del ejecutor y del Bluetooth.
  void initState() {
    super.initState();

    // El ejecutor avisa de cada cambio de Bluetooth y del sistema.
    ejecutor.addListener(_actualizarPantalla);

    // Si ya existe conexión, se piden los módulos para tener su estado
    // actualizado (si el sistema está en marcha no se piden, para no
    // reiniciar los valores de las salidas que se están controlando).
    if (bluetooth.conectado && !ejecutor.corriendo) {
      bluetooth.solicitarModulos();
    }
  }

  // Redibuja la pantalla cuando cambian los datos.
  void _actualizarPantalla() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  // Se ejecuta al cerrar la pantalla: deja de escuchar los cambios.
  void dispose() {
    ejecutor.removeListener(_actualizarPantalla);

    // NO desconectar Bluetooth ni detener el sistema.
    super.dispose();
  }

  // Muestra un mensaje corto en la parte inferior de la pantalla.
  void _mensaje(String texto) {

    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(texto),
        ),
      );
  }


  // VARIABLES DISPONIBLES
  //
  //  - Pines de componentes colocados en Diseño y Conexiones.
  //  - Puertos de los módulos conectados que NO están asignados a
  //    ningún componente (en "Componente conectado" aparecen como
  //    "No conectado").

  // Reúne todas las variables que se pueden monitorear (puertos de los módulos, componentes y variables virtuales).
  List<VariableMonitoreo> _todasLasVariables() {
    final lista = <VariableMonitoreo>[];

    // Los tags virtuales se numeran según el orden en que
    // se colocaron los componentes, así no cambian al añadir
    // o quitar variables de la lista de monitoreo.
    int contadorDI = 0;
    int contadorDO = 0;

    for (final comp
    in _DesignScreenState._componentesPersistentes) {
      final pines = <PinModel>[
        ...comp.inputs,
        ...comp.outputs,
      ];

      for (final pin in pines) {
        final asignacion = comp.asignaciones[pin.id];

        // VARIABLE FÍSICA
        if (asignacion != null) {
          lista.add(
            VariableMonitoreo(
              componente: comp,
              pin: pin,
              tagVirtual: '',
              asignacion: asignacion,
            ),
          );
          continue;
        }

        // VARIABLE VIRTUAL
        if (comp.component.category != 'Otros') {
          continue;
        }

        String tag;
        if (pin.type == PinType.digitalOutput) {
          contadorDI++;
          tag = 'V DI $contadorDI';
        } else if (pin.type == PinType.digitalInput) {
          contadorDO++;
          tag = 'V DO $contadorDO';
        } else {
          continue;
        }

        lista.add(
          VariableMonitoreo(
            componente: comp,
            pin: pin,
            tagVirtual: tag,
            asignacion: null,
          ),
        );
      }
    }

    // PUERTOS DE MÓDULOS SIN COMPONENTE CONECTADO
    final usados = <String>{
      for (final v in lista)
        if (v.asignacion != null)
          '${v.asignacion!.modulo}|${v.asignacion!.puerto}',
    };

    for (final modulo in bluetooth.modulos) {
      if (!modulo.conectado) {
        continue;
      }
      for (int puerto = 1; puerto <= modulo.cantidadPines; puerto++) {
        if (usados.contains('${modulo.numero}|$puerto')) {
          continue;
        }
        // Puertos deshabilitados por el usuario.
        if (!modulo.puertoHabilitado(puerto)) {
          continue;
        }
        lista.add(
          VariableMonitoreo(
            tagVirtual: '',
            asignacion: AsignacionPin(
              modulo: modulo.numero,
              puerto: puerto,
            ),
          ),
        );
      }
    }

    return lista;
  }

  // Variables que están en la lista de monitoreo, en el orden
  // en que se añadieron.
  List<VariableMonitoreo> _filasMonitoreadas() {
    final todas = _todasLasVariables();
    final filas = <VariableMonitoreo>[];

    for (final clave in _clavesMonitoreadas) {
      VariableMonitoreo? encontrada;

      for (final v in todas) {
        if (v.clave == clave) {
          encontrada = v;
          break;
        }
      }

      // Puerto de un módulo que dejó de estar disponible (por ejemplo,
      // el módulo se desconectó): se sigue mostrando.
      if (encontrada == null && clave.startsWith('MOD|')) {
        final partes = clave.split('|');
        final modulo =
        int.tryParse(partes.length > 1 ? partes[1] : '');
        final puerto =
        int.tryParse(partes.length > 2 ? partes[2] : '');

        if (modulo != null && puerto != null) {
          // Si ahora un componente usa ese puerto, se muestra el componente.
          for (final v in todas) {
            if (v.asignacion != null &&
                v.asignacion!.modulo == modulo &&
                v.asignacion!.puerto == puerto) {
              encontrada = v;
              break;
            }
          }

          encontrada ??= VariableMonitoreo(
            tagVirtual: '',
            asignacion: AsignacionPin(
              modulo: modulo,
              puerto: puerto,
            ),
          );
        }
      }

      // Un puerto deshabilitado ya no se muestra.
      if (encontrada != null &&
          encontrada.asignacion != null &&
          !bluetooth.puertoHabilitado(
            encontrada.asignacion!.modulo,
            encontrada.asignacion!.puerto,
          )) {
        continue;
      }

      if (encontrada != null) {
        filas.add(encontrada);
      }
    }

    return filas;
  }

  // LECTURA DE ESTADOS (los calcula el ejecutor global)

  // Valor actual de un puerto de un módulo (null = sin datos).
  double? _valorFisico(AsignacionPin a) {
    return ejecutor.valorFisico(a);
  }

  // Estado de una entrada virtual (LED): sigue al programa por
  // bloques o al cable de Diseño y Conexiones mientras el sistema
  // está en marcha.
  bool _estadoSalidaVirtual(VariableMonitoreo v) {
    return ejecutor.estadoSalidaVirtual(v);
  }

  // Da formato a un número para mostrarlo en la tabla.
  String _formatearNumero(double valor) {
    if (valor == valor.roundToDouble()) {
      return valor.toInt().toString();
    }

    return valor.toStringAsFixed(2);
  }

  // ACCIONAR UN SWITCH / BOTÓN VIRTUAL

  // Cambia el estado de un switch o botón virtual desde la tabla de Monitoreo.
  void _cambiarEntradaVirtual(
      VariableMonitoreo v,
      bool encendido,
      ) {
    // El ejecutor reenvía el estado a las salidas físicas cableadas y
    // recalcula el programa por bloques.
    ejecutor.cambiarEntradaVirtual(v.clave, encendido);

    if (!ejecutor.corriendo) {
      _mensaje(
        'El sistema está detenido. Pulse Comenzar en Diseño y '
            'conexiones para enviar las órdenes al ESP32.',
      );
    }
  }


  // AÑADIR VARIABLES

  // Muestra el cuadro para elegir qué variables añadir a la tabla.
  Future<void> _anadirVariables() async {

    final todas = _todasLasVariables();

    final disponibles = todas
        .where(
          (v) => !_clavesMonitoreadas.contains(v.clave),
    )
        .toList();

    if (disponibles.isEmpty) {

      _mensaje(
        todas.isEmpty
            ? 'No hay variables. Conecte módulos por Bluetooth o coloque '
            'componentes en Diseño y conexiones.'
            : 'Todas las variables ya están en la lista.',
      );

      return;
    }

    final seleccion = <String>{};

    final confirmado = await showDialog<bool>(

      context: context,

      builder: (dialogContext) {

        return StatefulBuilder(

          builder: (context, setDialog) {

            return AlertDialog(

              title: const Text('Añadir variables'),

              content: SizedBox(

                width: 520,

                child: ListView(

                  shrinkWrap: true,

                  children: [

                    for (final v in disponibles)

                      CheckboxListTile(

                        value: seleccion.contains(v.clave),

                        controlAffinity:
                        ListTileControlAffinity.leading,

                        onChanged: (marcado) {

                          setDialog(() {

                            if (marcado == true) {

                              seleccion.add(v.clave);

                            } else {

                              seleccion.remove(v.clave);
                            }
                          });
                        },

                        title: Text(v.textoVariableLinea),

                        subtitle: Text(v.textoComponente),
                      ),
                  ],
                ),
              ),

              actions: [

                TextButton(
                  onPressed: () =>
                      Navigator.pop(dialogContext, false),
                  child: const Text('Cancelar'),
                ),

                TextButton(
                  onPressed: seleccion.isEmpty
                      ? null
                      : () =>
                      Navigator.pop(dialogContext, true),
                  child: const Text('Añadir'),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmado != true || !mounted) return;

    setState(() {

      for (final v in disponibles) {

        if (seleccion.contains(v.clave)) {

          _clavesMonitoreadas.add(v.clave);
        }
      }
    });
  }


  // ELIMINAR VARIABLES

  // Activa o desactiva el modo Eliminar de la tabla.
  void _alternarModoEliminar() {

    setState(() {

      _modoEliminar = !_modoEliminar;
    });

    _mensaje(
      _modoEliminar
          ? 'Eliminar activado: toque una variable para quitarla '
          'de la lista.'
          : 'Eliminar desactivado.',
    );
  }

  // Quita una variable de la tabla de Monitoreo.
  void _quitarVariable(VariableMonitoreo v) {

    setState(() {

      _clavesMonitoreadas.remove(v.clave);
    });

    _mensaje('${v.textoVariableLinea} quitada de la lista.');
  }


  // NAVEGACIÓN ENTRE PANTALLAS

  // Se reemplaza lo que hay sobre el inicio para que "volver"
  // siempre regrese a la pantalla de inicio.

  // Abre la pantalla de Diseño y Conexiones.
  void _irADiseno() {
    AppNav.cambiarA(context, const DesignScreen());
  }

  // Abre la pantalla de Programación por bloques.
  void _irAProgramacion() {
    AppNav.cambiarA(context, const ProgrammingScreen());
  }


  // CABECERA

  // Construye la cabecera de la pantalla de Monitoreo.
  Widget _construirCabecera(BuildContext context) {

    final size = MediaQuery.of(context).size;

    final alto =
    (size.height * 0.105).clamp(65.0, 110.0).toDouble();

    final iconSize =
    (alto * 0.48).clamp(28.0, 52.0).toDouble();

    final margen =
    (size.width * 0.015).clamp(12.0, 30.0).toDouble();

    return Container(

      height: alto,

      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: Colors.black,
            width: 1.5,
          ),
        ),
      ),

      child: Row(

        children: [

          // VOLVER A INICIO

          SizedBox(

            width: (size.width * 0.055)
                .clamp(65.0, 120.0)
                .toDouble(),

            child: IconButton(

              iconSize: iconSize,

              padding: EdgeInsets.only(left: margen),

              icon: const Icon(
                Icons.arrow_back,
                color: Colors.black,
              ),

              tooltip: 'Volver a inicio',

              onPressed: () {
                AppNav.irAInicio(context);
              },
            ),
          ),

          // DISEÑO Y CONEXIONES

          IconButton(

            iconSize: iconSize,

            icon: const Icon(
              Icons.touch_app_outlined,
              color: Colors.black,
            ),

            tooltip: 'Diseño y conexiones',

            onPressed: _irADiseno,
          ),

          // PROGRAMACIÓN POR BLOQUES

          IconButton(

            iconSize: iconSize,

            icon: const Icon(
              Icons.code,
              color: Colors.black,
            ),

            tooltip: 'Programación por bloques',

            onPressed: _irAProgramacion,
          ),

          // TÍTULO

          Expanded(

            child: Center(

              child: Text(

                'Monitoreo Síncrono',

                textAlign: TextAlign.center,

                style: TextStyle(
                  fontSize: (alto * 0.30)
                      .clamp(18.0, 32.0)
                      .toDouble(),
                  fontWeight: FontWeight.w500,
                  color: Colors.black,
                ),
              ),
            ),
          ),

          // ELIMINAR VARIABLES

          IconButton(

            iconSize: iconSize,

            icon: Icon(
              Icons.delete_outline,
              color:
              _modoEliminar ? Colors.blue : Colors.black,
            ),

            tooltip: 'Eliminar variables',

            onPressed: _alternarModoEliminar,
          ),

          // AÑADIR VARIABLES

          Padding(

            padding: EdgeInsets.only(right: margen),

            child: IconButton(

              iconSize: iconSize,

              icon: const Icon(
                Icons.add_circle_outline,
                color: Colors.black,
              ),

              tooltip: 'Añadir variables',

              onPressed: _anadirVariables,
            ),
          ),
        ],
      ),
    );
  }


  // TABLA

  static const int _flexVariable = 20;
  static const int _flexComponente = 50;
  static const int _flexEstado = 30;

  static const BorderSide _lineaTabla = BorderSide(
    color: Colors.black,
    width: 1.5,
  );

  // Construye la celda de encabezado de una columna de la tabla.
  Widget _celdaEncabezado(
      String texto,
      int flex,
      double f, {
        bool lineaDerecha = true,
      }) {

    return Expanded(

      flex: flex,

      child: Container(

        alignment: Alignment.center,

        padding: EdgeInsets.symmetric(vertical: f * 0.8),

        decoration: BoxDecoration(
          border: Border(
            right:
            lineaDerecha ? _lineaTabla : BorderSide.none,
          ),
        ),

        child: Text(
          texto,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: f * 1.15,
            color: Colors.black,
          ),
        ),
      ),
    );
  }

  // Selector ON / OFF de un Switch o Botón virtual.
  Widget _interruptor(
      VariableMonitoreo v,
      bool encendido,
      double f,
      ) {

    Widget lado(
        String texto,
        bool seleccionado,
        bool valorAlTocar,
        ) {

      return Expanded(

        child: InkWell(

          onTap: _modoEliminar
              ? null
              : () => _cambiarEntradaVirtual(
            v,
            valorAlTocar,
          ),

          child: Container(

            alignment: Alignment.center,

            color:
            seleccionado ? Colors.black : Colors.white,

            child: Text(
              texto,
              style: TextStyle(
                fontSize: f,
                color: seleccionado
                    ? Colors.white
                    : Colors.black,
              ),
            ),
          ),
        ),
      );
    }

    return Container(

      width: f * 9,
      height: f * 2.2,

      decoration: BoxDecoration(
        border: Border.all(
          color: Colors.black,
          width: 1.5,
        ),
      ),

      child: Row(
        children: [
          lado('ON', encendido, true),
          lado('OFF', !encendido, false),
        ],
      ),
    );
  }

  // CIRCULITO DEL LED

  // Indica si la variable es un LED.
  bool _esLed(VariableMonitoreo v) {
    return !v.sinComponente && v.componente!.component.id == 'led';
  }

  // Indica si el LED de la variable está encendido.
  bool _ledEncendido(VariableMonitoreo v) {

    if (v.esVirtual) {
      return _estadoSalidaVirtual(v);
    }

    final valor = _valorFisico(v.asignacion!);

    return valor != null && valor >= 0.5;
  }

  // Construye el círculo que representa un LED en la tabla.
  Widget _circuloLed(VariableMonitoreo v, double f) {

    final encendido = _ledEncendido(v);

    final color = v.componente!.colorLed;

    final tamano = f * 1.5;

    return Container(
      width: tamano,
      height: tamano,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: encendido ? color : Colors.grey.shade300,
        border: Border.all(
          color: Colors.black,
          width: 1.5,
        ),
        boxShadow: encendido
            ? [
          BoxShadow(
            color: color.withValues(alpha: 0.8),
            blurRadius: tamano * 0.6,
            spreadRadius: tamano * 0.1,
          ),
        ]
            : null,
      ),
    );
  }

  // Construye el contenido de la columna Estado de una fila.
  Widget _contenidoEstado(
      VariableMonitoreo v,
      double f,
      ) {

    // SWITCH / BOTÓN VIRTUAL
    if (v.esEntradaVirtual) {

      return _interruptor(
        v,
        ejecutor.entradasVirtuales[v.clave] ?? false,
        f,
      );
    }

    String texto;

    if (v.esVirtual) {

      // LED VIRTUAL
      texto = _estadoSalidaVirtual(v) ? 'ON' : 'OFF';

    } else {

      // VARIABLE FÍSICA
      final valor = _valorFisico(v.asignacion!);

      if (valor == null) {

        texto = '--';

      } else if (v.esAnalogica) {

        // Sensor de presión: se muestra la presión en bares.
        if (!v.sinComponente &&
            v.componente!.component.id == kIdSensorPresion) {

          texto = '${v.componente!.presionDe(valor).toStringAsFixed(2)} bar';

        } else {

          texto = _formatearNumero(valor);
        }

      } else {

        texto = valor >= 0.5 ? 'ON' : 'OFF';
      }
    }

    return Text(
      texto,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: f * 1.15,
        color: Colors.black,
      ),
    );
  }

  // Construye una fila de la tabla de Monitoreo.
  Widget _construirFila(
      VariableMonitoreo v,
      double f,
      ) {

    return InkWell(

      onTap: _modoEliminar
          ? () => _quitarVariable(v)
          : null,

      child: Container(

        constraints: BoxConstraints(
          minHeight: f * 3.8,
        ),

        color: _modoEliminar
            ? Colors.red.shade50
            : Colors.transparent,

        child: Row(

          crossAxisAlignment: CrossAxisAlignment.center,

          children: [

            // VARIABLE
            Expanded(

              flex: _flexVariable,

              child: Padding(

                padding: EdgeInsets.symmetric(
                  vertical: f * 0.5,
                  horizontal: f * 0.3,
                ),

                child: Text(
                  v.textoVariable,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: f * 1.15,
                    color: Colors.black,
                  ),
                ),
              ),
            ),

            // COMPONENTE
            Expanded(

              flex: _flexComponente,

              child: Padding(

                padding: EdgeInsets.symmetric(
                  vertical: f * 0.5,
                  horizontal: f * 1.5,
                ),

                child: Row(
                  children: [

                    // Circulito del LED: se enciende con su color.
                    if (_esLed(v)) ...[
                      _circuloLed(v, f),
                      SizedBox(width: f * 0.6),
                    ],

                    Flexible(
                      child: Text(
                        v.textoComponente,
                        style: TextStyle(
                          fontSize: f * 1.15,
                          color: Colors.black,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // ESTADO
            Expanded(

              flex: _flexEstado,

              child: Center(
                child: _contenidoEstado(v, f),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Construye la tabla completa de Monitoreo.
  Widget _construirTabla(
      BuildContext context,
      double f,
      ) {

    final filas = _filasMonitoreadas();

    return Column(

      children: [

        // ENCABEZADO

        Container(

          decoration: const BoxDecoration(
            border: Border(bottom: _lineaTabla),
          ),

          child: IntrinsicHeight(

            child: Row(

              crossAxisAlignment:
              CrossAxisAlignment.stretch,

              children: [

                _celdaEncabezado(
                    'Variables', _flexVariable, f),

                _celdaEncabezado(
                    'Componente Conectado',
                    _flexComponente,
                    f),

                _celdaEncabezado(
                  'Estado',
                  _flexEstado,
                  f,
                  lineaDerecha: false,
                ),
              ],
            ),
          ),
        ),

        // FILAS

        Expanded(

          child: Stack(

            children: [

              // Líneas verticales continuas de la tabla.
              Positioned.fill(

                child: Row(

                  children: [

                    Expanded(
                      flex: _flexVariable,
                      child: Container(
                        decoration: const BoxDecoration(
                          border: Border(right: _lineaTabla),
                        ),
                      ),
                    ),

                    Expanded(
                      flex: _flexComponente,
                      child: Container(
                        decoration: const BoxDecoration(
                          border: Border(right: _lineaTabla),
                        ),
                      ),
                    ),

                    const Expanded(
                      flex: _flexEstado,
                      child: SizedBox.shrink(),
                    ),
                  ],
                ),
              ),

              // Lista de variables.
              ListView.builder(

                itemCount: filas.length,

                itemBuilder: (context, index) {

                  return _construirFila(filas[index], f);
                },
              ),

              // Mensaje cuando la lista está vacía (dentro de la columna
              // "Componente conectado"; desaparece al añadir la primera
              // variable).
              if (filas.isEmpty)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Expanded(
                          flex: _flexVariable,
                          child: SizedBox.shrink(),
                        ),
                        Expanded(
                          flex: _flexComponente,
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              vertical: f * 0.9,
                              horizontal: f * 1.5,
                            ),
                            child: Text(
                              'No hay variables en la lista. '
                                  'Toque + para añadir variables '
                                  'a monitorear.',
                              textAlign: TextAlign.left,
                              style: TextStyle(
                                fontSize: f * 1.1,
                                color: Colors.grey,
                              ),
                            ),
                          ),
                        ),
                        const Expanded(
                          flex: _flexEstado,
                          child: SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }


  // INTERFAZ PRINCIPAL

  @override
  // Construye la pantalla completa de Monitoreo.
  Widget build(BuildContext context) {

    final size = MediaQuery.of(context).size;

    // Tamaño base del texto, proporcional a la pantalla.
    final f =
    (size.width * 0.0155).clamp(14.0, 26.0).toDouble();

    return Scaffold(

      backgroundColor: Colors.white,

      body: SafeArea(

        child: Column(

          children: [

            // CABECERA

            _construirCabecera(context),

            // TABLA DE VARIABLES

            Expanded(
              child: _construirTabla(context, f),
            ),

            // ESTADO DE LA CONEXIÓN

            Container(

              width: double.infinity,

              padding: EdgeInsets.symmetric(
                vertical: f * 0.9,
              ),

              decoration: const BoxDecoration(
                border: Border(top: _lineaTabla),
              ),

              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    bluetooth.conectado
                        ? (ejecutor.corriendo
                        ? 'Estado: En línea · Sistema en marcha'
                        : 'Estado: En línea')
                        : 'Estado: Fuera de línea',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: f * 1.2,
                      color: Colors.black,
                    ),
                  ),
                  SizedBox(width: f * 0.6),
                  PuntoEstado(
                    conectado: bluetooth.conectado,
                    tamano: f * 1.0,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}


// PANTALLAS SECUNDARIAS VACÍAS

// Pantalla vacía que se usa como marcador de las secciones que todavía no están hechas.
class EmptyScreen extends StatelessWidget {

  final String title;

  const EmptyScreen({
    super.key,
    required this.title,
  });

  @override
  // Construye la pantalla vacía.
  Widget build(BuildContext context) {

    return Scaffold(
      backgroundColor: Colors.white,

      body: SafeArea(
        child: Column(
          children: [

            // CABECERA

            AppHeader(
              title: title,
              onBack: () {
                Navigator.pop(context);
              },
            ),

            // CONTENIDO VACÍO


            Expanded(
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(35),
                  child: Column(
                    children: [
                      const Text(
                        '',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


// AJUSTES DE LA APP (nombre de usuario y volumen)
//
// Se guardan en el dispositivo para que se conserven al cerrar
// y volver a abrir la app.

// Guarda los ajustes de la app (nombre de usuario y volumen) en el dispositivo. ChangeNotifier avisa a la interfaz cuando algo cambia.
class AjustesApp extends ChangeNotifier {

  AjustesApp._();

  static final AjustesApp instance = AjustesApp._();

  static const String _claveNombre = 'ajustes_nombre_usuario';
  static const String _claveVolumen = 'ajustes_volumen';

  static const String nombrePorDefecto = 'Usuario';

  static const int largoMaximoNombre = 20;

  String nombreUsuario = nombrePorDefecto;

  // Volumen del sonido de la app (Buzzer):
  // 0.0 = silencio, 1.0 = máximo.
  double volumen = 0.7;

  // Se llama una sola vez al iniciar la app.
  Future<void> cargar() async {

    try {

      final prefs = await SharedPreferences.getInstance();

      final nombre = prefs.getString(_claveNombre);

      if (nombre != null && nombre.trim().isNotEmpty) {
        nombreUsuario = nombre.trim();
      }

      final guardado = prefs.getDouble(_claveVolumen);

      if (guardado != null) {
        volumen = guardado.clamp(0.0, 1.0).toDouble();
      }

    } catch (e) {

      print('ERROR AL CARGAR AJUSTES: $e');
    }

    notifyListeners();
  }

  // Cambia el nombre de usuario y lo guarda.
  Future<void> cambiarNombre(String nuevo) async {

    var limpio = nuevo.trim();

    if (limpio.isEmpty) {
      return;
    }

    if (limpio.length > largoMaximoNombre) {
      limpio = limpio.substring(0, largoMaximoNombre);
    }

    nombreUsuario = limpio;

    notifyListeners();

    try {

      final prefs = await SharedPreferences.getInstance();

      await prefs.setString(_claveNombre, limpio);

    } catch (e) {

      print('ERROR AL GUARDAR EL NOMBRE: $e');
    }
  }

  // Cambia el volumen mientras se arrastra la barra.
  void establecerVolumen(double valor) {

    final nuevo = valor.clamp(0.0, 1.0).toDouble();

    if (nuevo == volumen) {
      return;
    }

    volumen = nuevo;

    notifyListeners();
  }

  // Guarda el volumen (al soltar la barra).
  Future<void> guardarVolumen() async {

    try {

      final prefs = await SharedPreferences.getInstance();

      await prefs.setDouble(_claveVolumen, volumen);

    } catch (e) {

      print('ERROR AL GUARDAR EL VOLUMEN: $e');
    }
  }
}


// SONIDO DEL BUZZER
//
// Los sonidos se generan dentro de la app (no hacen falta
// archivos de audio). Mientras un Buzzer colocado en Diseño y
// Conexiones esté en ON, suena su sonido; al pasar a OFF se
// detiene. El volumen es el de la pantalla de Ajustes.

// Describe un sonido disponible para el Buzzer (identificador y nombre).
class SonidoBuzzer {

  final String nombre;

  const SonidoBuzzer(this.nombre);
}

// Administra los sonidos de los Buzzer: los reproduce mientras el componente está en ON.
class BuzzerManager {

  BuzzerManager._();

  static final BuzzerManager instance = BuzzerManager._();

  // Si es false, un Buzzer cuya entrada está asignada a un puerto
  // de un módulo (buzzer físico) NO suena en la tablet; solo suena
  // el Buzzer virtual. Ponerlo en true para que suenen los dos.
  static const bool suenaTambienSiEsFisico = false;

  static const String sonidoPorDefecto = 'pitido';

  // Sonidos disponibles (id -> nombre que se muestra).
  static const Map<String, SonidoBuzzer> sonidos = {
    'pitido': SonidoBuzzer('Pitido continuo'),
    'agudo': SonidoBuzzer('Tono agudo'),
    'grave': SonidoBuzzer('Tono grave'),
    'intermitente': SonidoBuzzer('Pitido intermitente'),
    'alarma': SonidoBuzzer('Alarma (dos tonos)'),
    'sirena': SonidoBuzzer('Sirena'),
  };

  // 24 000 muestras por segundo: los tonos de abajo dan un número
  // exacto de ciclos y se repiten sin cortes.
  static const int _frecuenciaMuestreo = 24000;

  AudioPlayer? _player;

  Timer? _timer;

  bool _inicializado = false;

  bool _ocupado = false;

  // Sonido que está sonando ahora (null = silencio).
  String? _sonidoActual;

  // Vista previa temporal (botón "Probar sonido").
  String? _sonidoPrueba;

  DateTime _pruebaHasta =
  DateTime.fromMillisecondsSinceEpoch(0);

  final Map<String, Uint8List> _cacheWav = {};

  // Se llama una sola vez al iniciar la app.
  void inicializar() {

    if (_inicializado) {
      return;
    }

    _inicializado = true;

    AjustesApp.instance.addListener(_aplicarVolumen);

    _timer = Timer.periodic(
      const Duration(milliseconds: 150),
          (_) => _revisar(),
    );
  }

  // ¿Debe sonar este Buzzer?
  bool _debeSonar(PlacedComponent comp) {

    if (!suenaTambienSiEsFisico &&
        comp.asignaciones.isNotEmpty) {
      return false;
    }

    return comp.activo;
  }

  // Suena un sonido unos instantes (para probarlo).
  void probar(String id, {int milisegundos = 1200}) {

    _sonidoPrueba = id;

    _pruebaHasta = DateTime.now().add(
      Duration(milliseconds: milisegundos),
    );

    _revisar();
  }

  // Decide qué debe sonar según el estado de los Buzzer.
  void _revisar() {

    String? deseado;

    try {

      for (final comp
      in _DesignScreenState._componentesPersistentes) {

        if (comp.component.id != 'buzzer') {
          continue;
        }

        if (_debeSonar(comp)) {

          deseado = sonidos.containsKey(comp.sonido)
              ? comp.sonido
              : sonidoPorDefecto;

          break;
        }
      }

    } catch (e) {

      print('ERROR BUZZER: $e');
    }

    if (deseado == null &&
        DateTime.now().isBefore(_pruebaHasta)) {

      deseado = _sonidoPrueba;
    }

    unawaited(_aplicar(deseado));
  }

  // Reproduce el sonido indicado (o lo detiene si es null).
  Future<void> _aplicar(String? id) async {

    if (_ocupado || id == _sonidoActual) {
      return;
    }

    _ocupado = true;

    try {

      final player = _player ??= AudioPlayer();

      if (id == null) {

        await player.stop();

      } else {

        await player.setReleaseMode(ReleaseMode.loop);

        await player.setVolume(AjustesApp.instance.volumen);

        await player.play(
          BytesSource(
            _wavDe(id),
            mimeType: 'audio/wav',
          ),
        );
      }

    } catch (e) {

      print('ERROR AL REPRODUCIR EL BUZZER: $e');

    } finally {

      _sonidoActual = id;

      _ocupado = false;
    }
  }

  // Aplica el volumen actual al reproductor.
  void _aplicarVolumen() {

    final player = _player;

    if (player == null) {
      return;
    }

    player
        .setVolume(AjustesApp.instance.volumen)
        .catchError((Object e) {
      print('ERROR AL CAMBIAR EL VOLUMEN: $e');
    });
  }

  // GENERACIÓN DE LOS SONIDOS (WAV de 16 bits, mono)

  // Devuelve el sonido en formato WAV (lo genera solo la primera vez).
  Uint8List _wavDe(String id) {

    return _cacheWav.putIfAbsent(
      id,
          () => _generarWav(id),
    );
  }

  // Genera las muestras del sonido del Buzzer según su identificador.
  Uint8List _generarWav(String id) {

    final muestras = <int>[];

    const double amplitud = 0.5;

    // Onda cuadrada (suena como un zumbador).
    void tono(
        double frecuencia,
        double segundos, {
          bool suavizar = false,
        }) {

      final n = (segundos * _frecuenciaMuestreo).round();

      final rampa = (0.005 * _frecuenciaMuestreo).round();

      for (int i = 0; i < n; i++) {

        final fase =
            (i * frecuencia / _frecuenciaMuestreo) % 1.0;

        double v = fase < 0.5 ? 1.0 : -1.0;

        // Entrada y salida suaves para evitar chasquidos.
        if (suavizar) {

          if (i < rampa) {
            v *= i / rampa;
          }

          if (n - 1 - i < rampa) {
            v *= (n - 1 - i) / rampa;
          }
        }

        muestras.add((v * amplitud * 32767).round());
      }
    }

    void silencio(double segundos) {

      final n = (segundos * _frecuenciaMuestreo).round();

      for (int i = 0; i < n; i++) {
        muestras.add(0);
      }
    }

    // Sirena: el tono sube y baja entre 600 Hz y 1300 Hz.
    void sirena() {

      const double duracion = 1.6;

      final n = (duracion * _frecuenciaMuestreo).round();

      double fase = 0.0;

      for (int i = 0; i < n; i++) {

        final x = i / n;

        final triangulo = x < 0.5 ? x * 2 : (1 - x) * 2;

        final frecuencia = 600 + 700 * triangulo;

        fase += frecuencia / _frecuenciaMuestreo;

        fase -= fase.floorToDouble();

        final v = fase < 0.5 ? 1.0 : -1.0;

        muestras.add((v * amplitud * 32767).round());
      }
    }

    switch (id) {

      case 'agudo':
        tono(2000, 0.5);
        break;

      case 'grave':
        tono(400, 0.5);
        break;

      case 'intermitente':
        tono(1000, 0.2, suavizar: true);
        silencio(0.2);
        break;

      case 'alarma':
        tono(800, 0.25);
        tono(1200, 0.25);
        break;

      case 'sirena':
        sirena();
        break;

      default:
        tono(1000, 0.5);
        break;
    }

    return _empaquetarWav(muestras);
  }

  // Convierte las muestras en un archivo WAV listo para reproducirse.
  Uint8List _empaquetarWav(List<int> muestras) {

    final bytesDatos = muestras.length * 2;

    final datos = ByteData(44 + bytesDatos);

    void texto(int posicion, String valor) {

      for (int i = 0; i < valor.length; i++) {
        datos.setUint8(posicion + i, valor.codeUnitAt(i));
      }
    }

    texto(0, 'RIFF');
    datos.setUint32(4, 36 + bytesDatos, Endian.little);
    texto(8, 'WAVE');
    texto(12, 'fmt ');
    datos.setUint32(16, 16, Endian.little);
    datos.setUint16(20, 1, Endian.little);
    datos.setUint16(22, 1, Endian.little);
    datos.setUint32(24, _frecuenciaMuestreo, Endian.little);
    datos.setUint32(28, _frecuenciaMuestreo * 2, Endian.little);
    datos.setUint16(32, 2, Endian.little);
    datos.setUint16(34, 16, Endian.little);
    texto(36, 'data');
    datos.setUint32(40, bytesDatos, Endian.little);

    for (int i = 0; i < muestras.length; i++) {
      datos.setInt16(44 + i * 2, muestras[i], Endian.little);
    }

    return datos.buffer.asUint8List();
  }
}


// PANTALLA DE AJUSTES

// Pantalla de Ajustes: nombre de usuario, volumen y guía de uso.
class AjustesScreen extends StatefulWidget {

  const AjustesScreen({
    super.key,
  });

  @override
  State<AjustesScreen> createState() =>
      _AjustesScreenState();
}

// Estado de la pantalla de Ajustes.
class _AjustesScreenState extends State<AjustesScreen> {

  final AjustesApp ajustes = AjustesApp.instance;

  @override
  // Se ejecuta al abrir la pantalla: se suscribe a los cambios de los ajustes.
  void initState() {

    super.initState();

    ajustes.addListener(_actualizarPantalla);
  }

  // Redibuja la pantalla cuando cambian los ajustes.
  void _actualizarPantalla() {

    if (mounted) {
      setState(() {});
    }
  }

  @override
  // Se ejecuta al cerrar la pantalla: deja de escuchar los cambios.
  void dispose() {

    ajustes.removeListener(_actualizarPantalla);

    super.dispose();
  }

  // CAMBIAR NOMBRE

  // Muestra el cuadro para cambiar el nombre de usuario.
  Future<void> _cambiarNombre() async {

    final nuevo = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return _DialogoNombre(
          nombreActual: ajustes.nombreUsuario,
        );
      },
    );

    if (nuevo == null || !mounted) {
      return;
    }

    await ajustes.cambiarNombre(nuevo);

    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(
            'Nombre cambiado a ${ajustes.nombreUsuario}.',
          ),
        ),
      );
  }

  // ABRIR GUÍA

  // Abre la pantalla de la guía de uso.
  void _abrirGuia() {

    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) => const GuiaScreen(),
      ),
    );
  }

  // Botón de bordes redondeados (como en el diseño).
  Widget _botonRedondeado(
      String texto,
      double fuente,
      VoidCallback onPressed) {

    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.black,
        side: const BorderSide(
          color: Colors.black,
          width: 2,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
        ),
        padding: EdgeInsets.zero,
      ),
      child: Text(
        texto,
        style: TextStyle(
          fontSize: fuente,
          color: Colors.black,
        ),
      ),
    );
  }

  // INTERFAZ

  @override
  // Construye la pantalla de Ajustes.
  Widget build(BuildContext context) {

    final size = MediaQuery.of(context).size;

    final alto = size.height;
    final ancho = size.width;

    final fuenteTexto = (alto * 0.050).clamp(20.0, 34.0);

    final fuenteBoton = (alto * 0.040).clamp(16.0, 26.0);

    final margenH = (ancho * 0.045).clamp(24.0, 90.0);

    final margenV = (alto * 0.045).clamp(14.0, 48.0);

    final botonAlto = (alto * 0.090).clamp(42.0, 70.0);

    final anchoCambiar = (ancho * 0.12).clamp(120.0, 220.0);

    final anchoGuia = (ancho * 0.30).clamp(220.0, 520.0);

    final estiloTexto = TextStyle(
      fontSize: fuenteTexto,
      color: Colors.black,
    );

    return Scaffold(

      backgroundColor: Colors.white,

      body: SafeArea(

        child: Column(

          children: [

            // CABECERA

            AppHeader(
              title: 'Ajustes / Configuración / Ayuda',
              onBack: () {
                Navigator.pop(context);
              },
            ),

            // CONTENIDO

            Expanded(

              child: Padding(

                padding: EdgeInsets.fromLTRB(
                  margenH,
                  margenV,
                  margenH,
                  margenV,
                ),

                child: Column(

                  crossAxisAlignment:
                  CrossAxisAlignment.start,

                  children: [

                    // NOMBRE + BOTÓN CAMBIAR

                    Row(

                      children: [

                        Expanded(
                          child: Text(
                            'Nombre: ${ajustes.nombreUsuario}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: estiloTexto,
                          ),
                        ),

                        SizedBox(
                          width: anchoCambiar,
                          height: botonAlto * 0.85,
                          child: _botonRedondeado(
                            'Cambiar',
                            fuenteBoton,
                            _cambiarNombre,
                          ),
                        ),
                      ],
                    ),

                    SizedBox(height: margenV),

                    // VOLUMEN (izquierda) + GUÍA (derecha)

                    Expanded(

                      child: Row(

                        crossAxisAlignment:
                        CrossAxisAlignment.stretch,

                        children: [

                          // AJUSTAR VOLUMEN

                          Expanded(

                            child: Column(

                              crossAxisAlignment:
                              CrossAxisAlignment.start,

                              children: [

                                Text(
                                  'Ajustar volumen',
                                  style: estiloTexto,
                                ),

                                SizedBox(height: margenV * 0.6),

                                const Expanded(
                                  child: Align(
                                    alignment:
                                    Alignment.centerLeft,
                                    child: _ControlVolumen(),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // ABRIR GUÍA DE USO

                          Expanded(

                            child: Align(

                              alignment: Alignment.bottomRight,

                              child: SizedBox(

                                width: anchoGuia,

                                child: Column(

                                  mainAxisSize:
                                  MainAxisSize.min,

                                  children: [

                                    Text(
                                      'Abrir guía de uso de la app',
                                      textAlign:
                                      TextAlign.center,
                                      style: estiloTexto,
                                    ),

                                    SizedBox(
                                      height: margenV * 0.6,
                                    ),

                                    SizedBox(
                                      width: double.infinity,
                                      height: botonAlto,
                                      child: _botonRedondeado(
                                        'Guía',
                                        fuenteBoton,
                                        _abrirGuia,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


// DIÁLOGO PARA CAMBIAR EL NOMBRE

// DIÁLOGO PARA RENOMBRAR UN PUERTO (2 a 12 caracteres)

// Cuadro de diálogo para cambiar el nombre de un puerto.
class _DialogoNombrePuerto extends StatefulWidget {

  final int modulo;
  final int puerto;

  const _DialogoNombrePuerto({
    required this.modulo,
    required this.puerto,
  });

  @override
  State<_DialogoNombrePuerto> createState() =>
      _DialogoNombrePuertoState();
}

// Estado del cuadro de nombre de puerto.
class _DialogoNombrePuertoState extends State<_DialogoNombrePuerto> {

  late final TextEditingController _controlador;

  String? _error;

  bool get _tieneNombre => PuertosConfig.instance.tieneNombre(
    widget.modulo,
    widget.puerto,
  );

  @override
  // Se ejecuta al abrir el cuadro: carga el nombre actual en el campo de texto.
  void initState() {

    super.initState();

    _controlador = TextEditingController(
      text: _tieneNombre
          ? PuertosConfig.instance.nombreDe(
        widget.modulo,
        widget.puerto,
      )
          : '',
    );
  }

  @override
  // Se ejecuta al cerrar el cuadro: libera el controlador del campo de texto.
  void dispose() {

    _controlador.dispose();

    super.dispose();
  }

  // Guarda el nombre escrito y cierra el cuadro.
  void _guardar() {

    final error = PuertosConfig.validarNombre(_controlador.text);

    if (error != null) {

      setState(() {
        _error = error;
      });

      return;
    }

    unawaited(
      PuertosConfig.instance.renombrar(
        widget.modulo,
        widget.puerto,
        _controlador.text,
      ),
    );

    Navigator.pop(context);
  }

  // Devuelve el nombre del puerto al valor predeterminado.
  void _predeterminado() {

    unawaited(
      PuertosConfig.instance.renombrar(
        widget.modulo,
        widget.puerto,
        null,
      ),
    );

    Navigator.pop(context);
  }

  @override
  // Construye el cuadro de nombre de puerto.
  Widget build(BuildContext context) {

    return AlertDialog(

      title: Text(
        'Renombrar Puerto ${widget.puerto} '
            '(Módulo ${widget.modulo})',
      ),

      content: SizedBox(

        width: 360,

        child: TextField(

          controller: _controlador,

          autofocus: true,

          maxLength: PuertosConfig.nombreMaximo,

          textInputAction: TextInputAction.done,

          onSubmitted: (_) => _guardar(),

          onChanged: (_) {
            if (_error != null) {
              setState(() {
                _error = null;
              });
            }
          },

          decoration: InputDecoration(
            labelText:
            'Nombre (${PuertosConfig.nombreMinimo} a '
                '${PuertosConfig.nombreMaximo} caracteres)',
            errorText: _error,
            border: const OutlineInputBorder(),
          ),
        ),
      ),

      actions: [

        if (_tieneNombre)
          TextButton(
            onPressed: _predeterminado,
            child: const Text('Predeterminado'),
          ),

        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),

        TextButton(
          onPressed: _guardar,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}


// Cuadro de diálogo para cambiar el nombre de usuario.
class _DialogoNombre extends StatefulWidget {

  final String nombreActual;

  const _DialogoNombre({
    required this.nombreActual,
  });

  @override
  State<_DialogoNombre> createState() =>
      _DialogoNombreState();
}

// Estado del cuadro de nombre de usuario.
class _DialogoNombreState extends State<_DialogoNombre> {

  late final TextEditingController _controlador;

  @override
  // Se ejecuta al abrir el cuadro: carga el nombre actual en el campo de texto.
  void initState() {

    super.initState();

    _controlador = TextEditingController(
      text: widget.nombreActual,
    );

    _controlador.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controlador.text.length,
    );
  }

  @override
  // Se ejecuta al cerrar el cuadro: libera el controlador del campo de texto.
  void dispose() {

    _controlador.dispose();

    super.dispose();
  }

  // Guarda el nombre escrito y cierra el cuadro.
  void _guardar() {

    final texto = _controlador.text.trim();

    if (texto.isEmpty) {
      return;
    }

    Navigator.pop(context, texto);
  }

  @override
  // Construye el cuadro de nombre de usuario.
  Widget build(BuildContext context) {

    return AlertDialog(

      scrollable: true,

      title: const Text('Cambiar nombre'),

      content: SizedBox(

        width: 380,

        child: TextField(
          controller: _controlador,
          autofocus: true,
          maxLength: AjustesApp.largoMaximoNombre,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Nombre del usuario',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (_) => _guardar(),
        ),
      ),

      actions: [

        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),

        TextButton(
          onPressed: _guardar,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}


// BARRA VERTICAL DE VOLUMEN (con las barras indicadoras)

// Control deslizable vertical para ajustar el volumen.
class _ControlVolumen extends StatelessWidget {

  const _ControlVolumen();

  static const double _anchoControl = 90;
  static const double _anchoPista = 30;
  static const double _altoManija = 28;

  // Largo de cada barra indicadora (de arriba hacia abajo).
  static const List<double> _largosBarras = [
    104, 92, 80, 70, 60, 50, 42, 34,
  ];

  // Calcula el volumen según el punto de la barra donde se tocó.
  void _fijarDesdeToque(double dy, double alto) {

    final recorrido = alto - _altoManija;

    if (recorrido <= 0) {
      return;
    }

    final valor = 1.0 - ((dy - _altoManija / 2) / recorrido);

    AjustesApp.instance.establecerVolumen(valor);
  }

  // Al soltar: se guarda y se hace sonar un pitido corto para
  // que se escuche el nivel elegido.
  void _terminar() {

    AjustesApp.instance.guardarVolumen();

    BuzzerManager.instance.probar(
      'pitido',
      milisegundos: 350,
    );
  }

  @override
  // Construye la barra de volumen.
  Widget build(BuildContext context) {

    return LayoutBuilder(
      builder: (context, constraints) {

        final disponible = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 300.0;

        final alto = disponible < 320.0 ? disponible : 320.0;

        return AnimatedBuilder(
          animation: AjustesApp.instance,
          builder: (context, _) {

            final volumen = AjustesApp.instance.volumen;

            final recorrido = alto - _altoManija;

            final arriba = (1.0 - volumen) * recorrido;

            // Barras encendidas (se llenan desde abajo).
            final encendidas =
            (volumen * _largosBarras.length).ceil();

            return SizedBox(

              height: alto,

              child: Row(

                mainAxisSize: MainAxisSize.min,

                crossAxisAlignment: CrossAxisAlignment.stretch,

                children: [

                  // BARRA DESLIZANTE

                  GestureDetector(

                    behavior: HitTestBehavior.opaque,

                    onTapDown: (d) => _fijarDesdeToque(
                      d.localPosition.dy,
                      alto,
                    ),

                    onTapUp: (_) => _terminar(),

                    onVerticalDragStart: (d) => _fijarDesdeToque(
                      d.localPosition.dy,
                      alto,
                    ),

                    onVerticalDragUpdate: (d) => _fijarDesdeToque(
                      d.localPosition.dy,
                      alto,
                    ),

                    onVerticalDragEnd: (_) => _terminar(),

                    child: SizedBox(

                      width: _anchoControl,

                      child: Stack(

                        children: [

                          // Pista
                          Positioned(
                            left: (_anchoControl - _anchoPista) / 2,
                            width: _anchoPista,
                            top: 0,
                            bottom: 0,
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.black,
                                borderRadius: BorderRadius.circular(
                                  _anchoPista / 2,
                                ),
                              ),
                            ),
                          ),

                          // Manija
                          Positioned(
                            left: 0,
                            width: _anchoControl,
                            top: arriba,
                            height: _altoManija,
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.black,
                                borderRadius: BorderRadius.circular(
                                  _altoManija / 2,
                                ),
                                border: Border.all(
                                  color: Colors.white,
                                  width: 3,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(width: 18),

                  // BARRAS INDICADORAS

                  Column(

                    mainAxisAlignment:
                    MainAxisAlignment.spaceBetween,

                    crossAxisAlignment:
                    CrossAxisAlignment.start,

                    children: [

                      for (int i = 0; i < _largosBarras.length; i++)
                        Container(
                          width: _largosBarras[i],
                          height: 16,
                          decoration: BoxDecoration(
                            color: (_largosBarras.length - 1 - i) <
                                encendidas
                                ? Colors.black
                                : Colors.grey.shade400,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}


// GUÍA DE USO DE LA APP

// Una sección de la guía de uso (título y contenido).
class _SeccionGuia {

  final IconData icono;
  final String titulo;
  final List<String> parrafos;

  const _SeccionGuia(
      this.icono,
      this.titulo,
      this.parrafos,
      );
}

// Esta Sección de "Ajustes" es la Guía donde explica lo que hace cada pantalla
// No hay imágenes o animaciones solo instrucciones en texto

// Pantalla con la guía de uso de la aplicación.
class GuiaScreen extends StatelessWidget {

  const GuiaScreen({
    super.key,
  });

  static const List<_SeccionGuia> _secciones = [

    _SeccionGuia(
      Icons.home_outlined,
      'Pantalla de inicio',
      [
        'Desde aquí se accede a todas las secciones: Bluetooth, '
            'Prueba de pines, Escanear QR, Diseño y conexiones, '
            'Programación por bloques y Monitoreo síncrono.',
        'El botón de la esquina superior izquierda cierra la app '
            'y el engranaje de la derecha abre los Ajustes.',
        'Los cambios que haga (componentes y cables de Diseño y '
            'conexiones, bloques de Programación, variables de '
            'Monitoreo, calibraciones, nombres y puertos '
            'deshabilitados) se guardan solos y siguen ahí al cerrar '
            'y volver a abrir la app.',
        'El botón a la izquierda del engranaje borra todos esos '
            'cambios y deja todo en cero (pide confirmación).',
      ],
    ),

    _SeccionGuia(
      Icons.bluetooth,
      'Bluetooth',
      [
        'Conecta la tablet o el teléfono con el ESP32.',
        '1) Pulse Buscar. 2) Cuando aparezca el ESP32 '
            '(MODULO-PATO, en negrita) pulse Conectar.',
        'El círculo junto a "Estado" es verde cuando hay '
            'conexión, naranja mientras se intenta reconectar y '
            'rojo cuando no hay conexión.',
        'Si la conexión se corta de forma inesperada, la app '
            'intenta reconectar sola durante unos 5 segundos. Si '
            'no lo logra, queda desconectada y el ESP32 queda libre '
            'para que otro dispositivo se conecte.',
        'Desconectar cierra la conexión manualmente.',
      ],
    ),

    _SeccionGuia(
      Icons.settings_input_component,
      'Prueba de pines',
      [
        'Elija un módulo (1 a 4) en la columna de la izquierda para '
            'ver sus puertos.',
        'Entrada digital (DI): muestra ON u OFF.',
        'Salida digital (DO): los botones ON y OFF encienden y '
            'apagan el puerto.',
        'Entrada analógica (AI): muestra el voltaje. El símbolo de '
            'advertencia junto a "Estado de los pines" indica que ese '
            'voltaje es referencial y no refleja el verdadero valor '
            'de un sensor.',
        'Con un módulo conectado seleccionado, el botón junto a '
            '"Pines" permite habilitar o deshabilitar sus puertos. '
            'Un puerto deshabilitado aparece como "Deshabilitado" '
            'y tampoco se puede usar en Diseño y conexiones ni en la '
            'programación por bloques. La elección se conserva al '
            'cerrar la app.',
        'El botón a la izquierda del anterior permite renombrar los '
            'puertos (de 2 a 12 caracteres), por ejemplo \"Inicio\" o '
            '\"A1\". Toque un puerto, escriba el nombre y pulse '
            'Guardar; \"Predeterminado\" vuelve a \"Puerto N\".',
      ],
    ),

    _SeccionGuia(
      Icons.qr_code_2,
      'Escanear QR',
      [
        'Apunte la cámara al código QR de un sensor o actuador.',
        'Si el QR corresponde a un componente de la app, se '
            'muestran su nombre, tipo, número de entradas y salidas '
            'y una breve descripción.',
        '"Link para más información" abre la página del fabricante '
            'cuando está disponible.',
      ],
    ),

    _SeccionGuia(
      Icons.touch_app_outlined,
      'Diseño y conexiones',
      [
        'Aquí se arma el sistema. Abra la lista de Componentes y '
            'arrastre al área de trabajo actuadores, sensores u '
            'otros componentes (Switch, Botón, LED y Buzzer).',
        'Toque un componente para ver su información. "Asignar" '
            'vincula un pin del componente con un puerto de un '
            'módulo conectado.',
        'Cable: active el botón, toque el componente de origen '
            '(salida DO), elija el puerto y toque el componente de '
            'destino (entrada DI). Con Cable activo, toque un cable '
            'para eliminarlo.',
        'Mover: active el botón, toque un componente y luego el '
            'lugar de destino.',
        'Eliminar: active el botón (el del basurero, junto a Cable y '
            'Mover) y toque un componente para eliminarlo.',
        'En los componentes de "Otros" el doble toque permite '
            'agregar puertos de entrada o salida.',
        'Buzzer: cuando está en ON suena. En su información puede '
            'elegir el sonido y probarlo.',
        'LED: en su información puede elegir el color con el que '
            'enciende.',
        'Sensor de presión: el botón Calibrar de su información '
            'permite ingresar de 4 a 8 pares de valores (voltaje de la '
            'app y presión del sensor). La app calcula los parámetros '
            'A y B de Presión = A × Voltaje + B y muestra el '
            'coeficiente de determinación R². Por defecto A = 1.5 y '
            'B = 0. Con \"Escoger\" puede escribir A y B directamente, '
            'sin calcular.',
        'Comenzar / Parar: pone en marcha o detiene el envío de '
            'órdenes al ESP32 (cables de esta pantalla y programa '
            'por bloques).',
      ],
    ),

    _SeccionGuia(
      Icons.code,
      'Programación por bloques',
      [
        'Cree la lógica uniendo bloques con cables. La pestaña I/Os '
            'tiene las entradas (DI, AI), salidas (DO), variables '
            'virtuales (V DI, V DO), variables temporales (VT DI, VT DO) '
            'y Set-Reset. La pestaña Lógicos tiene las compuertas '
            '(AND, OR, NOT, XOR, NAND, NOR).',
        'Set-Reset (2 entradas, 1 salida): SET pone la salida Q en ON '
            'y se mantiene así aunque SET vuelva a OFF; RESET la pone en '
            'OFF. Si llegan SET y RESET a la vez, domina RESET.',
        'Variables temporales (VT DI y VT DO, pestaña I/Os): son la '
            'memoria del programa. '
            'Toque un bloque VT DO o VT DI para elegir su variable '
            '(VT 1 a VT 16). El VT DO guarda el valor que recibe y el '
            'VT DI entrega el valor guardado, así puede llevar una señal '
            'de un lado del programa a otro sin dibujar el cable. '
            'El valor guardado llega a los VT DI en el ciclo siguiente '
            '(alrededor de 0.25 s). Al parar el sistema vuelven a OFF.',
        'Los bloques DI, DO y AI se asignan a un puerto de un módulo. '
            'Toque TON o TOF para configurar su tiempo entre 1 y 20 segundos. '
            'TON retrasa la activación y TOF retrasa la desactivación.',
        'Comparaciones (>= y <): conecte un bloque AI a su entrada y '
            'toque el bloque para configurar el valor de comparación. '
            'Si el AI está asignado al puerto del sensor de presión, '
            'se compara en bar (con su calibración); en los demás casos '
            'se compara el voltaje.',
        'Los cables hechos en Diseño y conexiones aparecen aquí '
            'como bloques unidos. Una misma conexión física no puede '
            'estar a la vez en Diseño y en la programación.',
        'El programa se ejecuta cuando el sistema está en marcha '
            '(botón Comenzar de Diseño y conexiones).',
      ],
    ),

    _SeccionGuia(
      Icons.monitor_heart_outlined,
      'Monitoreo síncrono',
      [
        'Muestra en tiempo real el estado de las variables que '
            'usted elija: puertos de los módulos y pines de los '
            'componentes.',
        'Use el botón de añadir para agregar variables y el de '
            'eliminar para quitarlas de la lista.',
        'Los Switch y Botones virtuales se pueden accionar desde '
            'aquí. El LED muestra un circulito que se enciende con su '
            'color y el Buzzer muestra su estado.',
        'Si asigna una entrada analógica al sensor de presión '
            '(Festo 572745), se muestra la presión en bares.',
        'Para que las órdenes lleguen al ESP32, el sistema debe '
            'estar en marcha (Comenzar en Diseño y conexiones).',
      ],
    ),

    _SeccionGuia(
      Icons.settings_outlined,
      'Ajustes',
      [
        'Cambiar: modifica el nombre que aparece en el saludo de '
            'la pantalla de inicio.',
        'Ajustar volumen: sube o baja el volumen del sonido del '
            'Buzzer. Al soltar la barra suena un pitido corto para '
            'que escuche el nivel.',
        'Guía: abre esta guía de uso.',
      ],
    ),
  ];

  @override
  // Construye la pantalla de la guía de uso.
  Widget build(BuildContext context) {

    final size = MediaQuery.of(context).size;

    final fuenteTitulo = (size.height * 0.036).clamp(17.0, 26.0);

    final fuenteTexto = (size.height * 0.030).clamp(14.0, 22.0);

    final margenH = (size.width * 0.04).clamp(16.0, 80.0);

    return Scaffold(

      backgroundColor: Colors.white,

      body: SafeArea(

        child: Column(

          children: [

            AppHeader(
              title: 'Guía de uso',
              onBack: () {
                Navigator.pop(context);
              },
            ),

            Expanded(

              child: Theme(

                data: Theme.of(context).copyWith(
                  dividerColor: Colors.transparent,
                ),

                child: ListView(

                  padding: EdgeInsets.symmetric(
                    horizontal: margenH,
                    vertical: 16,
                  ),

                  children: [

                    for (final seccion in _secciones)
                      Container(

                        margin: const EdgeInsets.only(bottom: 12),

                        decoration: BoxDecoration(
                          border: Border.all(
                            color: Colors.black,
                            width: 1.5,
                          ),
                        ),

                        child: ExpansionTile(

                          leading: Icon(
                            seccion.icono,
                            color: Colors.black,
                            size: fuenteTitulo * 1.3,
                          ),

                          title: Text(
                            seccion.titulo,
                            style: TextStyle(
                              fontSize: fuenteTitulo,
                              fontWeight: FontWeight.w600,
                              color: Colors.black,
                            ),
                          ),

                          iconColor: Colors.black,

                          collapsedIconColor: Colors.black,

                          childrenPadding:
                          const EdgeInsets.fromLTRB(20, 0, 20, 16),

                          expandedCrossAxisAlignment:
                          CrossAxisAlignment.start,

                          children: [

                            for (final parrafo in seccion.parrafos)
                              Padding(
                                padding:
                                const EdgeInsets.only(top: 8),
                                child: Text(
                                  parrafo,
                                  style: TextStyle(
                                    fontSize: fuenteTexto,
                                    color: Colors.black,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


// LED: COLORES DISPONIBLES

// Opción de color disponible para el LED (nombre y color).
class OpcionColorLed {

  final String nombre;
  final Color color;

  const OpcionColorLed(this.nombre, this.color);
}

// Lista de colores que se pueden elegir para el LED.
const List<OpcionColorLed> kColoresLed = [
  OpcionColorLed('Rojo', Color(0xFFE53935)),
  OpcionColorLed('Verde', Color(0xFF43A047)),
  OpcionColorLed('Azul', Color(0xFF1E88E5)),
  OpcionColorLed('Amarillo', Color(0xFFFDD835)),
  OpcionColorLed('Naranja', Color(0xFFFB8C00)),
  OpcionColorLed('Blanco', Color(0xFFF5F5F5)),
];


// IMAGEN DE UN COMPONENTE
//
// El LED se dibuja como un LED electrónico (con su color); los
// demás componentes usan su imagen.

// Widget que muestra la imagen de un componente.
class ImagenComponente extends StatelessWidget {

  final ComponentModel modelo;

  // Imagen a usar (por ejemplo la de "encendido"). Si es null se
  // usa la imagen normal del modelo.
  final String? asset;

  final bool encendido;

  final Color? colorLed;

  // Tamaño del ícono que se muestra si la imagen no existe.
  final double tamanoIcono;

  const ImagenComponente({
    super.key,
    required this.modelo,
    this.asset,
    this.encendido = false,
    this.colorLed,
    this.tamanoIcono = 60,
  });

  @override
  // Construye la imagen del componente.
  Widget build(BuildContext context) {

    if (modelo.id == 'led') {

      return LedElectronico(
        color: colorLed ?? kColoresLed.first.color,
        encendido: encendido,
      );
    }

    return Image.asset(
      asset ?? modelo.imageAsset,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      errorBuilder: (context, error, stackTrace) {
        return Icon(
          Icons.precision_manufacturing_outlined,
          size: tamanoIcono,
          color: Colors.black,
        );
      },
    );
  }
}


// LED ELECTRÓNICO (dibujo)

// Widget que dibuja un LED electrónico (encendido o apagado, con su color).
class LedElectronico extends StatelessWidget {

  final Color color;

  final bool encendido;

  const LedElectronico({
    super.key,
    required this.color,
    required this.encendido,
  });

  @override
  // Construye el LED con su dibujo.
  Widget build(BuildContext context) {

    return LayoutBuilder(
      builder: (context, constraints) {

        final ancho = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : (constraints.hasBoundedHeight
            ? constraints.maxHeight
            : 100.0);

        final alto = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : ancho;

        final lado = ancho < alto ? ancho : alto;

        return Center(
          child: SizedBox(
            width: lado,
            height: lado,
            child: CustomPaint(
              painter: _LedPainter(color, encendido),
            ),
          ),
        );
      },
    );
  }
}

// Valor de pi que se usa en el dibujo del LED.
const double _piLed = 3.141592653589793;

// Dibuja el LED electrónico con su forma, reflejos y brillo.
class _LedPainter extends CustomPainter {

  final Color color;

  final bool encendido;

  const _LedPainter(this.color, this.encendido);

  @override
  // Dibuja el LED en el lienzo.
  void paint(Canvas canvas, Size size) {

    final s = size.width;

    final cx = s / 2;

    // Medidas del LED (cúpula, cuerpo, reborde y patas).
    final anchoCuerpo = s * 0.40;
    final izq = cx - anchoCuerpo / 2;
    final der = cx + anchoCuerpo / 2;

    final yCupula = s * 0.08;
    final yInicioCuerpo = yCupula + anchoCuerpo / 2;
    final yBase = s * 0.64;
    final yReborde = s * 0.70;
    final anchoReborde = anchoCuerpo * 1.22;

    final grosorLinea = s * 0.012 < 1.2 ? 1.2 : s * 0.012;

    final colorPlastico =
    encendido ? color : color.withValues(alpha: 0.45);

    // RESPLANDOR (solo encendido)

    if (encendido) {

      final centro = Offset(cx, yInicioCuerpo);

      final radio = s * 0.55;

      canvas.drawCircle(
        centro,
        radio,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: 0.70),
              color.withValues(alpha: 0.0),
            ],
          ).createShader(
            Rect.fromCircle(center: centro, radius: radio),
          ),
      );
    }

    // PATAS (la derecha, más larga, es el ánodo)

    final pata = Paint()
      ..color = const Color(0xFF8D8D8D)
      ..strokeWidth = s * 0.035
      ..strokeCap = StrokeCap.round;

    final separacion = anchoCuerpo * 0.26;

    canvas.drawLine(
      Offset(cx - separacion, yReborde),
      Offset(cx - separacion, s * 0.90),
      pata,
    );

    canvas.drawLine(
      Offset(cx + separacion, yReborde),
      Offset(cx + separacion, s * 0.98),
      pata,
    );

    // CUERPO (cúpula + cilindro)

    final cuerpo = Path()
      ..moveTo(izq, yBase)
      ..lineTo(izq, yInicioCuerpo)
      ..arcTo(
        Rect.fromLTRB(izq, yCupula, der, yCupula + anchoCuerpo),
        _piLed,
        _piLed,
        false,
      )
      ..lineTo(der, yBase)
      ..close();

    canvas.drawPath(
      cuerpo,
      Paint()..color = colorPlastico,
    );

    // ELECTRODOS INTERNOS

    final interno = Paint()
      ..color = const Color(0xFF616161).withValues(alpha: 0.85)
      ..strokeWidth = s * 0.022
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(cx - anchoCuerpo * 0.12, yBase),
      Offset(cx - anchoCuerpo * 0.12, yInicioCuerpo + anchoCuerpo * 0.08),
      interno,
    );

    canvas.drawLine(
      Offset(cx + anchoCuerpo * 0.12, yBase),
      Offset(cx + anchoCuerpo * 0.12, yInicioCuerpo + anchoCuerpo * 0.26),
      interno,
    );

    canvas.drawRect(
      Rect.fromLTWH(
        cx - anchoCuerpo * 0.26,
        yInicioCuerpo + anchoCuerpo * 0.02,
        anchoCuerpo * 0.28,
        anchoCuerpo * 0.10,
      ),
      Paint()
        ..color = const Color(0xFF616161).withValues(alpha: 0.85),
    );

    // BRILLO DEL PLÁSTICO

    canvas.drawArc(
      Rect.fromLTRB(
        izq + anchoCuerpo * 0.12,
        yCupula + anchoCuerpo * 0.10,
        der - anchoCuerpo * 0.12,
        yCupula + anchoCuerpo * 0.90,
      ),
      _piLed * 1.05,
      _piLed * 0.38,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = s * 0.022
        ..color = Colors.white.withValues(alpha: 0.55),
    );

    // CONTORNO DEL CUERPO

    final contorno = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = grosorLinea
      ..strokeJoin = StrokeJoin.round
      ..color = Colors.black;

    canvas.drawPath(cuerpo, contorno);

    // REBORDE

    final reborde = RRect.fromRectAndRadius(
      Rect.fromLTRB(
        cx - anchoReborde / 2,
        yBase,
        cx + anchoReborde / 2,
        yReborde,
      ),
      Radius.circular(s * 0.012),
    );

    canvas.drawRRect(
      reborde,
      Paint()..color = colorPlastico,
    );

    canvas.drawRRect(reborde, contorno);
  }

  @override
  // Indica si hay que volver a dibujar el LED (cuando cambia su color o su estado).
  bool shouldRepaint(covariant _LedPainter anterior) {

    return anterior.color != color ||
        anterior.encendido != encendido;
  }
}


// REGRESIÓN LINEAL (para calibrar el sensor de presión)
//
//   presión = A * voltaje + B
//
// R² (coeficiente de determinación) indica qué tan bien se
// ajustan los parámetros a los valores ingresados.

// Guarda el resultado de la regresión lineal que se usa para calibrar el sensor (parámetros A y B y calidad del ajuste).
class ResultadoRegresion {

  final double a;
  final double b;

  // Entre 0 y 1 (1 = ajuste perfecto).
  final double r2;

  const ResultadoRegresion(this.a, this.b, this.r2);
}

// Devuelve null si no se puede calcular (por ejemplo, si todos
// los voltajes son iguales).
ResultadoRegresion? regresionLineal(List<double> x, List<double> y) {

  final n = x.length;

  if (n < 2 || y.length != n) {
    return null;
  }

  double sumaX = 0;
  double sumaY = 0;
  double sumaXY = 0;
  double sumaXX = 0;

  for (int i = 0; i < n; i++) {
    sumaX += x[i];
    sumaY += y[i];
    sumaXY += x[i] * y[i];
    sumaXX += x[i] * x[i];
  }

  final denominador = n * sumaXX - sumaX * sumaX;

  if (denominador.abs() < 1e-12) {
    return null;
  }

  final a = (n * sumaXY - sumaX * sumaY) / denominador;

  final b = (sumaY - a * sumaX) / n;

  final promedioY = sumaY / n;

  double ssTotal = 0;
  double ssResidual = 0;

  for (int i = 0; i < n; i++) {

    final estimado = a * x[i] + b;

    ssResidual += (y[i] - estimado) * (y[i] - estimado);

    ssTotal += (y[i] - promedioY) * (y[i] - promedioY);
  }

  double r2;

  if (ssTotal < 1e-12) {
    r2 = ssResidual < 1e-12 ? 1.0 : 0.0;
  } else {
    r2 = 1.0 - ssResidual / ssTotal;
  }

  if (r2 < 0) r2 = 0;
  if (r2 > 1) r2 = 1;

  return ResultadoRegresion(a, b, r2);
}


// DIÁLOGO DE CALIBRACIÓN DEL SENSOR DE PRESIÓN

// Resultado del cuadro de calibración (los valores A y B elegidos).
class _ResultadoCalibracion {

  // true = volver a los valores de fábrica.
  final bool restablecer;

  final double a;
  final double b;
  final double? r2;

  final List<List<double>> puntos;

  // true = A y B fueron escritos por el usuario con "Escoger".
  final bool manual;

  const _ResultadoCalibracion({
    required this.restablecer,
    required this.a,
    required this.b,
    required this.r2,
    required this.puntos,
    this.manual = false,
  });
}

// Cuadro de diálogo para calibrar el sensor de presión con pares de valores (voltaje y presión).
class _DialogoCalibracion extends StatefulWidget {

  final PlacedComponent componente;

  const _DialogoCalibracion({
    required this.componente,
  });

  @override
  State<_DialogoCalibracion> createState() =>
      _DialogoCalibracionState();
}

// Estado del cuadro de calibración.
class _DialogoCalibracionState extends State<_DialogoCalibracion> {

  static const int _minimo = 4;
  static const int _maximo = 8;

  final List<TextEditingController> _voltajes = [];
  final List<TextEditingController> _presiones = [];

  String? _error;

  ResultadoRegresion? _resultado;

  List<List<double>> _puntosValidos = [];

  // Da formato a un número para mostrarlo en el campo de texto.
  String _formato(double valor) {

    return valor.toStringAsFixed(2);
  }

  @override
  // Se ejecuta al abrir el cuadro: carga los valores actuales de A y B.
  void initState() {

    super.initState();

    // Si ya se calibró antes, se muestran esos valores.
    final previos = widget.componente.calibPuntos;

    final filas = previos.length < _minimo
        ? _minimo
        : (previos.length > _maximo ? _maximo : previos.length);

    for (int i = 0; i < filas; i++) {

      final hayPrevio = i < previos.length;

      _voltajes.add(
        TextEditingController(
          text: hayPrevio ? _formato(previos[i][0]) : '',
        ),
      );

      _presiones.add(
        TextEditingController(
          text: hayPrevio ? _formato(previos[i][1]) : '',
        ),
      );
    }
  }

  @override
  // Se ejecuta al cerrar el cuadro: libera los controladores de los campos de texto.
  void dispose() {

    for (final c in _voltajes) {
      c.dispose();
    }

    for (final c in _presiones) {
      c.dispose();
    }

    super.dispose();
  }

  // Convierte el texto de un campo en número (o null si no es válido).
  double? _numero(String texto) {

    return double.tryParse(
      texto.trim().replaceAll(',', '.'),
    );
  }

  // Agrega una fila nueva para escribir otro par de valores.
  void _agregarFila() {

    if (_voltajes.length >= _maximo) {
      return;
    }

    setState(() {
      _voltajes.add(TextEditingController());
      _presiones.add(TextEditingController());
      _resultado = null;
    });
  }

  // Quita una fila de la tabla de valores.
  void _quitarFila(int indice) {

    if (_voltajes.length <= _minimo) {
      return;
    }

    setState(() {

      _voltajes.removeAt(indice).dispose();
      _presiones.removeAt(indice).dispose();

      _resultado = null;
    });
  }

  // Copia en la fila el voltaje que la app está leyendo ahora.
  void _usarVoltajeActual(int indice) {

    final componente = widget.componente;

    double? voltaje;

    if (componente.outputs.isNotEmpty) {

      final asignacion =
      componente.asignaciones[componente.outputs.first.id];

      if (asignacion != null) {
        voltaje =
            EjecutorGlobal.instance.valorFisico(asignacion);
      }
    }

    if (voltaje == null) {

      setState(() {
        _error = 'No hay lectura de voltaje. Asigne el sensor a '
            'una entrada analógica y conecte el ESP32.';
      });

      return;
    }

    setState(() {

      _voltajes[indice].text = _formato(voltaje!);

      _error = null;
      _resultado = null;
    });
  }

  // Permite escribir A y B directamente, sin usar "Calcular".
  Future<void> _escoger() async {

    final valores = await showDialog<List<double>>(
      context: context,
      builder: (dialogContext) {
        return _DialogoEscogerAB(
          a: widget.componente.calibA,
          b: widget.componente.calibB,
        );
      },
    );

    if (valores == null || !mounted) {
      return;
    }

    Navigator.pop(
      context,
      _ResultadoCalibracion(
        restablecer: false,
        a: valores[0],
        b: valores[1],
        r2: null,
        puntos: const [],
        manual: true,
      ),
    );
  }

  // Calcula A y B por regresión lineal con los pares de valores escritos.
  void _calcular() {

    final x = <double>[];
    final y = <double>[];

    for (int i = 0; i < _voltajes.length; i++) {

      final textoV = _voltajes[i].text.trim();
      final textoP = _presiones[i].text.trim();

      if (textoV.isEmpty && textoP.isEmpty) {
        continue;
      }

      if (textoV.isEmpty || textoP.isEmpty) {

        setState(() {
          _error = 'Complete el voltaje y la presión de la fila '
              '${i + 1}, o déjelos vacíos.';
          _resultado = null;
        });

        return;
      }

      final v = _numero(textoV);
      final p = _numero(textoP);

      if (v == null || p == null) {

        setState(() {
          _error = 'La fila ${i + 1} tiene un valor que no es un '
              'número.';
          _resultado = null;
        });

        return;
      }

      x.add(v);
      y.add(p);
    }

    if (x.length < _minimo) {

      setState(() {
        _error = 'Ingrese al menos $_minimo pares de valores '
            '(máximo $_maximo).';
        _resultado = null;
      });

      return;
    }

    final r = regresionLineal(x, y);

    if (r == null) {

      setState(() {
        _error = 'Los voltajes no pueden ser todos iguales: varíe '
            'la presión para tomar los valores.';
        _resultado = null;
      });

      return;
    }

    setState(() {

      _error = null;

      _resultado = r;

      _puntosValidos = [
        for (int i = 0; i < x.length; i++) [x[i], y[i]],
      ];
    });
  }

  // Construye un campo de texto numérico del cuadro.
  Widget _campo(
      TextEditingController controlador,
      String etiqueta) {

    return TextField(
      controller: controlador,
      keyboardType: const TextInputType.numberWithOptions(
        decimal: true,
        signed: true,
      ),
      onChanged: (_) {
        if (_resultado != null) {
          setState(() {
            _resultado = null;
          });
        }
      },
      decoration: InputDecoration(
        labelText: etiqueta,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
    );
  }

  // Devuelve un texto que describe qué tan bueno es el ajuste según R2.
  String _calidad(double r2) {

    if (r2 >= 0.99) return 'Excelente ajuste';
    if (r2 >= 0.95) return 'Buen ajuste';
    if (r2 >= 0.90) return 'Ajuste aceptable';
    return 'Ajuste bajo: revise los valores ingresados';
  }

  @override
  // Construye el cuadro de calibración.
  Widget build(BuildContext context) {

    final componente = widget.componente;

    final resultado = _resultado;

    return AlertDialog(

      scrollable: true,

      title: const Text('Calibrar sensor de presión'),

      content: SizedBox(

        width: 620,

        child: Column(

          mainAxisSize: MainAxisSize.min,

          crossAxisAlignment: CrossAxisAlignment.start,

          children: [

            const Text(
              'Ingrese de 4 a 8 pares de valores medidos al mismo '
                  'tiempo: el voltaje que muestra la app y la presión '
                  '(en bar) que muestra el sensor. La app calcula A y B '
                  'para que:  Presión = A × Voltaje + B.  Si ya conoce '
                  'A y B, use "Escoger" para escribirlos directamente, '
                  'sin calcular.',
            ),

            const SizedBox(height: 8),

            Text(
              'Parámetros actuales:  '
                  'A = ${componente.calibA.toStringAsFixed(4)},  '
                  'B = ${componente.calibB.toStringAsFixed(4)}'
                  '${componente.calibR2 != null ? ',  R² = ${(componente.calibR2! * 100).toStringAsFixed(2)} %' : (componente.calibManual ? ' (valores elegidos)' : ' (valores de fábrica)')}',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 14),

            for (int i = 0; i < _voltajes.length; i++)
              Padding(

                padding: const EdgeInsets.only(bottom: 10),

                child: Row(

                  children: [

                    SizedBox(
                      width: 28,
                      child: Text('${i + 1}.'),
                    ),

                    Expanded(
                      child: _campo(
                        _voltajes[i],
                        'Voltaje app (V)',
                      ),
                    ),

                    IconButton(
                      tooltip: 'Usar el voltaje actual de la app',
                      icon: const Icon(Icons.sensors),
                      onPressed: () => _usarVoltajeActual(i),
                    ),

                    Expanded(
                      child: _campo(
                        _presiones[i],
                        'Presión sensor (bar)',
                      ),
                    ),

                    SizedBox(
                      width: 48,
                      child: _voltajes.length > _minimo
                          ? IconButton(
                        tooltip: 'Quitar fila',
                        icon: const Icon(Icons.close),
                        onPressed: () => _quitarFila(i),
                      )
                          : null,
                    ),
                  ],
                ),
              ),

            if (_voltajes.length < _maximo)
              TextButton.icon(
                onPressed: _agregarFila,
                icon: const Icon(Icons.add),
                label: const Text('Agregar valor'),
              ),

            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(
                    color: Colors.red.shade700,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),

            if (resultado != null)
              Container(

                width: double.infinity,

                margin: const EdgeInsets.only(top: 12),

                padding: const EdgeInsets.all(12),

                decoration: BoxDecoration(
                  border: Border.all(color: Colors.black, width: 1.5),
                  borderRadius: BorderRadius.circular(8),
                ),

                child: Column(

                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [

                    const Text(
                      'Resultado:  Presión (bar) = A × Voltaje + B',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),

                    const SizedBox(height: 6),

                    Text('A = ${resultado.a.toStringAsFixed(4)}'),

                    Text('B = ${resultado.b.toStringAsFixed(4)}'),

                    Text(
                      'Coeficiente de determinación  '
                          'R² = ${(resultado.r2 * 100).toStringAsFixed(2)} %',
                    ),

                    Text(
                      _calidad(resultado.r2),
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: resultado.r2 >= 0.90
                            ? Colors.green.shade800
                            : Colors.orange.shade800,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),

      actions: [

        TextButton(
          onPressed: () {
            Navigator.pop(
              context,
              const _ResultadoCalibracion(
                restablecer: true,
                a: kCalibAFabrica,
                b: kCalibBFabrica,
                r2: null,
                puntos: [],
              ),
            );
          },
          child: const Text('Valores de fábrica'),
        ),

        TextButton(
          onPressed: _escoger,
          child: const Text('Escoger'),
        ),

        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),

        TextButton(
          onPressed: _calcular,
          child: const Text('Calcular'),
        ),

        TextButton(
          onPressed: resultado == null
              ? null
              : () {
            Navigator.pop(
              context,
              _ResultadoCalibracion(
                restablecer: false,
                a: resultado.a,
                b: resultado.b,
                r2: resultado.r2,
                puntos: _puntosValidos,
              ),
            );
          },
          child: const Text('Aplicar'),
        ),
      ],
    );
  }
}


// DIÁLOGO PARA ESCOGER A Y B A MANO (sin calcular)

// Cuadro de diálogo para escoger directamente los valores de A y B.
class _DialogoEscogerAB extends StatefulWidget {

  final double a;
  final double b;

  const _DialogoEscogerAB({
    required this.a,
    required this.b,
  });

  @override
  State<_DialogoEscogerAB> createState() => _DialogoEscogerABState();
}

// Estado del cuadro para escoger A y B.
class _DialogoEscogerABState extends State<_DialogoEscogerAB> {

  late final TextEditingController _controladorA;
  late final TextEditingController _controladorB;

  String? _error;

  // Da formato a un número para mostrarlo en el campo de texto.
  String _texto(double valor) {

    if (valor == valor.roundToDouble() && valor.abs() < 1e9) {
      return valor.toInt().toString();
    }

    return valor.toString();
  }

  @override
  // Se ejecuta al abrir el cuadro: carga los valores actuales.
  void initState() {

    super.initState();

    _controladorA = TextEditingController(text: _texto(widget.a));
    _controladorB = TextEditingController(text: _texto(widget.b));
  }

  @override
  // Se ejecuta al cerrar el cuadro: libera los controladores.
  void dispose() {

    _controladorA.dispose();
    _controladorB.dispose();

    super.dispose();
  }

  // Convierte el texto de un campo en número (o null si no es válido).
  double? _numero(String texto) {

    final valor = double.tryParse(
      texto.trim().replaceAll(',', '.'),
    );

    if (valor == null || !valor.isFinite) {
      return null;
    }

    return valor;
  }

  // Aplica los valores escritos y cierra el cuadro.
  void _aplicar() {

    final a = _numero(_controladorA.text);
    final b = _numero(_controladorB.text);

    if (a == null || b == null) {

      setState(() {
        _error = 'Ingrese un número válido en A y en B.';
      });

      return;
    }

    Navigator.pop(context, <double>[a, b]);
  }

  // Construye un campo de texto numérico del cuadro.
  Widget _campo(TextEditingController controlador, String etiqueta) {

    return TextField(
      controller: controlador,
      keyboardType: const TextInputType.numberWithOptions(
        decimal: true,
        signed: true,
      ),
      onChanged: (_) {
        if (_error != null) {
          setState(() {
            _error = null;
          });
        }
      },
      decoration: InputDecoration(
        labelText: etiqueta,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
    );
  }

  @override
  // Construye el cuadro para escoger A y B.
  Widget build(BuildContext context) {

    return AlertDialog(

      scrollable: true,

      title: const Text('Escoger A y B'),

      content: SizedBox(

        width: 360,

        child: Column(

          mainAxisSize: MainAxisSize.min,

          crossAxisAlignment: CrossAxisAlignment.start,

          children: [

            const Text('Presión (bar) = A × Voltaje + B'),

            const SizedBox(height: 14),

            _campo(_controladorA, 'A'),

            const SizedBox(height: 12),

            _campo(_controladorB, 'B'),

            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  _error!,
                  style: TextStyle(
                    color: Colors.red.shade700,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
      ),

      actions: [

        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),

        TextButton(
          onPressed: _aplicar,
          child: const Text('Aplicar'),
        ),
      ],
    );
  }
}


// DIÁLOGO PARA CONFIGURAR UN BLOQUE DE COMPARACIÓN (>= y <)

// Cuadro de diálogo para escribir el valor de comparación de un bloque >= o <.
class _DialogoUmbral extends StatefulWidget {

  final String titulo;

  // Explicación de cuándo se activa el bloque.
  final String condicion;

  // De dónde viene el valor que se compara.
  final String fuente;

  // Valor actual medido (ya en su unidad final), o '--'.
  final String valorActual;

  // 'bar', 'V' o '' si todavía no hay un bloque AI conectado.
  final String unidad;

  final double? umbralActual;

  const _DialogoUmbral({
    required this.titulo,
    required this.condicion,
    required this.fuente,
    required this.valorActual,
    required this.unidad,
    required this.umbralActual,
  });

  @override
  State<_DialogoUmbral> createState() => _DialogoUmbralState();
}

// Estado del cuadro de valor de comparación.
class _DialogoUmbralState extends State<_DialogoUmbral> {

  late final TextEditingController _controlador;

  String? _error;

  @override
  // Se ejecuta al abrir el cuadro: carga el valor actual.
  void initState() {

    super.initState();

    _controlador = TextEditingController(
      text: widget.umbralActual == null
          ? ''
          : _formatoNumero(widget.umbralActual!),
    );
  }

  @override
  // Se ejecuta al cerrar el cuadro: libera el controlador.
  void dispose() {

    _controlador.dispose();

    super.dispose();
  }

  // Valida el valor escrito, lo guarda y cierra el cuadro.
  void _guardar() {

    final valor = double.tryParse(
      _controlador.text.trim().replaceAll(',', '.'),
    );

    if (valor == null) {

      setState(() {
        _error = 'Ingrese un número válido.';
      });

      return;
    }

    Navigator.pop(context, valor);
  }

  @override
  // Construye el cuadro de valor de comparación.
  Widget build(BuildContext context) {

    return AlertDialog(

      scrollable: true,

      title: Text(widget.titulo),

      content: SizedBox(

        width: 420,

        child: Column(

          mainAxisSize: MainAxisSize.min,

          crossAxisAlignment: CrossAxisAlignment.start,

          children: [

            Text(widget.condicion),

            const SizedBox(height: 10),

            Text(
              'Fuente: ${widget.fuente}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),

            const SizedBox(height: 4),

            Text('Valor actual: ${widget.valorActual}'),

            const SizedBox(height: 14),

            TextField(
              controller: _controlador,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              onSubmitted: (_) => _guardar(),
              decoration: InputDecoration(
                labelText: 'Valor de comparación',
                suffixText: widget.unidad,
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),

      actions: [

        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),

        TextButton(
          onPressed: _guardar,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}

// DIÁLOGO PARA CONFIGURAR LOS BLOQUES TON Y TOF

// Cuadro de diálogo para escribir el tiempo de un temporizador TON o TOF.
class _DialogoTiempoTemporizador extends StatefulWidget {
  final String titulo;
  final String tipo;
  final String condicion;
  final double? tiempoActual;

  const _DialogoTiempoTemporizador({
    required this.titulo,
    required this.tipo,
    required this.condicion,
    required this.tiempoActual,
  });

  @override
  State<_DialogoTiempoTemporizador> createState() =>
      _DialogoTiempoTemporizadorState();
}

// Estado del cuadro de tiempo del temporizador.
class _DialogoTiempoTemporizadorState extends State<_DialogoTiempoTemporizador> {
  late final TextEditingController _controlador;
  String? _error;

  @override
  // Se ejecuta al abrir el cuadro: carga el tiempo actual.
  void initState() {
    super.initState();
    _controlador = TextEditingController(
      text: widget.tiempoActual == null
          ? '1'
          : _formatoNumero(widget.tiempoActual!),
    );
  }

  @override
  // Se ejecuta al cerrar el cuadro: libera el controlador.
  void dispose() {
    _controlador.dispose();
    super.dispose();
  }

  // Valida el tiempo escrito (entre 1 y 20 segundos), lo guarda y cierra el cuadro.
  void _guardar() {
    final valor = double.tryParse(
      _controlador.text.trim().replaceAll(',', '.'),
    );

    if (valor == null || !valor.isFinite) {
      setState(() {
        _error = 'Ingrese un número válido.';
      });
      return;
    }

    if (valor < 1 || valor > 20) {
      setState(() {
        _error = 'El tiempo debe estar entre 1 y 20 segundos.';
      });
      return;
    }

    Navigator.pop(context, valor);
  }

  @override
  // Construye el cuadro de tiempo del temporizador.
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(widget.titulo),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.condicion),
            const SizedBox(height: 12),
            Text(
              'Tiempo preestablecido (${widget.tipo})',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _controlador,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: false,
              ),
              onSubmitted: (_) => _guardar(),
              decoration: InputDecoration(
                labelText: 'Tiempo',
                suffixText: 'segundos',
                helperText: 'Valor permitido: de 1 a 20 segundos',
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        TextButton(
          onPressed: _guardar,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}

// Número sin ceros sobrantes: 2.5 -> "2.5", 3.0 -> "3".
String _formatoNumero(double valor) {

  var texto = valor.toStringAsFixed(3);

  if (texto.contains('.')) {

    texto = texto.replaceAll(RegExp(r'0+$'), '');

    texto = texto.replaceAll(RegExp(r'\.$'), '');
  }

  return texto;
}


// PERSISTENCIA DE LA APP
//
// Guarda en el dispositivo todo lo que el usuario arma, para que
// siga ahí al cerrar y volver a abrir la app:
//
//  - Diseño y conexiones: componentes, su posición, asignaciones a
//    módulos, calibración, sonido, color y cables.
//  - Programación por bloques: bloques, su posición, configuración
//    y cables.
//  - Monitoreo: variables elegidas.
//  (Los puertos deshabilitados y sus nombres los guarda PuertosConfig;
//   el nombre de usuario y el volumen, AjustesApp.)
//
// No se guardan los estados momentáneos (Switch/Botones encendidos,
// sistema en marcha, conexión Bluetooth): al abrir la app el sistema
// siempre está detenido.
//
// El guardado es automático: cada 2 segundos se compara el estado
// con el último guardado y solo se escribe si hubo cambios (también
// se guarda al salir de la app).

// Guarda y recupera el diseño, la programación y el monitoreo en el dispositivo, para que no se pierdan al cerrar la app.
class PersistenciaApp extends WidgetsBindingObserver {

  PersistenciaApp._();

  static final PersistenciaApp instance = PersistenciaApp._();

  static const String _clave = 'estado_app_v1';

  static const Duration _intervalo = Duration(seconds: 2);

  Timer? _timer;

  bool _iniciado = false;

  bool _guardando = false;

  String _ultimoGuardado = '';

  // INICIO: recupera lo guardado y arranca el guardado automático

  // Recupera lo guardado al abrir la app y empieza a guardar los cambios automáticamente.
  Future<void> iniciar() async {

    if (_iniciado) {
      return;
    }

    _iniciado = true;

    try {

      final prefs = await SharedPreferences.getInstance();

      final texto = prefs.getString(_clave);

      if (texto != null && texto.isNotEmpty) {

        try {

          _restaurar(texto);

        } catch (e) {

          print('ERROR AL RESTAURAR EL ESTADO: $e');

          _vaciarMemoria();
        }
      }

    } catch (e) {

      print('ERROR AL LEER EL ESTADO GUARDADO: $e');
    }

    try {
      _ultimoGuardado = _serializar();
    } catch (e) {
      print('ERROR AL SERIALIZAR EL ESTADO: $e');
    }

    WidgetsBinding.instance.addObserver(this);

    _timer = Timer.periodic(
      _intervalo,
          (_) {
        unawaited(guardarSiCambio());
      },
    );
  }

  @override
  // Se ejecuta cuando la app pasa a segundo plano o se cierra: guarda los cambios pendientes.
  void didChangeAppLifecycleState(AppLifecycleState state) {

    // Al salir de la app (o ponerla en segundo plano) se guarda ya.
    if (state != AppLifecycleState.resumed) {
      unawaited(guardarSiCambio());
    }
  }

  // GUARDAR

  // Guarda en el dispositivo solo si algo cambió desde la última vez.
  Future<void> guardarSiCambio() async {

    if (_guardando) {
      return;
    }

    String texto;

    try {
      texto = _serializar();
    } catch (e) {
      print('ERROR AL SERIALIZAR EL ESTADO: $e');
      return;
    }

    if (texto == _ultimoGuardado) {
      return;
    }

    _guardando = true;

    try {

      final prefs = await SharedPreferences.getInstance();

      await prefs.setString(_clave, texto);

      _ultimoGuardado = texto;

    } catch (e) {

      print('ERROR AL GUARDAR EL ESTADO: $e');

    } finally {

      _guardando = false;
    }
  }

  // RESTABLECER TODO (botón de la pantalla de inicio)

  // Borra todo lo guardado y deja la app como nueva.
  Future<void> restablecerTodo() async {

    // Detiene el sistema y apaga lo que estaba controlando.
    EjecutorGlobal.instance.restablecerTodo();

    // Borra Diseño, Programación y Monitoreo de la memoria.
    _vaciarMemoria();

    // Puertos deshabilitados y nombres de puertos.
    await PuertosConfig.instance.restablecer();

    // Borra lo guardado.
    try {

      final prefs = await SharedPreferences.getInstance();

      await prefs.remove(_clave);

      _ultimoGuardado = _serializar();

    } catch (e) {

      print('ERROR AL BORRAR EL ESTADO GUARDADO: $e');
    }
  }

  // Deja Diseño, Programación y Monitoreo vacíos (como al abrir la
  // app por primera vez).
  void _vaciarMemoria() {

    final diseno = _DesignScreenState._flowController;
    final programa = _ProgrammingScreenState._flowController;

    final idsDiseno = <String>{
      ..._idsDeNodos(diseno.nodes),
      for (final c in _DesignScreenState._componentesPersistentes)
        c.instanceId,
    };

    final idsPrograma = <String>{
      ..._idsDeNodos(programa.nodes),
      for (final b in _ProgrammingScreenState._bloquesColocados) b.id,
    };

    for (final c in programa.connections.toList()) {
      try {
        programa.removeConnection(c.id);
      } catch (e) {
        print('ERROR AL QUITAR CABLE: $e');
      }
    }

    for (final c in diseno.connections.toList()) {
      try {
        diseno.removeConnection(c.id);
      } catch (e) {
        print('ERROR AL QUITAR CABLE: $e');
      }
    }

    for (final id in idsPrograma) {
      try {
        programa.removeNode(id);
      } catch (e) {
        print('ERROR AL QUITAR BLOQUE: $e');
      }
    }

    for (final id in idsDiseno) {
      try {
        diseno.removeNode(id);
      } catch (e) {
        print('ERROR AL QUITAR COMPONENTE: $e');
      }
    }

    _DesignScreenState._componentesPersistentes.clear();
    _DesignScreenState._componenteSeleccionadoPersistente = null;
    _DesignScreenState._mostrarComponentesPersistente = false;
    _DesignScreenState._tipoSeleccionadoPersistente = 'Sensores';
    _DesignScreenState._anadidosPorQR = 0;

    _ProgrammingScreenState._bloquesColocados.clear();

    _MonitoreoScreenState._clavesMonitoreadas.clear();
  }

  // AYUDAS

  // Convierte un dato guardado a número entero (o null si no es válido).
  int? _entero(dynamic valor) {
    return valor is num ? valor.toInt() : null;
  }

  // Convierte un dato guardado a número decimal (o null si no es válido).
  double? _decimal(dynamic valor) {
    return valor is num ? valor.toDouble() : null;
  }

  // Un decimal menos de precisión evita guardados por cambios
  // mínimos en la posición.
  double _redondear(double valor) {
    return (valor * 10).roundToDouble() / 10;
  }

  // Los nodos se leen de forma dinámica para no depender de cómo el
  // paquete expone su lista.
  Iterable<dynamic> _listaDeNodos(dynamic nodos) {

    if (nodos is Map) {
      return nodos.values;
    }

    if (nodos is Iterable) {
      return nodos;
    }

    return const <dynamic>[];
  }

  // Devuelve los identificadores de los nodos.
  Set<String> _idsDeNodos(dynamic nodos) {

    final ids = <String>{};

    try {

      for (final dynamic n in _listaDeNodos(nodos)) {

        final dynamic id = n.id;

        if (id is String) {
          ids.add(id);
        }
      }

    } catch (e) {

      print('ERROR AL LEER LOS NODOS: $e');
    }

    return ids;
  }

  // Devuelve las posiciones de los nodos en el área de trabajo.
  Map<String, Offset> _posicionesDeNodos(dynamic nodos) {

    final posiciones = <String, Offset>{};

    try {

      for (final dynamic n in _listaDeNodos(nodos)) {

        final dynamic id = n.id;

        if (id is! String) {
          continue;
        }

        final dynamic p = n.position;

        Offset? posicion;

        if (p is Offset) {

          posicion = p;

        } else {

          final dynamic valor = p.value;

          if (valor is Offset) {
            posicion = valor;
          }
        }

        if (posicion != null) {
          posiciones[id] = posicion;
        }
      }

    } catch (e) {

      print('ERROR AL LEER LAS POSICIONES: $e');
    }

    return posiciones;
  }

  // Convierte los cables a JSON para guardarlos.
  List<Map<String, dynamic>> _cablesAJson(Iterable<dynamic> cables) {

    return [
      for (final dynamic c in cables)
        <String, dynamic>{
          'id': c.id,
          's': c.sourceNodeId,
          'sp': c.sourcePortId,
          't': c.targetNodeId,
          'tp': c.targetPortId,
        },
    ];
  }

  // Busca un componente del registro por su identificador.
  ComponentModel? _modeloPorId(dynamic id) {

    if (id is! String) {
      return null;
    }

    for (final modelo in componentRegistry.values) {
      if (modelo.id == id) {
        return modelo;
      }
    }

    return null;
  }

  // Busca un tipo de bloque por su identificador.
  ProgramBlockDefinition? _definicionPorId(dynamic id) {

    if (id is! String) {
      return null;
    }

    final listas = <List<ProgramBlockDefinition>>[
      _ProgrammingScreenState._bloquesLogicos,
      _ProgrammingScreenState._bloquesTemporales,
      _ProgrammingScreenState._bloquesComparacion,
      _ProgrammingScreenState._bloquesIOs,
    ];

    for (final lista in listas) {
      for (final definicion in lista) {
        if (definicion.id == id) {
          return definicion;
        }
      }
    }

    return null;
  }

  // SERIALIZAR

  // Convierte todo el estado de la app a texto JSON.
  String _serializar() {

    return jsonEncode(<String, dynamic>{
      'version': 1,
      'diseno': _disenoAJson(),
      'programa': _programaAJson(),
      'monitoreo': List<String>.from(
        _MonitoreoScreenState._clavesMonitoreadas,
      ),
    });
  }

  // Convierte el diseño (componentes y cables) a JSON.
  Map<String, dynamic> _disenoAJson() {

    final controlador = _DesignScreenState._flowController;

    final posiciones = _posicionesDeNodos(controlador.nodes);

    return <String, dynamic>{

      'componentes': [
        for (final c in _DesignScreenState._componentesPersistentes)
          _componenteAJson(c, posiciones[c.instanceId]),
      ],

      'cables': _cablesAJson(controlador.connections),
    };
  }

  // Convierte un componente colocado a JSON.
  Map<String, dynamic> _componenteAJson(
      PlacedComponent c,
      Offset? posicion) {

    return <String, dynamic>{
      'id': c.instanceId,
      'comp': c.component.id,
      'num': c.instanceNumber,
      'in': [for (final pin in c.inputs) pin.id],
      'out': [for (final pin in c.outputs) pin.id],
      'asig': <String, dynamic>{
        for (final e in c.asignaciones.entries)
          e.key: [e.value.modulo, e.value.puerto],
      },
      'son': c.sonido,
      'led': c.indiceColorLed,
      'a': c.calibA,
      'b': c.calibB,
      'r2': c.calibR2,
      'man': c.calibManual,
      'pts': c.calibPuntos,
      'x': posicion == null ? null : _redondear(posicion.dx),
      'y': posicion == null ? null : _redondear(posicion.dy),
    };
  }

  // Convierte el programa por bloques a JSON.
  Map<String, dynamic> _programaAJson() {

    final controlador = _ProgrammingScreenState._flowController;

    final posiciones = _posicionesDeNodos(controlador.nodes);

    return <String, dynamic>{

      'bloques': [
        for (final b in _ProgrammingScreenState._bloquesColocados)
          _bloqueAJson(b, posiciones[b.id]),
      ],

      'cables': _cablesAJson(controlador.connections),
    };
  }

  // Convierte un bloque a JSON.
  Map<String, dynamic> _bloqueAJson(
      ProgramBlockInstance b,
      Offset? posicion) {

    return <String, dynamic>{
      'id': b.id,
      'def': b.definition.id,
      'num': b.numero,
      'mod': b.modulo,
      'pue': b.puerto,
      'vc': b.varClave,
      'esp': b.espejoDe,
      'eti': b.etiqueta,
      'umb': b.umbral,
      't': b.tiempoSegundos,
      'x': posicion == null ? null : _redondear(posicion.dx),
      'y': posicion == null ? null : _redondear(posicion.dy),
    };
  }

  // RESTAURAR

  // Restaura el estado de la app a partir del texto JSON guardado.
  void _restaurar(String texto) {

    final dynamic raiz = jsonDecode(texto);

    if (raiz is! Map) {
      return;
    }

    final dynamic diseno = raiz['diseno'];

    if (diseno is Map) {
      _restaurarDiseno(diseno);
    }

    final dynamic programa = raiz['programa'];

    if (programa is Map) {
      _restaurarPrograma(programa);
    }

    final dynamic monitoreo = raiz['monitoreo'];

    if (monitoreo is List) {

      _MonitoreoScreenState._clavesMonitoreadas
        ..clear()
        ..addAll(monitoreo.whereType<String>());
    }
  }

  // Un componente "Otros" puede tener pines agregados por el usuario
  // (DI n / DO n): se vuelven a crear a partir de su id.
  PinModel? _pinExtra(String id, bool esEntrada) {

    if (esEntrada && id.startsWith('di_')) {

      final n = int.tryParse(id.substring(3));

      if (n != null) {
        return PinModel(
          id: id,
          label: 'DI $n',
          type: PinType.digitalInput,
          maxConnections: 1,
          conexionesPermitidas: const {
            PinType.digitalOutput,
          },
        );
      }
    }

    if (!esEntrada && id.startsWith('do_')) {

      final n = int.tryParse(id.substring(3));

      if (n != null) {
        return PinModel(
          id: id,
          label: 'DO $n',
          type: PinType.digitalOutput,
          maxConnections: 1,
        );
      }
    }

    return null;
  }

  // Restaura los pines extra de un componente.
  void _restaurarPines(
      List<PinModel> destino,
      dynamic ids,
      bool esEntrada) {

    if (ids is! List) {
      return;
    }

    final base = List<PinModel>.from(destino);

    final nuevos = <PinModel>[];

    for (final dynamic idBruto in ids) {

      if (idBruto is! String) {
        continue;
      }

      PinModel? pin;

      for (final p in base) {
        if (p.id == idBruto) {
          pin = p;
        }
      }

      pin ??= _pinExtra(idBruto, esEntrada);

      if (pin == null) {
        continue;
      }

      final PinModel elegido = pin;

      if (nuevos.any((p) => p.id == elegido.id)) {
        continue;
      }

      nuevos.add(elegido);
    }

    if (nuevos.isEmpty) {
      return;
    }

    destino
      ..clear()
      ..addAll(nuevos);
  }

  // Restaura el diseño (componentes, asignaciones y cables).
  void _restaurarDiseno(Map diseno) {

    final controlador = _DesignScreenState._flowController;

    final lista = _DesignScreenState._componentesPersistentes;

    final idsRestaurados = <String>{};

    final dynamic componentes = diseno['componentes'];

    if (componentes is List) {

      for (final dynamic bruto in componentes) {

        if (bruto is! Map) {
          continue;
        }

        final modelo = _modeloPorId(bruto['comp']);

        final dynamic id = bruto['id'];

        final numero = _entero(bruto['num']);

        if (modelo == null ||
            id is! String ||
            numero == null ||
            idsRestaurados.contains(id)) {
          continue;
        }

        final comp = PlacedComponent(
          instanceId: id,
          component: modelo,
          instanceNumber: numero,
        );

        _restaurarPines(comp.inputs, bruto['in'], true);
        _restaurarPines(comp.outputs, bruto['out'], false);

        final dynamic asignaciones = bruto['asig'];

        if (asignaciones is Map) {

          final cantidadModulos =
              BluetoothManager.instance.modulos.length;

          asignaciones.forEach((k, v) {

            if (k is! String || v is! List || v.length < 2) {
              return;
            }

            final m = _entero(v[0]);
            final puerto = _entero(v[1]);

            if (m == null ||
                puerto == null ||
                m < 1 ||
                m > cantidadModulos ||
                puerto < 1) {
              return;
            }

            comp.asignaciones[k] = AsignacionPin(
              modulo: m,
              puerto: puerto,
            );
          });
        }

        final dynamic sonido = bruto['son'];

        if (sonido is String) {
          comp.sonido = sonido;
        }

        final colorLed = _entero(bruto['led']);

        if (colorLed != null &&
            colorLed >= 0 &&
            colorLed < kColoresLed.length) {
          comp.indiceColorLed = colorLed;
        }

        final a = _decimal(bruto['a']);
        final b = _decimal(bruto['b']);

        if (a != null && a.isFinite) {
          comp.calibA = a;
        }

        if (b != null && b.isFinite) {
          comp.calibB = b;
        }

        comp.calibR2 = _decimal(bruto['r2']);

        comp.calibManual = bruto['man'] == true;

        final dynamic puntos = bruto['pts'];

        if (puntos is List) {

          final restaurados = <List<double>>[];

          for (final dynamic punto in puntos) {

            if (punto is List && punto.length >= 2) {

              final v = _decimal(punto[0]);
              final pr = _decimal(punto[1]);

              if (v != null && pr != null) {
                restaurados.add(<double>[v, pr]);
              }
            }
          }

          comp.calibPuntos = restaurados;
        }

        final x = _decimal(bruto['x']);
        final y = _decimal(bruto['y']);

        final posicion = Offset(
          x ?? 60.0 + (lista.length % 4) * 320.0,
          y ?? 60.0 + (lista.length ~/ 4) * 320.0,
        );

        lista.add(comp);

        idsRestaurados.add(id);

        controlador.addNode(
          _DesignScreenState._crearNode(comp, posicion),
        );
      }
    }

    _restaurarCables(
      controlador,
      diseno['cables'],
      idsRestaurados,
    );
  }

  // Restaura el programa por bloques (bloques, configuración y cables).
  void _restaurarPrograma(Map programa) {

    final controlador = _ProgrammingScreenState._flowController;

    final lista = _ProgrammingScreenState._bloquesColocados;

    final idsRestaurados = <String>{};

    final dynamic bloques = programa['bloques'];

    if (bloques is List) {

      for (final dynamic bruto in bloques) {

        if (bruto is! Map) {
          continue;
        }

        final definicion = _definicionPorId(bruto['def']);

        final dynamic id = bruto['id'];

        final numero = _entero(bruto['num']);

        if (definicion == null ||
            id is! String ||
            numero == null ||
            idsRestaurados.contains(id)) {
          continue;
        }

        final dynamic varClave = bruto['vc'];
        final dynamic espejoDe = bruto['esp'];
        final dynamic etiqueta = bruto['eti'];

        final bloque = ProgramBlockInstance(
          id: id,
          definition: definicion,
          numero: numero,
          modulo: _entero(bruto['mod']),
          puerto: _entero(bruto['pue']),
          varClave: varClave is String ? varClave : null,
          espejoDe: espejoDe is String ? espejoDe : null,
          etiqueta: etiqueta is String ? etiqueta : null,
        );

        bloque.umbral = _decimal(bruto['umb']);
        bloque.tiempoSegundos = _decimal(bruto['t']);

        final x = _decimal(bruto['x']);
        final y = _decimal(bruto['y']);

        final posicion = Offset(
          x ?? 80.0 + (lista.length % 4) * 260.0,
          y ?? 80.0 + (lista.length ~/ 4) * 220.0,
        );

        lista.add(bloque);

        idsRestaurados.add(id);

        controlador.addNode(
          _ProgrammingScreenState._crearNode(bloque, posicion),
        );
      }
    }

    _restaurarCables(
      controlador,
      programa['cables'],
      idsRestaurados,
    );
  }

  // Vuelve a crear los cables cuyos dos extremos existen.
  void _restaurarCables(
      dynamic controlador,
      dynamic cables,
      Set<String> idsNodos) {

    if (cables is! List) {
      return;
    }

    for (final dynamic bruto in cables) {

      if (bruto is! Map) {
        continue;
      }

      final dynamic id = bruto['id'];
      final dynamic origen = bruto['s'];
      final dynamic puertoOrigen = bruto['sp'];
      final dynamic destino = bruto['t'];
      final dynamic puertoDestino = bruto['tp'];

      if (id is! String ||
          origen is! String ||
          puertoOrigen is! String ||
          destino is! String ||
          puertoDestino is! String) {
        continue;
      }

      if (!idsNodos.contains(origen) || !idsNodos.contains(destino)) {
        continue;
      }

      try {

        controlador.addConnection(
          Connection(
            id: id,
            sourceNodeId: origen,
            sourcePortId: puertoOrigen,
            targetNodeId: destino,
            targetPortId: puertoDestino,
          ),
        );

      } catch (e) {

        print('ERROR AL RESTAURAR UN CABLE: $e');
      }
    }
  }
}


// RESTABLECER TODO (botón de la pantalla de inicio)

// Pide confirmación y borra todo lo guardado (botón Restablecer de la pantalla de inicio).
Future<void> confirmarRestablecerTodo(BuildContext context) async {

  final confirmar = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {

      return AlertDialog(

        title: const Text('Restablecer todo'),

        content: const Text(
          'Se borrarán todos los cambios que hizo en la app: '
              'componentes y cables de Diseño y conexiones, bloques de '
              'Programación por bloques, variables de Monitoreo, '
              'calibraciones y los nombres y puertos deshabilitados de '
              'Prueba de pines.\n\n'
              'La app quedará como al abrirla por primera vez. Esta '
              'acción no se puede deshacer.\n\n'
              '¿Desea continuar?',
        ),

        actions: [

          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),

          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Borrar todo'),
          ),
        ],
      );
    },
  );

  if (confirmar != true) {
    return;
  }

  await PersistenciaApp.instance.restablecerTodo();

  if (!context.mounted) {
    return;
  }

  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      const SnackBar(
        duration: Duration(seconds: 2),
        content: Text('Se borraron todos los cambios.'),
      ),
    );
}
