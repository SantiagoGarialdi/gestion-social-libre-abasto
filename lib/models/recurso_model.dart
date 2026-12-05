/// Modelo de datos para representar un recurso en el inventario de la app 'Abasto'.
class RecursoModel {
  final String id;
  final String nombre;
  final double cantidad;
  final String unidad;
  final String categoria;
  final DateTime? fechaVencimiento;

  const RecursoModel({
    required this.id,
    required this.nombre,
    required this.cantidad,
    required this.unidad,
    required this.categoria,
    this.fechaVencimiento,
  });

  /// Convierte la instancia de [RecursoModel] a un mapa de datos (JSON/Firebase compatible).
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'nombre': nombre,
      'cantidad': cantidad,
      'unidad': unidad,
      'categoria': categoria,
      'fechaVencimiento': fechaVencimiento?.toIso8601String(),
    };
  }

  /// Crea una instancia de [RecursoModel] a partir de un mapa de datos.
  /// Acepta opcionalmente un [documentId] por si se recupera desde Firebase u otro origen donde
  /// el ID venga separado del cuerpo del documento.
  factory RecursoModel.fromMap(Map<String, dynamic> map, [String? documentId]) {
    final rawFecha = map['fechaVencimiento'];
    DateTime? parsedFecha;

    if (rawFecha != null) {
      if (rawFecha is String) {
        parsedFecha = DateTime.tryParse(rawFecha);
      } else if (rawFecha is int) {
        parsedFecha = DateTime.fromMillisecondsSinceEpoch(rawFecha);
      }
    }

    return RecursoModel(
      id: documentId ?? map['id'] as String? ?? '',
      nombre: map['nombre'] as String? ?? '',
      cantidad: (map['cantidad'] as num?)?.toDouble() ?? 0.0,
      unidad: map['unidad'] as String? ?? '',
      categoria: map['categoria'] as String? ?? '',
      fechaVencimiento: parsedFecha,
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
  }) {
    return RecursoModel(
      id: id ?? this.id,
      nombre: nombre ?? this.nombre,
      cantidad: cantidad ?? this.cantidad,
      unidad: unidad ?? this.unidad,
      categoria: categoria ?? this.categoria,
      fechaVencimiento: fechaVencimiento ?? this.fechaVencimiento,
    );
  }

  @override
  String toString() {
    return 'RecursoModel(id: $id, nombre: $nombre, cantidad: $cantidad $unidad, categoria: $categoria, fechaVencimiento: $fechaVencimiento)';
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
        other.fechaVencimiento == fechaVencimiento;
  }

  @override
  int get hashCode {
    return id.hashCode ^
        nombre.hashCode ^
        cantidad.hashCode ^
        unidad.hashCode ^
        categoria.hashCode ^
        fechaVencimiento.hashCode;
  }
}
