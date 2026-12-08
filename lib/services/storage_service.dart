import 'package:hive_flutter/hive_flutter.dart';

class StorageService {
  static const String _boxName = 'abasto_local_storage';
  static const String _configBoxName = 'abasto_config_storage';
  static const String _semaforosBoxName = 'abasto_semaforos_storage';
  static const String _donantesBoxName = 'abasto_donantes_storage';
  static const String _historialBoxName = 'abasto_historial_storage';
  static const String _usuariosBoxName = 'abasto_usuarios_storage';
  static const String _zonasBoxName = 'abasto_zonas_storage';
  static const String _regionesBoxName = 'abasto_regiones_storage';

  // Inicializa el almacenamiento IndexedDB permanente en Web y cajas independientes
  static Future<void> init() async {
    await Hive.initFlutter();
    await Hive.openBox(_boxName);
    await Hive.openBox(_configBoxName);
    await Hive.openBox(_semaforosBoxName);
    await Hive.openBox(_donantesBoxName);
    await Hive.openBox(_historialBoxName);
    await Hive.openBox(_usuariosBoxName);
    await Hive.openBox(_zonasBoxName);
    await Hive.openBox(_regionesBoxName);
  }

  // Registra cualquier evento de auditoría global en el ledger de historial
  static Future<void> registrarAuditoriaGlobal(
    String tipoAccion, // [INGRESO, EGRESO, CREAR_DEPOSITO, EDITAR_DEPOSITO, ELIMINAR_DEPOSITO, CREAR_DONANTE, EDITAR_DONANTE, REGISTRAR_GESTOR, REVOCAR_GESTOR, CREAR_ZONA, EDITAR_ZONA, ELIMINAR_ZONA, CREAR_REGION, EDITAR_REGION, ELIMINAR_REGION]
    String detalle, [
    String? semaforoId,
    String? producto,
    double? cantidad,
  ]) async {
    final configBox = Hive.box(_configBoxName);
    final runtimeOperator = configBox.get('current_logged_operator')?.toString() ?? configBox.get('active_operator_name')?.toString() ?? 'Sistema';
    final operadorNombre = runtimeOperator;
    final operadorId = operadorNombre;

    final box = Hive.box(_historialBoxName);
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    final targetSemaforoId = (semaforoId == null || semaforoId.toLowerCase() == 'global' || semaforoId.toUpperCase() == 'GLOBAL') ? 'global' : semaforoId;

    await box.put(id, {
      'id': id,
      'semaforoId': targetSemaforoId,
      'tipo': tipoAccion,
      'producto': producto ?? tipoAccion,
      'cantidad': cantidad ?? 0.0,
      'detalle': detalle,
      'operador_nombre': operadorNombre,
      'operador_id': operadorId,
      'operador': operadorNombre,
      'fecha': DateTime.now().toIso8601String(),
    });
    await box.flush();
    print('📖 [AUDITORÍA GLOBAL] $tipoAccion - $detalle [Operador: $operadorNombre, semaforoId: $targetSemaforoId]');
  }

  // Regiones CRUD
  static Future<void> guardarRegion(String id, String nombre) async {
    final box = Hive.box(_regionesBoxName);
    await box.put(id, {'id': id, 'nombre': nombre, 'fechaCreacion': DateTime.now().toIso8601String()});
    await box.flush();
    await registrarAuditoriaGlobal('CREAR_REGION', 'Región creada: $nombre', 'global', nombre, 0.0);
    print('🗺️ [REGIONES] Región guardada: $nombre (ID: $id)');
  }

  static Future<void> editarRegion(String id, String nuevoNombre) async {
    final box = Hive.box(_regionesBoxName);
    final existing = box.get(id);
    if (existing != null && existing is Map) {
      final updated = Map<String, dynamic>.from(existing);
      updated['nombre'] = nuevoNombre;
      await box.put(id, updated);
      await box.flush();
      await registrarAuditoriaGlobal('EDITAR_REGION', 'Región editada: $nuevoNombre', 'global', nuevoNombre, 0.0);
      print('✏️ [REGIONES] Región editada: $nuevoNombre (ID: $id)');
    }
  }

  static Future<void> borrarRegion(String id) async {
    final box = Hive.box(_regionesBoxName);
    await box.delete(id);
    await box.flush();
    await registrarAuditoriaGlobal('ELIMINAR_REGION', 'Región eliminada ID: $id', 'global', 'Región $id', 0.0);
    print('🗑️ [REGIONES] Región eliminada ID: $id');
  }

  // Zonas CRUD
  static Future<void> guardarZona(String id, String nombre, [String? regionId, String? regionNombre]) async {
    final box = Hive.box(_zonasBoxName);
    await box.put(id, {
      'id': id,
      'nombre': nombre,
      'regionId': regionId ?? '',
      'regionNombre': regionNombre ?? '',
      'fechaCreacion': DateTime.now().toIso8601String(),
    });
    await box.flush();
    await registrarAuditoriaGlobal('CREAR_ZONA', 'Zona creada: $nombre${regionNombre != null && regionNombre.isNotEmpty ? ' (Región: $regionNombre)' : ''}', 'global', nombre, 0.0);
    print('🌍 [ZONAS] Zona guardada: $nombre (ID: $id)');
  }

  static Future<void> editarZona(String id, String nuevoNombre, [String? regionId, String? regionNombre]) async {
    final box = Hive.box(_zonasBoxName);
    final existing = box.get(id);
    if (existing != null && existing is Map) {
      final updated = Map<String, dynamic>.from(existing);
      updated['nombre'] = nuevoNombre;
      if (regionId != null) updated['regionId'] = regionId;
      if (regionNombre != null) updated['regionNombre'] = regionNombre;
      await box.put(id, updated);
      await box.flush();
      await registrarAuditoriaGlobal('EDITAR_ZONA', 'Zona editada: $nuevoNombre', 'global', nuevoNombre, 0.0);
      print('✏️ [ZONAS] Zona editada: $nuevoNombre (ID: $id)');
    }
  }

  static Future<void> borrarZona(String id) async {
    final box = Hive.box(_zonasBoxName);
    await box.delete(id);
    await box.flush();
    await registrarAuditoriaGlobal('ELIMINAR_ZONA', 'Zona eliminada ID: $id', 'global', 'Zona $id', 0.0);
    print('🗑️ [ZONAS] Zona eliminada ID: $id');
  }

  // Guarda o crea un nuevo Depósito / Semáforo con ID, nombre, descripción y campos opcionales de región y zona
  static Future<void> guardarSemaforo(
    String id,
    String nombre,
    String descripcion, [
    String? zonaId,
    String? zonaNombre,
    String? regionId,
    String? regionNombre,
  ]) async {
    final box = Hive.box(_semaforosBoxName);
    await box.put(id, {
      'id': id,
      'nombre': nombre,
      'descripcion': descripcion,
      'zonaId': zonaId ?? '',
      'zonaNombre': zonaNombre ?? '',
      'regionId': regionId ?? '',
      'regionNombre': regionNombre ?? '',
      'fechaCreacion': DateTime.now().toIso8601String(),
    });
    await box.flush();
    final detalleDep = 'Depósito creado: $nombre${zonaNombre != null && zonaNombre.isNotEmpty ? ' (Zona: $zonaNombre)' : ''}${regionNombre != null && regionNombre.isNotEmpty ? ' [Región: $regionNombre]' : ''}';
    await registrarAuditoriaGlobal('CREAR_DEPOSITO', detalleDep, 'global', nombre, 0.0);
    print('🏗️ [SEMÁFOROS] Depósito guardado: $nombre (ID: $id)');
  }

  // Edita un Depósito / Semáforo existente con campos opcionales de región y zona
  static Future<void> editarSemaforo(
    String id,
    String nuevoNombre,
    String nuevaDescripcion, [
    String? zonaId,
    String? zonaNombre,
    String? regionId,
    String? regionNombre,
  ]) async {
    final box = Hive.box(_semaforosBoxName);
    final existing = box.get(id);
    if (existing != null && existing is Map) {
      final updated = Map<String, dynamic>.from(existing);
      updated['nombre'] = nuevoNombre;
      updated['descripcion'] = nuevaDescripcion;
      if (zonaId != null) updated['zonaId'] = zonaId;
      if (zonaNombre != null) updated['zonaNombre'] = zonaNombre;
      if (regionId != null) updated['regionId'] = regionId;
      if (regionNombre != null) updated['regionNombre'] = regionNombre;
      await box.put(id, updated);
      await box.flush();
      await registrarAuditoriaGlobal('EDITAR_DEPOSITO', 'Depósito editado: $nuevoNombre', 'global', nuevoNombre, 0.0);
      print('✏️ [SEMÁFOROS] Depósito editado: $nuevoNombre (ID: $id)');
    }
  }

  // Borra un Depósito / Semáforo y hace purga en cascada de sus recursos
  static Future<void> borrarSemaforo(String id) async {
    final semaforosBox = Hive.box(_semaforosBoxName);
    final resourcesBox = Hive.box(_boxName);
    final historialBox = Hive.box(_historialBoxName);

    // 1. Eliminar el semáforo
    await semaforosBox.delete(id);
    await semaforosBox.flush();

    // 2. Purga en cascada de los recursos pertenecientes a este semáforo
    final keysToDelete = <dynamic>[];
    for (var key in resourcesBox.keys) {
      final item = resourcesBox.get(key);
      if (item != null && item is Map && item['semaforoId']?.toString() == id) {
        keysToDelete.add(key);
      }
    }
    await resourcesBox.deleteAll(keysToDelete);
    await resourcesBox.flush();

    // 3. Purga en cascada del historial perteneciente a este semáforo
    final historialKeysToDelete = <dynamic>[];
    for (var key in historialBox.keys) {
      final item = historialBox.get(key);
      if (item != null && item is Map && item['semaforoId']?.toString() == id) {
        historialKeysToDelete.add(key);
      }
    }
    await historialBox.deleteAll(historialKeysToDelete);
    await historialBox.flush();

    await registrarAuditoriaGlobal('ELIMINAR_DEPOSITO', 'Depósito eliminado ID: $id', 'global', 'Depósito $id', 0.0);
    print('🗑️ [SEMÁFOROS] Depósito $id eliminado junto con sus recursos e historial asociados.');
  }

  // Registra un nuevo donante (Particular o Empresa)
  static Future<void> guardarDonante(String nombre, String tipo) async {
    final box = Hive.box(_donantesBoxName);
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    await box.put(id, {
      'id': id,
      'nombre': nombre,
      'tipo': tipo,
      'fechaCreacion': DateTime.now().toIso8601String(),
    });
    await box.flush();
    await registrarAuditoriaGlobal('CREAR_DONANTE', 'Donante registrado: $nombre ($tipo)', 'global', nombre, 0.0);
    print('🤝 [DONANTES] Donante guardado: $nombre ($tipo)');
  }

  // Registra un nuevo usuario voluntario / administrador con estadoActivo = true
  static Future<void> guardarUsuario(String username, String password, String secret2FA) async {
    final box = Hive.box(_usuariosBoxName);
    await box.put(username, {
      'username': username,
      'password': password,
      'secret2FA': secret2FA,
      'estadoActivo': true,
      'fechaAlta': DateTime.now().toIso8601String(),
    });
    await box.flush();
    await registrarAuditoriaGlobal('REGISTRAR_GESTOR', 'Gestor registrado: $username', 'global', username, 0.0);
    print('👤 [USUARIOS] Usuario guardado: $username (2FA Secret: $secret2FA, Activo: true)');
  }

  // Revoca el acceso a un usuario/dispositivo (estadoActivo = false)
  static Future<void> revocarDispositivo(String username) async {
    final box = Hive.box(_usuariosBoxName);
    final existing = box.get(username);
    if (existing != null && existing is Map) {
      final updated = Map<String, dynamic>.from(existing);
      updated['estadoActivo'] = false;
      await box.put(username, updated);
      await box.flush();
      await registrarAuditoriaGlobal('REVOCAR_GESTOR', 'Acceso revocado al gestor: $username', 'global', username, 0.0);
      print('🚫 [SEGURIDAD] Dispositivo/Usuario revocado: $username');
    }
  }

  // Registra un movimiento en el historial (INGRESO o EGRESO) leyendo dinámicamente el operador actual desde Hive
  static Future<void> registrarMovimiento(
    String semaforoId,
    String tipo,
    String producto,
    double cantidad,
    String detalle, [
    String? operadorNombreParam,
    String? operadorIdParam,
    String unidadMedida = 'Unidades',
  ]) async {
    final configBox = Hive.box(_configBoxName);
    final runtimeOperator = configBox.get('current_logged_operator')?.toString() ?? configBox.get('active_operator_name')?.toString();
    final operadorNombre = runtimeOperator ?? operadorNombreParam ?? 'Sistema';
    final operadorId = operadorNombre;

    final box = Hive.box(_historialBoxName);
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    await box.put(id, {
      'id': id,
      'semaforoId': semaforoId,
      'tipo': tipo, // 'INGRESO' o 'EGRESO'
      'producto': producto,
      'cantidad': cantidad,
      'detalle': detalle,
      'operador_nombre': operadorNombre,
      'operador_id': operadorId,
      'operador': operadorNombre, // fallback para compatibilidad
      'unidad_medida': unidadMedida,
      'fecha': DateTime.now().toIso8601String(),
    });
    await box.flush();
    print('📖 [HISTORIAL] Movimiento registrado: $tipo - $producto ($cantidad $unidadMedida) [Operador: $operadorNombre (ID: $operadorId), Detalle: $detalle]');
  }

  static String obtenerAbreviaturaUnidad(String rawUnidad) {
    return switch (rawUnidad) {
      'Kilogramos (kg)' => 'kg',
      'Litros (L)' => 'L',
      'Pares' => 'pares',
      _ => rawUnidad.toLowerCase().contains('kg') ? 'kg' : rawUnidad.toLowerCase().contains('litr') ? 'L' : rawUnidad.toLowerCase().contains('par') ? 'pares' : 'un.',
    };
  }

  // Guarda un insumo asociado a un semáforo específico, donante, unidad de medida y operador firmado dinámicamente
  static Future<void> guardarRecurso(
    String nombre,
    double cantidad,
    String categoria,
    String semaforoId, [
    String donanteNombre = 'Donante Anónimo',
    String unidadMedida = 'Unidades',
    String? operadorNombreParam,
    String? operadorIdParam,
  ]) async {
    double normalizedCantidad = cantidad;
    String normalizedUnidad = unidadMedida;
    if (unidadMedida == 'Gramos (g)') {
      normalizedCantidad = cantidad / 1000.0;
      normalizedUnidad = 'Kilogramos (kg)';
    } else if (unidadMedida == 'Mililitros (ml)') {
      normalizedCantidad = cantidad / 1000.0;
      normalizedUnidad = 'Litros (L)';
    }

    final configBox = Hive.box(_configBoxName);
    final runtimeOperator = configBox.get('current_logged_operator')?.toString() ?? configBox.get('active_operator_name')?.toString();
    final operadorNombre = runtimeOperator ?? operadorNombreParam ?? 'Sistema';
    final operadorId = operadorNombre;

    final box = Hive.box(_boxName);
    final normalizedNombre = nombre.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

    String? existingKey;
    Map<dynamic, dynamic>? existingData;

    for (var key in box.keys) {
      final item = box.get(key);
      if (item is Map) {
        final itemSemaforoId = item['semaforoId']?.toString();
        final itemName = item['nombre']?.toString().trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ') ?? '';
        final itemUnidad = item['unidad_medida']?.toString() ?? 'Unidades';

        if (itemSemaforoId == semaforoId && itemName == normalizedNombre && itemUnidad == normalizedUnidad) {
          existingKey = key;
          existingData = Map<dynamic, dynamic>.from(item);
          break;
        }
      }
    }

    final suffix = obtenerAbreviaturaUnidad(normalizedUnidad);

    if (existingKey != null && existingData != null) {
      final currentCantidad = (existingData['cantidad'] as num?)?.toDouble() ?? 0.0;
      final newCantidad = currentCantidad + normalizedCantidad;

      existingData['cantidad'] = newCantidad;
      existingData['donanteNombre'] = donanteNombre;
      existingData['operador_nombre'] = operadorNombre;
      existingData['operador_id'] = operadorId;
      existingData['operador'] = operadorNombre;
      existingData['fechaIngreso'] = DateTime.now().toIso8601String();
      if (categoria.isNotEmpty) {
        existingData['categoria'] = categoria;
      }

      await box.put(existingKey, existingData);
      await box.flush();

      final detalleIngreso = 'Ingreso de ${normalizedCantidad.toStringAsFixed(1)} $suffix de $nombre (Donante: $donanteNombre) [Acumulado].';
      await registrarMovimiento(semaforoId, 'INGRESO', nombre, normalizedCantidad, detalleIngreso, operadorNombre, operadorId, normalizedUnidad);

      print('📦 [ALMACENAMIENTO LOCAL] Actualizado con éxito (acumulado): $nombre - Nueva cantidad: $newCantidad $normalizedUnidad en categoría $categoria (Semáforo ID: $semaforoId, Donante: $donanteNombre, Operador: $operadorNombre)');
    } else {
      final id = DateTime.now().millisecondsSinceEpoch.toString(); // ID único por tiempo

      await box.put(id, {
        'nombre': nombre,
        'cantidad': normalizedCantidad,
        'categoria': categoria,
        'semaforoId': semaforoId,
        'donanteNombre': donanteNombre,
        'unidad_medida': normalizedUnidad,
        'operador_nombre': operadorNombre,
        'operador_id': operadorId,
        'operador': operadorNombre, // fallback
        'fechaIngreso': DateTime.now().toIso8601String(),
      });
      await box.flush();

      // Registrar movimiento de ingreso en el historial con detalle enriquecido y unidad de medida
      final detalleIngreso = 'Ingreso de ${normalizedCantidad.toStringAsFixed(1)} $suffix de $nombre (Donante: $donanteNombre).';
      await registrarMovimiento(semaforoId, 'INGRESO', nombre, normalizedCantidad, detalleIngreso, operadorNombre, operadorId, normalizedUnidad);

      // Auditoría técnica en la consola para comprobar el éxito del guardado
      print('📦 [ALMACENAMIENTO LOCAL] Guardado con éxito: $nombre - $cantidad $unidadMedida en categoría $categoria (Semáforo ID: $semaforoId, Donante: $donanteNombre, Operador: $operadorNombre)');
    }
  }

  // Guarda el estado del tema oscuro en Hive (en caja de config independiente)
  static Future<void> guardarTema(bool isDark) async {
    final box = Hive.box(_configBoxName);
    await box.put('is_dark_mode', isDark);
    await box.flush();
    print('🌙 [ALMACENAMIENTO CONFIG] Tema guardado: isDark = $isDark');
  }

  // Obtiene el estado del tema oscuro desde Hive (en caja de config independiente)
  static bool obtenerTema() {
    final box = Hive.box(_configBoxName);
    final value = box.get('is_dark_mode');
    if (value is bool) {
      return value;
    }
    return false;
  }

  // Realiza cierre de período y reseteo completo de datos operacionales e historial
  static Future<void> realizarCierreYReseteo() async {
    final resourcesBox = Hive.box(_boxName);
    final semaforosBox = Hive.box(_semaforosBoxName);
    final donantesBox = Hive.box(_donantesBoxName);
    final zonasBox = Hive.box(_zonasBoxName);
    final regionesBox = Hive.box(_regionesBoxName);
    final historialBox = Hive.box(_historialBoxName);

    await resourcesBox.clear();
    await semaforosBox.clear();
    await donantesBox.clear();
    await zonasBox.clear();
    await regionesBox.clear();
    await historialBox.clear();

    await resourcesBox.flush();
    await semaforosBox.flush();
    await donantesBox.flush();
    await zonasBox.flush();
    await regionesBox.flush();
    await historialBox.flush();

    print('🔄 [CIERRE DE PERÍODO] Reseteo completo ejecutado. Todos los datos operacionales e historial limpiados.');
  }
}
