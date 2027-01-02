/// Modelo de datos para representar un recurso en el inventario de la app 'Abasto'.
class RecursoModel {
  final String id;
  final String nombre;
  final double cantidad;
  final String unidad;
  final String categoria;
  final DateTime? fechaVencimiento;
  final String? semaforoId;
  final String? donanteNombre;
  final String? fechaIngreso;
  final String? originPlatform;
  final String? originOperator;
  final bool isSynced;
  final String? ultimaActualizacion;

  const RecursoModel({
    required this.id,
    required this.nombre,
    required this.cantidad,
    required this.unidad,
    required this.categoria,
    this.fechaVencimiento,
    this.semaforoId,
    this.donanteNombre,
    this.fechaIngreso,
    this.originPlatform,
    this.originOperator,
    this.isSynced = false,
    this.ultimaActualizacion,
  });

  /// Convierte la instancia de [RecursoModel] a un mapa de datos (JSON/Firebase compatible).
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'nombre': nombre,
      'cantidad': cantidad,
      'unidad': unidad,
      'unidad_medida': unidad,
      'categoria': categoria,
      'fechaVencimiento': fechaVencimiento?.toIso8601String(),
      'semaforoId': semaforoId,
      'donanteNombre': donanteNombre,
      'fechaIngreso': fechaIngreso,
      'originPlatform': originPlatform,
      'originOperator': originOperator,
      'isSynced': isSynced,
      'ultimaActualizacion': ultimaActualizacion,
    };
  }

  /// Crea una instancia de [RecursoModel] a partir de un mapa de datos.
  /// Acepta opcionalmente un [documentId] por si se recupera desde Firebase u otro origen donde
  /// el ID venga separado del cuerpo del documento.
  factory RecursoModel.fromMap(Map<dynamic, dynamic> map, [String? documentId]) {
    final rawFecha = map['fechaVencimiento'];
    DateTime? parsedFecha;

    if (rawFecha != null) {
      if (rawFecha is String) {
        parsedFecha = DateTime.tryParse(rawFecha);
      } else if (rawFecha is int) {
        parsedFecha = DateTime.fromMillisecondsSinceEpoch(rawFecha);
      }
    }

    final unidadValue = map['unidad']?.toString() ?? map['unidad_medida']?.toString() ?? '';

    return RecursoModel(
      id: documentId ?? map['id']?.toString() ?? '',
      nombre: map['nombre']?.toString() ?? '',
      cantidad: (map['cantidad'] as num?)?.toDouble() ?? 0.0,
      unidad: unidadValue,
      categoria: map['categoria']?.toString() ?? '',
      fechaVencimiento: parsedFecha,
      semaforoId: map['semaforoId']?.toString() ?? map['semaforo_id']?.toString(),
      donanteNombre: map['donanteNombre']?.toString(),
      fechaIngreso: map['fechaIngreso']?.toString(),
      originPlatform: map['originPlatform']?.toString(),
      originOperator: map['originOperator']?.toString(),
      isSynced: map['isSynced'] == true || map['isSynced']?.toString() == 'true',
      ultimaActualizacion: map['ultimaActualizacion']?.toString(),
    );
  }

  /// Crea una copia del modelo permitiendo modificar atributos específicos.
  RecursoModel copyWith({
    String? id,
    String? nombre,
    double? cantidad,
    String? unidad,
    String? categoria,
    DateTime? fechaVencimiento,
    String? semaforoId,
    String? donanteNombre,
    String? fechaIngreso,
    String? originPlatform,
    String? originOperator,
    bool? isSynced,
    String? ultimaActualizacion,
  }) {
    return RecursoModel(
      id: id ?? this.id,
      nombre: nombre ?? this.nombre,
      cantidad: cantidad ?? this.cantidad,
      unidad: unidad ?? this.unidad,
      categoria: categoria ?? this.categoria,
      fechaVencimiento: fechaVencimiento ?? this.fechaVencimiento,
      semaforoId: semaforoId ?? this.semaforoId,
      donanteNombre: donanteNombre ?? this.donanteNombre,
      fechaIngreso: fechaIngreso ?? this.fechaIngreso,
      originPlatform: originPlatform ?? this.originPlatform,
      originOperator: originOperator ?? this.originOperator,
      isSynced: isSynced ?? this.isSynced,
      ultimaActualizacion: ultimaActualizacion ?? this.ultimaActualizacion,
    );
  }

  @override
  String toString() {
    return 'RecursoModel(id: $id, nombre: $nombre, cantidad: $cantidad $unidad, categoria: $categoria, fechaVencimiento: $fechaVencimiento, semaforoId: $semaforoId, donanteNombre: $donanteNombre, fechaIngreso: $fechaIngreso, originPlatform: $originPlatform, originOperator: $originOperator, isSynced: $isSynced, ultimaActualizacion: $ultimaActualizacion)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is RecursoModel &&
        other.id == id &&
        other.nombre == nombre &&
        other.cantidad == cantidad &&
        other.unidad == unidad &&
        other.categoria == categoria &&
        other.fechaVencimiento == fechaVencimiento &&
        other.semaforoId == semaforoId &&
        other.donanteNombre == donanteNombre &&
        other.fechaIngreso == fechaIngreso &&
        other.originPlatform == originPlatform &&
        other.originOperator == originOperator &&
        other.isSynced == isSynced &&
        other.ultimaActualizacion == ultimaActualizacion;
  }

  @override
  int get hashCode {
    return id.hashCode ^
        nombre.hashCode ^
        cantidad.hashCode ^
        unidad.hashCode ^
        categoria.hashCode ^
        fechaVencimiento.hashCode ^
        semaforoId.hashCode ^
        donanteNombre.hashCode ^
        fechaIngreso.hashCode ^
        originPlatform.hashCode ^
        originOperator.hashCode ^
        isSynced.hashCode ^
        ultimaActualizacion.hashCode;
  }
}
