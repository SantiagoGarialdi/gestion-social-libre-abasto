/// Modelo de datos para representar una entrada en el historial de movimientos (`abasto_historial_storage`).
class MovimientoModel {
  final String id;
  final String semaforoId;
  final String tipo; // 'INGRESO' or 'EGRESO'
  final String producto;
  final double cantidad;
  final String unidad;
  final String detalle;
  final String operadorNombre;
  final String fecha;
  final bool isSynced;
  final String ultimaActualizacion;

  const MovimientoModel({
    required this.id,
    required this.semaforoId,
    required this.tipo,
    required this.producto,
    required this.cantidad,
    required this.unidad,
    required this.detalle,
    required this.operadorNombre,
    required this.fecha,
    this.isSynced = false,
    required this.ultimaActualizacion,
  });

  /// Convierte la instancia de [MovimientoModel] a un mapa de datos compatible con Hive y Firebase.
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'semaforoId': semaforoId,
      'tipo': tipo,
      'producto': producto,
      'cantidad': cantidad,
      'unidad': unidad,
      'detalle': detalle,
      'operador_nombre': operadorNombre,
      'operadorNombre': operadorNombre,
      'fecha': fecha,
      'isSynced': isSynced,
      'ultimaActualizacion': ultimaActualizacion,
    };
  }

  /// Crea una instancia de [MovimientoModel] a partir de un mapa de datos.
  factory MovimientoModel.fromMap(Map<dynamic, dynamic> map, [String? documentId]) {
    final rawCantidad = map['cantidad'];
    double parsedCantidad = 0.0;
    if (rawCantidad is num) {
      parsedCantidad = rawCantidad.toDouble();
    } else if (rawCantidad is String) {
      parsedCantidad = double.tryParse(rawCantidad) ?? 0.0;
    }

    final rawOperador = map['operador_nombre'] ?? map['operadorNombre'] ?? '';

    return MovimientoModel(
      id: documentId ?? map['id']?.toString() ?? '',
      semaforoId: map['semaforoId']?.toString() ?? map['semaforo_id']?.toString() ?? '',
      tipo: map['tipo']?.toString() ?? 'INGRESO',
      producto: map['producto']?.toString() ?? '',
      cantidad: parsedCantidad,
      unidad: map['unidad']?.toString() ?? '',
      detalle: map['detalle']?.toString() ?? '',
      operadorNombre: rawOperador.toString(),
      fecha: map['fecha']?.toString() ?? DateTime.now().toUtc().toIso8601String(),
      isSynced: map['isSynced'] == true || map['isSynced']?.toString() == 'true',
      ultimaActualizacion: map['ultimaActualizacion']?.toString() ?? DateTime.now().toUtc().toIso8601String(),
    );
  }

  /// Crea una copia del modelo permitiendo modificar atributos específicos.
  MovimientoModel copyWith({
    String? id,
    String? semaforoId,
    String? tipo,
    String? producto,
    double? cantidad,
    String? unidad,
    String? detalle,
    String? operadorNombre,
    String? fecha,
    bool? isSynced,
    String? ultimaActualizacion,
  }) {
    return MovimientoModel(
      id: id ?? this.id,
      semaforoId: semaforoId ?? this.semaforoId,
      tipo: tipo ?? this.tipo,
      producto: producto ?? this.producto,
      cantidad: cantidad ?? this.cantidad,
      unidad: unidad ?? this.unidad,
      detalle: detalle ?? this.detalle,
      operadorNombre: operadorNombre ?? this.operadorNombre,
      fecha: fecha ?? this.fecha,
      isSynced: isSynced ?? this.isSynced,
      ultimaActualizacion: ultimaActualizacion ?? this.ultimaActualizacion,
    );
  }

  @override
  String toString() {
    return 'MovimientoModel(id: $id, semaforoId: $semaforoId, tipo: $tipo, producto: $producto, cantidad: $cantidad $unidad, detalle: $detalle, operadorNombre: $operadorNombre, fecha: $fecha, isSynced: $isSynced, ultimaActualizacion: $ultimaActualizacion)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is MovimientoModel &&
        other.id == id &&
        other.semaforoId == semaforoId &&
        other.tipo == tipo &&
        other.producto == producto &&
        other.cantidad == cantidad &&
        other.unidad == unidad &&
        other.detalle == detalle &&
        other.operadorNombre == operadorNombre &&
        other.fecha == fecha &&
        other.isSynced == isSynced &&
        other.ultimaActualizacion == ultimaActualizacion;
  }

  @override
    int get hashCode {
    return id.hashCode ^
        semaforoId.hashCode ^
        tipo.hashCode ^
        producto.hashCode ^
        cantidad.hashCode ^
        unidad.hashCode ^
        detalle.hashCode ^
        operadorNombre.hashCode ^
        fecha.hashCode ^
        isSynced.hashCode ^
        ultimaActualizacion.hashCode;
  }
}
