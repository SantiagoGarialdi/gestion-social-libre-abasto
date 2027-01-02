import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:hive_flutter/hive_flutter.dart';
import 'cloud_sync_service.dart';
import 'raciones_service.dart';
import '../models/semaforo_model.dart';
import '../models/recurso_model.dart';
import '../models/movimiento_model.dart';

class StorageService {
  static const String _boxName = 'abasto_local_storage';
  static const String _configBoxName = 'abasto_config_storage';
  static const String _semaforosBoxName = 'abasto_semaforos_storage';
  static const String _donantesBoxName = 'abasto_donantes_storage';
  static const String _historialBoxName = 'abasto_historial_storage';
  static const String _usuariosBoxName = 'abasto_usuarios_storage';
  static const String _zonasBoxName = 'abasto_zonas_storage';
  static const String _regionesBoxName = 'abasto_regiones_storage';

  static String get _deviceOrigin {
    if (kIsWeb) return 'DESKTOP';
    try {
      if (Platform.isAndroid || Platform.isIOS) {
        return 'MOBILE';
      }
    } catch (_) {}
    return 'DESKTOP';
  }

  static String get _currentOperator {
    try {
      if (Hive.isBoxOpen(_configBoxName)) {
        final configBox = Hive.box(_configBoxName);
        return configBox.get('current_logged_operator')?.toString() ?? 
               configBox.get('active_operator_name')?.toString() ?? 
               'Sistema';
      }
    } catch (_) {}
    return 'Sistema';
  }

  // Inicializa el almacenamiento IndexedDB permanente en Web y cajas independientes
  static Future<void> init() async {
    await Hive.initFlutter();
    await Future.wait([
      Hive.openBox(_boxName),
      Hive.openBox(_configBoxName),
      Hive.openBox(_semaforosBoxName),
      Hive.openBox(_donantesBoxName),
      Hive.openBox(_historialBoxName),
      Hive.openBox(_usuariosBoxName),
      Hive.openBox(_zonasBoxName),
      Hive.openBox(_regionesBoxName),
    ]);

    try {
      final configBox = Hive.box(_configBoxName);
      configBox.put('initial_setup_run', true);
      await configBox.flush();
    } catch (_) {}
  }

  static Future<bool> shouldSkipDemoSeed() async {
    try {
      if (!Hive.isBoxOpen(_configBoxName)) {
        await Hive.openBox(_configBoxName);
      }
      final configBox = Hive.box(_configBoxName);
      final tombstones = configBox.get('deleted_tombstones_$_semaforosBoxName');
      if (tombstones is List && tombstones.isNotEmpty) return true;
      if (configBox.get('initial_setup_run') == true) return true;
    } catch (_) {}
    return false;
  }

  static Future<void> _recordTombstoneAndCloud(String boxName, String itemId) async {
    try {
      if (!Hive.isBoxOpen(_configBoxName)) {
        await Hive.openBox(_configBoxName);
      }
      final configBox = Hive.box(_configBoxName);
      final keyConfig = 'deleted_tombstones_$boxName';
      List<String> tombstones = [];
      final existing = configBox.get(keyConfig);
      if (existing is List) {
        tombstones = existing.map((e) => e.toString()).toList();
      }
      if (!tombstones.contains(itemId)) {
        tombstones.add(itemId);
        await configBox.put(keyConfig, tombstones);
        await configBox.flush();
      }
    } catch (e) {
      print('Error recording local tombstone: $e');
    }
    await CloudSyncService.recordTombstone(boxName, itemId);
  }

  static Future<void> _recordTombstonesForBoxAndCloud(String boxName, Iterable<dynamic> itemIds) async {
    try {
      if (!Hive.isBoxOpen(_configBoxName)) {
        await Hive.openBox(_configBoxName);
      }
      final configBox = Hive.box(_configBoxName);
      final keyConfig = 'deleted_tombstones_$boxName';
      List<String> tombstones = [];
      final existing = configBox.get(keyConfig);
      if (existing is List) {
        tombstones = existing.map((e) => e.toString()).toList();
      }
      bool changed = false;
      for (final id in itemIds) {
        if (id != null) {
          final idStr = id.toString();
          if (!tombstones.contains(idStr)) {
            tombstones.add(idStr);
            changed = true;
          }
        }
      }
      if (changed) {
        await configBox.put(keyConfig, tombstones);
        await configBox.flush();
      }
    } catch (e) {
      print('Error recording local tombstones for box: $e');
    }
    await CloudSyncService.recordTombstonesForBox(boxName, itemIds);
  }

  // Registra cualquier evento de auditoría global en el ledger de historial
  static Future<void> registrarAuditoriaGlobal(
    String tipoAccion,
    String detalle, [
    String? semaforoId,
    String? producto,
    double? cantidad,
  ]) async {
    final operadorNombre = _currentOperator;
    final operadorId = operadorNombre;

    final box = Hive.box(_historialBoxName);
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    final targetSemaforoId = (semaforoId == null || semaforoId.toLowerCase() == 'global' || semaforoId.toUpperCase() == 'GLOBAL') ? 'global' : semaforoId;
    final nowIso = DateTime.now().toIso8601String();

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
      'originPlatform': _deviceOrigin,
      'originOperator': operadorNombre,
      'isSynced': false,
      'fecha': nowIso,
      'ultimaActualizacion': nowIso,
    });
    await box.flush();
    CloudSyncService.triggerSilentPush();
    print('📖 [AUDITORÍA GLOBAL] $tipoAccion - $detalle [Operador: $operadorNombre, semaforoId: $targetSemaforoId]');
  }

  // Regiones CRUD
  static Future<void> guardarRegion(String id, String nombre) async {
    final box = Hive.box(_regionesBoxName);
    final nowIso = DateTime.now().toIso8601String();
    await box.put(id, {
      'id': id,
      'nombre': nombre,
      'originPlatform': _deviceOrigin,
      'originOperator': _currentOperator,
      'isSynced': false,
      'fechaCreacion': nowIso,
      'ultimaActualizacion': nowIso,
    });
    await box.flush();
    CloudSyncService.triggerSilentPush();
    await registrarAuditoriaGlobal('CREAR_REGION', 'Región creada: $nombre', 'global', nombre, 0.0);
    print('🗺️ [REGIONES] Región guardada: $nombre (ID: $id)');
  }

  static Future<void> editarRegion(String id, String nuevoNombre) async {
    final box = Hive.box(_regionesBoxName);
    final existing = box.get(id);
    if (existing != null && existing is Map) {
      final nowIso = DateTime.now().toIso8601String();
      final updated = Map<String, dynamic>.from(existing);
      updated['nombre'] = nuevoNombre;
      updated['originPlatform'] = updated['originPlatform'] ?? _deviceOrigin;
      updated['originOperator'] = updated['originOperator'] ?? _currentOperator;
      updated['isSynced'] = false;
      updated['ultimaActualizacion'] = nowIso;
      await box.put(id, updated);
      await box.flush();
      CloudSyncService.triggerSilentPush();
      await registrarAuditoriaGlobal('EDITAR_REGION', 'Región editada: $nuevoNombre', 'global', nuevoNombre, 0.0);
      print('✏️ [REGIONES] Región editada: $nuevoNombre (ID: $id)');
    }
  }

  static Future<void> borrarRegion(String id) async {
    final box = Hive.box(_regionesBoxName);
    await box.delete(id);
    await box.flush();
    await _recordTombstoneAndCloud(_regionesBoxName, id);
    await registrarAuditoriaGlobal('ELIMINAR_REGION', 'Región eliminada ID: $id', 'global', 'Región $id', 0.0);
    print('🗑️ [REGIONES] Región eliminada ID: $id');
  }

  // Zonas CRUD
  static Future<void> guardarZona(String id, String nombre, [String? regionId, String? regionNombre]) async {
    final box = Hive.box(_zonasBoxName);
    final nowIso = DateTime.now().toIso8601String();
    await box.put(id, {
      'id': id,
      'nombre': nombre,
      'regionId': regionId ?? '',
      'regionNombre': regionNombre ?? '',
      'originPlatform': _deviceOrigin,
      'originOperator': _currentOperator,
      'isSynced': false,
      'fechaCreacion': nowIso,
      'ultimaActualizacion': nowIso,
    });
    await box.flush();
    CloudSyncService.triggerSilentPush();
    await registrarAuditoriaGlobal('CREAR_ZONA', 'Zona creada: $nombre${regionNombre != null && regionNombre.isNotEmpty ? ' (Región: $regionNombre)' : ''}', 'global', nombre, 0.0);
    print('🌍 [ZONAS] Zona guardada: $nombre (ID: $id)');
  }

  static Future<void> editarZona(String id, String nuevoNombre, [String? regionId, String? regionNombre]) async {
    final box = Hive.box(_zonasBoxName);
    final existing = box.get(id);
    if (existing != null && existing is Map) {
      final nowIso = DateTime.now().toIso8601String();
      final updated = Map<String, dynamic>.from(existing);
      updated['nombre'] = nuevoNombre;
      if (regionId != null) updated['regionId'] = regionId;
      if (regionNombre != null) updated['regionNombre'] = regionNombre;
      updated['originPlatform'] = updated['originPlatform'] ?? _deviceOrigin;
      updated['originOperator'] = updated['originOperator'] ?? _currentOperator;
      updated['isSynced'] = false;
      updated['ultimaActualizacion'] = nowIso;
      await box.put(id, updated);
      await box.flush();
      CloudSyncService.triggerSilentPush();
      await registrarAuditoriaGlobal('EDITAR_ZONA', 'Zona editada: $nuevoNombre', 'global', nuevoNombre, 0.0);
      print('✏️ [ZONAS] Zona editada: $nuevoNombre (ID: $id)');
    }
  }

  static Future<void> borrarZona(String id) async {
    final box = Hive.box(_zonasBoxName);
    await box.delete(id);
    await box.flush();
    await _recordTombstoneAndCloud(_zonasBoxName, id);
    await registrarAuditoriaGlobal('ELIMINAR_ZONA', 'Zona eliminada ID: $id', 'global', 'Zona $id', 0.0);
    print('🗑️ [ZONAS] Zona eliminada ID: $id');
  }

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
    final nowIso = DateTime.now().toIso8601String();
    await box.put(id, {
      'id': id,
      'nombre': nombre,
      'descripcion': descripcion,
      'zonaId': zonaId ?? '',
      'zonaNombre': zonaNombre ?? '',
      'regionId': regionId ?? '',
      'regionNombre': regionNombre ?? '',
      'originPlatform': _deviceOrigin,
      'originOperator': _currentOperator,
      'isSynced': false,
      'fechaCreacion': nowIso,
      'ultimaActualizacion': nowIso,
    });
    await box.flush();
    CloudSyncService.triggerSilentPush();
    final detalleDep = 'Depósito creado: $nombre${zonaNombre != null && zonaNombre.isNotEmpty ? ' (Zona: $zonaNombre)' : ''}${regionNombre != null && regionNombre.isNotEmpty ? ' [Región: $regionNombre]' : ''}';
    await registrarAuditoriaGlobal('CREAR_DEPOSITO', detalleDep, 'global', nombre, 0.0);
    print('🏗️ [SEMÁFOROS] Depósito guardado: $nombre (ID: $id)');
  }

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
      final nowIso = DateTime.now().toIso8601String();
      final updated = Map<String, dynamic>.from(existing);
      updated['nombre'] = nuevoNombre;
      updated['descripcion'] = nuevaDescripcion;
      if (zonaId != null) updated['zonaId'] = zonaId;
      if (zonaNombre != null) updated['zonaNombre'] = zonaNombre;
      if (regionId != null) updated['regionId'] = regionId;
      if (regionNombre != null) updated['regionNombre'] = regionNombre;
      updated['originPlatform'] = updated['originPlatform'] ?? _deviceOrigin;
      updated['originOperator'] = updated['originOperator'] ?? _currentOperator;
      updated['isSynced'] = false;
      updated['ultimaActualizacion'] = nowIso;
      await box.put(id, updated);
      await box.flush();
      CloudSyncService.triggerSilentPush();
      await registrarAuditoriaGlobal('EDITAR_DEPOSITO', 'Depósito editado: $nuevoNombre', 'global', nuevoNombre, 0.0);
      print('✏️ [SEMÁFOROS] Depósito editado: $nuevoNombre (ID: $id)');
    }
  }

  static Future<void> borrarSemaforo(String id) async {
    final semaforosBox = Hive.box(_semaforosBoxName);
    final resourcesBox = Hive.box(_boxName);
    final historialBox = Hive.box(_historialBoxName);

    await semaforosBox.delete(id);
    await semaforosBox.flush();
    await _recordTombstoneAndCloud(_semaforosBoxName, id);

    final keysToDelete = <dynamic>[];
    for (var key in resourcesBox.keys) {
      final item = resourcesBox.get(key);
      if (item != null && item is Map && item['semaforoId']?.toString() == id) {
        keysToDelete.add(key);
      }
    }
    await resourcesBox.deleteAll(keysToDelete);
    await resourcesBox.flush();
    await _recordTombstonesForBoxAndCloud(_boxName, keysToDelete);

    final historialKeysToDelete = <dynamic>[];
    for (var key in historialBox.keys) {
      final item = historialBox.get(key);
      if (item != null && item is Map && item['semaforoId']?.toString() == id) {
        historialKeysToDelete.add(key);
      }
    }
    await historialBox.deleteAll(historialKeysToDelete);
    await historialBox.flush();
    await _recordTombstonesForBoxAndCloud(_historialBoxName, historialKeysToDelete);

    await registrarAuditoriaGlobal('ELIMINAR_DEPOSITO', 'Depósito eliminado ID: $id', 'global', 'Depósito $id', 0.0);
    print('🗑️ [SEMÁFOROS] Depósito $id eliminado junto con sus recursos e historial asociados.');
  }

  // Typed query & persistence methods for SemaforoModel, RecursoModel, MovimientoModel
  static List<SemaforoModel> getSemaforos() {
    try {
      if (!Hive.isBoxOpen(_semaforosBoxName)) return [];
      final box = Hive.box(_semaforosBoxName);

      List<String> tombstones = [];
      if (Hive.isBoxOpen(_configBoxName)) {
        final configBox = Hive.box(_configBoxName);
        final existingTombstones = configBox.get('deleted_tombstones_$_semaforosBoxName');
        if (existingTombstones is List) {
          tombstones = existingTombstones.map((e) => e.toString()).toList();
        }
      }

      final List<SemaforoModel> list = [];
      for (final key in box.keys) {
        final keyStr = key.toString();
        if (tombstones.contains(keyStr)) continue;
        final data = box.get(key);
        if (data is Map) {
          list.add(SemaforoModel.fromMap(data, keyStr));
        }
      }
      return list;
    } catch (e) {
      print('Error getting semaforos: $e');
      return [];
    }
  }

  static SemaforoModel? getSemaforoById(String id) {
    try {
      if (!Hive.isBoxOpen(_semaforosBoxName)) return null;

      if (Hive.isBoxOpen(_configBoxName)) {
        final configBox = Hive.box(_configBoxName);
        final existingTombstones = configBox.get('deleted_tombstones_$_semaforosBoxName');
        if (existingTombstones is List && existingTombstones.map((e) => e.toString()).contains(id)) {
          return null;
        }
      }

      final box = Hive.box(_semaforosBoxName);
      final data = box.get(id);
      if (data is Map) {
        return SemaforoModel.fromMap(data, id);
      }
    } catch (e) {
      print('Error getting semaforo by id $id: $e');
    }
    return null;
  }

  static Future<void> guardarSemaforoModel(SemaforoModel model) async {
    final box = Hive.box(_semaforosBoxName);
    final map = model.toMap();
    map['originPlatform'] = map['originPlatform'] ?? _deviceOrigin;
    map['originOperator'] = map['originOperator'] ?? _currentOperator;
    await box.put(model.id, map);
    await box.flush();
    CloudSyncService.triggerSilentPush();
  }

  static List<RecursoModel> getRecursosPorSemaforo(String semaforoId) {
    try {
      if (!Hive.isBoxOpen(_boxName)) return [];
      final box = Hive.box(_boxName);

      List<String> tombstones = [];
      if (Hive.isBoxOpen(_configBoxName)) {
        final configBox = Hive.box(_configBoxName);
        final existingTombstones = configBox.get('deleted_tombstones_$_boxName');
        if (existingTombstones is List) {
          tombstones = existingTombstones.map((e) => e.toString()).toList();
        }
      }

      final List<RecursoModel> list = [];
      for (final key in box.keys) {
        final keyStr = key.toString();
        if (tombstones.contains(keyStr)) continue;
        final data = box.get(key);
        if (data is Map) {
          final recurso = RecursoModel.fromMap(data, keyStr);
          if (recurso.semaforoId == semaforoId) {
            list.add(recurso);
          }
        }
      }
      return list;
    } catch (e) {
      print('Error getting recursos por semaforo $semaforoId: $e');
      return [];
    }
  }

  static List<MovimientoModel> getMovimientos({String? semaforoId}) {
    try {
      if (!Hive.isBoxOpen(_historialBoxName)) return [];
      final box = Hive.box(_historialBoxName);

      List<String> tombstones = [];
      if (Hive.isBoxOpen(_configBoxName)) {
        final configBox = Hive.box(_configBoxName);
        final existingTombstones = configBox.get('deleted_tombstones_$_historialBoxName');
        if (existingTombstones is List) {
          tombstones = existingTombstones.map((e) => e.toString()).toList();
        }
      }

      final List<MovimientoModel> list = [];
      for (final key in box.keys) {
        final keyStr = key.toString();
        if (tombstones.contains(keyStr)) continue;
        final data = box.get(key);
        if (data is Map) {
          final movimiento = MovimientoModel.fromMap(data, keyStr);
          if (semaforoId == null || semaforoId.isEmpty || movimiento.semaforoId == semaforoId) {
            list.add(movimiento);
          }
        }
      }
      return list;
    } catch (e) {
      print('Error getting movimientos: $e');
      return [];
    }
  }

  static Future<void> registrarMovimientoModel(MovimientoModel model) async {
    final box = Hive.box(_historialBoxName);
    final map = model.toMap();
    map['originPlatform'] = map['originPlatform'] ?? _deviceOrigin;
    map['originOperator'] = map['originOperator'] ?? _currentOperator;
    await box.put(model.id, map);
    await box.flush();
    CloudSyncService.triggerSilentPush();
  }

  static Future<void> guardarDonante(String nombre, String tipo) async {
    final box = Hive.box(_donantesBoxName);
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    final nowIso = DateTime.now().toIso8601String();
    await box.put(id, {
      'id': id,
      'nombre': nombre,
      'tipo': tipo,
      'originPlatform': _deviceOrigin,
      'originOperator': _currentOperator,
      'isSynced': false,
      'fechaCreacion': nowIso,
      'ultimaActualizacion': nowIso,
    });
    await box.flush();
    CloudSyncService.triggerSilentPush();
    await registrarAuditoriaGlobal('CREAR_DONANTE', 'Donante registrado: $nombre ($tipo)', 'global', nombre, 0.0);
    print('🤝 [DONANTES] Donante guardado: $nombre ($tipo)');
  }

  static Future<void> borrarDonante(String id) async {
    final box = Hive.box(_donantesBoxName);
    await box.delete(id);
    await box.flush();
    await _recordTombstoneAndCloud(_donantesBoxName, id);
  }

  static Future<void> resetDonantes() async {
    final box = Hive.box(_donantesBoxName);
    final keys = box.keys.toList();
    await box.clear();
    await box.flush();
    await _recordTombstonesForBoxAndCloud(_donantesBoxName, keys);
  }

  static Future<void> resetZonasYRegiones() async {
    final zonasBox = Hive.box(_zonasBoxName);
    final regionesBox = Hive.box(_regionesBoxName);
    final zonaKeys = zonasBox.keys.toList();
    final regionKeys = regionesBox.keys.toList();
    await zonasBox.clear();
    await regionesBox.clear();
    await zonasBox.flush();
    await regionesBox.flush();
    await _recordTombstonesForBoxAndCloud(_zonasBoxName, zonaKeys);
    await _recordTombstonesForBoxAndCloud(_regionesBoxName, regionKeys);
  }

  static Future<void> borrarRecursoItem(dynamic key) async {
    final box = Hive.box(_boxName);
    await box.delete(key);
    await box.flush();
    await _recordTombstoneAndCloud(_boxName, key.toString());
  }

  static Future<void> guardarUsuario(String username, String password, String secret2FA) async {
    final box = Hive.box(_usuariosBoxName);
    final nowIso = DateTime.now().toIso8601String();
    await box.put(username, {
      'username': username,
      'password': password,
      'secret2FA': secret2FA,
      'estadoActivo': true,
      'originPlatform': _deviceOrigin,
      'originOperator': _currentOperator,
      'isSynced': false,
      'fechaAlta': nowIso,
      'ultimaActualizacion': nowIso,
    });
    await box.flush();
    CloudSyncService.triggerSilentPush();
    await registrarAuditoriaGlobal('REGISTRAR_GESTOR', 'Gestor registrado: $username', 'global', username, 0.0);
    print('👤 [USUARIOS] Usuario guardado: $username (2FA Secret: $secret2FA, Activo: true)');
  }

  static Future<void> revocarDispositivo(String username) async {
    final box = Hive.box(_usuariosBoxName);
    final existing = box.get(username);
    if (existing != null && existing is Map) {
      final nowIso = DateTime.now().toIso8601String();
      final updated = Map<String, dynamic>.from(existing);
      updated['estadoActivo'] = false;
      updated['originPlatform'] = updated['originPlatform'] ?? _deviceOrigin;
      updated['originOperator'] = updated['originOperator'] ?? _currentOperator;
      updated['isSynced'] = false;
      updated['ultimaActualizacion'] = nowIso;
      await box.put(username, updated);
      await box.flush();
      CloudSyncService.triggerSilentPush();
      await registrarAuditoriaGlobal('REVOCAR_GESTOR', 'Acceso revocado al gestor: $username', 'global', username, 0.0);
      print('🚫 [SEGURIDAD] Dispositivo/Usuario revocado: $username');
    }
  }

  static Future<void> registrarMovimiento(
    String semaforoId,
    String tipo,
    String producto,
    double cantidad,
    String detalle, [
    String? operadorNombreParam,
    String? operadorIdParam,
    String unidadMedida = 'Unidades',
    String motivoEgreso = 'consumo_comedor',
    String? tipoComida,
  ]) async {
    final runtimeOperator = _currentOperator;
    final operadorNombre = runtimeOperator == 'Sistema' ? (operadorNombreParam ?? 'Sistema') : runtimeOperator;
    final operadorId = operadorNombre;

    final box = Hive.box(_historialBoxName);
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    
    int platosPrincipales = 0;
    int meriendasDesayunos = 0;
    final nowIso = DateTime.now().toIso8601String();
    final effectiveTipoComida = (motivoEgreso == 'donacion_externa')
        ? null
        : (tipoComida != null && tipoComida.isNotEmpty
            ? tipoComida
            : RacionesService.obtenerTipoComidaPorHora());

    if (tipo == 'EGRESO') {
      final raciones = RacionesService.calcularRacionesEgreso(
        producto,
        cantidad,
        unidadMedida,
        nowIso,
        motivoEgreso: motivoEgreso,
        tipoComida: effectiveTipoComida,
      );
      platosPrincipales = raciones['platosPrincipales'] ?? 0;
      meriendasDesayunos = raciones['meriendasDesayunos'] ?? 0;
    }

    await box.put(id, {
      'id': id,
      'semaforoId': semaforoId,
      'tipo': tipo,
      'producto': producto,
      'cantidad': cantidad,
      'detalle': detalle,
      'operador_nombre': operadorNombre,
      'operador_id': operadorId,
      'operador': operadorNombre,
      'unidad_medida': unidadMedida,
      'motivoEgreso': motivoEgreso,
      'tipoComida': effectiveTipoComida,
      'racionesPlatosPrincipales': platosPrincipales,
      'racionesMeriendasDesayunos': meriendasDesayunos,
      'originPlatform': _deviceOrigin,
      'originOperator': operadorNombre,
      'isSynced': false,
      'fecha': nowIso,
      'ultimaActualizacion': nowIso,
    });
    await box.flush();
    CloudSyncService.triggerSilentPush();
    print('📖 [HISTORIAL] Movimiento registrado: $tipo - $producto ($cantidad $unidadMedida) [Operador: $operadorNombre, Detalle: $detalle]');
  }

  static String obtenerAbreviaturaUnidad(String rawUnidad) {
    return switch (rawUnidad) {
      'Kilogramos (kg)' => 'kg',
      'Litros (L)' => 'L',
      'Pares' => 'pares',
      _ => rawUnidad.toLowerCase().contains('kg') ? 'kg' : rawUnidad.toLowerCase().contains('litr') ? 'L' : rawUnidad.toLowerCase().contains('par') ? 'pares' : 'un.',
    };
  }

  static String formatCantidad(double cantidad, String unidad) {
    final lower = unidad.toLowerCase();
    final isKgOrLitros = lower.contains('kg') || lower.contains('litr') || lower.contains('kilogramos') || lower.contains('litros');
    if (isKgOrLitros) {
      return cantidad.toStringAsFixed(1);
    } else {
      return cantidad.round().toString();
    }
  }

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

    final runtimeOperator = _currentOperator;
    final operadorNombre = runtimeOperator == 'Sistema' ? (operadorNombreParam ?? 'Sistema') : runtimeOperator;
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
        final itemUnidad = item['unidad_medida']?.toString() ?? item['unidad']?.toString() ?? 'Unidades';

        if (itemSemaforoId == semaforoId && itemName == normalizedNombre && itemUnidad == normalizedUnidad) {
          existingKey = key;
          existingData = Map<dynamic, dynamic>.from(item);
          break;
        }
      }
    }

    final suffix = obtenerAbreviaturaUnidad(normalizedUnidad);
    final nowIso = DateTime.now().toIso8601String();

    if (existingKey != null && existingData != null) {
      final currentCantidad = (existingData['cantidad'] as num?)?.toDouble() ?? 0.0;
      final newCantidad = currentCantidad + normalizedCantidad;

      existingData['cantidad'] = newCantidad;
      existingData['donanteNombre'] = donanteNombre;
      existingData['operador_nombre'] = operadorNombre;
      existingData['operador_id'] = operadorId;
      existingData['operador'] = operadorNombre;
      existingData['originPlatform'] = existingData['originPlatform'] ?? _deviceOrigin;
      existingData['originOperator'] = existingData['originOperator'] ?? operadorNombre;
      existingData['isSynced'] = false;
      existingData['fechaIngreso'] = nowIso;
      existingData['ultimaActualizacion'] = nowIso;
      existingData['unidad'] = normalizedUnidad;
      existingData['unidad_medida'] = normalizedUnidad;
      if (categoria.isNotEmpty) {
        existingData['categoria'] = categoria;
      }

      await box.put(existingKey, existingData);
      await box.flush();
      CloudSyncService.triggerSilentPush();

      final detalleIngreso = 'Ingreso de ${formatCantidad(normalizedCantidad, normalizedUnidad)} $suffix de $nombre (Donante: $donanteNombre) [Acumulado].';
      await registrarMovimiento(semaforoId, 'INGRESO', nombre, normalizedCantidad, detalleIngreso, operadorNombre, operadorId, normalizedUnidad);
    } else {
      final id = DateTime.now().millisecondsSinceEpoch.toString();

      await box.put(id, {
        'nombre': nombre,
        'cantidad': normalizedCantidad,
        'categoria': categoria,
        'semaforoId': semaforoId,
        'donanteNombre': donanteNombre,
        'unidad_medida': normalizedUnidad,
        'unidad': normalizedUnidad,
        'operador_nombre': operadorNombre,
        'operador_id': operadorId,
        'operador': operadorNombre,
        'originPlatform': _deviceOrigin,
        'originOperator': operadorNombre,
        'isSynced': false,
        'fechaIngreso': nowIso,
        'ultimaActualizacion': nowIso,
      });
      await box.flush();
      CloudSyncService.triggerSilentPush();

      final detalleIngreso = 'Ingreso de ${formatCantidad(normalizedCantidad, normalizedUnidad)} $suffix de $nombre (Donante: $donanteNombre).';
      await registrarMovimiento(semaforoId, 'INGRESO', nombre, normalizedCantidad, detalleIngreso, operadorNombre, operadorId, normalizedUnidad);
    }
  }

  static Future<void> guardarTema(bool isDark) async {
    final box = Hive.box(_configBoxName);
    await box.put('is_dark_mode', isDark);
    await box.flush();
  }

  static bool obtenerTema() {
    final box = Hive.box(_configBoxName);
    final value = box.get('is_dark_mode');
    if (value is bool) {
      return value;
    }
    return false;
  }

  static Future<void> realizarCierreYReseteo() async {
    final resourcesBox = Hive.box(_boxName);
    final semaforosBox = Hive.box(_semaforosBoxName);
    final donantesBox = Hive.box(_donantesBoxName);
    final zonasBox = Hive.box(_zonasBoxName);
    final regionesBox = Hive.box(_regionesBoxName);
    final historialBox = Hive.box(_historialBoxName);

    await _recordTombstonesForBoxAndCloud(_boxName, resourcesBox.keys);
    await _recordTombstonesForBoxAndCloud(_semaforosBoxName, semaforosBox.keys);
    await _recordTombstonesForBoxAndCloud(_donantesBoxName, donantesBox.keys);
    await _recordTombstonesForBoxAndCloud(_zonasBoxName, zonasBox.keys);
    await _recordTombstonesForBoxAndCloud(_regionesBoxName, regionesBox.keys);
    await _recordTombstonesForBoxAndCloud(_historialBoxName, historialBox.keys);

    await resourcesBox.clear();
    await semaforosBox.clear();
    await donantesBox.clear();
    await zonasBox.clear();
    await regionesBox.clear();

    await resourcesBox.flush();
    await semaforosBox.flush();
    await donantesBox.flush();
    await zonasBox.flush();
    await regionesBox.flush();
    await historialBox.flush();
  }
}
