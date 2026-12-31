/// Modelo de datos para representar un comedor/depósito (Semaforo) en la app 'Abasto'.
class SemaforoModel {
  final String id;
  final String nombre;
  final String descripcion;
  final String? regionId;
  final String? regionNombre;
  final String? zonaId;
  final String? zonaNombre;
  final bool isSynced;
  final String ultimaActualizacion;

  const SemaforoModel({
    required this.id,
    required this.nombre,
    required this.descripcion,
    this.regionId,
    this.regionNombre,
    this.zonaId,
    this.zonaNombre,
    this.isSynced = false,
    required this.ultimaActualizacion,
  });

  /// Convierte la instancia de [SemaforoModel] a un mapa de datos compatible con Hive y Firebase.
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'nombre': nombre,
      'descripcion': descripcion,
      'regionId': regionId,
      'regionNombre': regionNombre,
      'zonaId': zonaId,
      'zonaNombre': zonaNombre,
      'isSynced': isSynced,
      'ultimaActualizacion': ultimaActualizacion,
    };
  }

  /// Crea una instancia de [SemaforoModel] a partir de un mapa de datos.
  factory SemaforoModel.fromMap(Map<dynamic, dynamic> map, [String? documentId]) {
    return SemaforoModel(
      id: documentId ?? map['id']?.toString() ?? '',
      nombre: map['nombre']?.toString() ?? '',
      descripcion: map['descripcion']?.toString() ?? '',
      regionId: map['regionId']?.toString(),
      regionNombre: map['regionNombre']?.toString(),
      zonaId: map['zonaId']?.toString(),
      zonaNombre: map['zonaNombre']?.toString(),
      isSynced: map['isSynced'] == true || map['isSynced']?.toString() == 'true',
      ultimaActualizacion: map['ultimaActualizacion']?.toString() ?? DateTime.now().toUtc().toIso8601String(),
    );
  }

  /// Crea una copia del modelo permitiendo modificar atributos específicos.
  SemaforoModel copyWith({
    String? id,
    String? nombre,
    String? descripcion,
    String? regionId,
    String? regionNombre,
    String? zonaId,
    String? zonaNombre,
    bool? isSynced,
    String? ultimaActualizacion,
  }) {
    return SemaforoModel(
      id: id ?? this.id,
      nombre: nombre ?? this.nombre,
      descripcion: descripcion ?? this.descripcion,
      regionId: regionId ?? this.regionId,
      regionNombre: regionNombre ?? this.regionNombre,
      zonaId: zonaId ?? this.zonaId,
      zonaNombre: zonaNombre ?? this.zonaNombre,
      isSynced: isSynced ?? this.isSynced,
      ultimaActualizacion: ultimaActualizacion ?? this.ultimaActualizacion,
    );
  }

  @override
  String toString() {
    return 'SemaforoModel(id: $id, nombre: $nombre, descripcion: $descripcion, regionId: $regionId, regionNombre: $regionNombre, zonaId: $zonaId, zonaNombre: $zonaNombre, isSynced: $isSynced, ultimaActualizacion: $ultimaActualizacion)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is SemaforoModel &&
        other.id == id &&
        other.nombre == nombre &&
        other.descripcion == descripcion &&
        other.regionId == regionId &&
        other.regionNombre == regionNombre &&
        other.zonaId == zonaId &&
        other.zonaNombre == zonaNombre &&
        other.isSynced == isSynced &&
        other.ultimaActualizacion == ultimaActualizacion;
  }

  @override
  int get hashCode {
    return id.hashCode ^
        nombre.hashCode ^
        descripcion.hashCode ^
        regionId.hashCode ^
        regionNombre.hashCode ^
        zonaId.hashCode ^
        zonaNombre.hashCode ^
        isSynced.hashCode ^
        ultimaActualizacion.hashCode;
  }
}
