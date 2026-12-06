import 'dart:convert';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CloudSyncService {
  static const String _projectRef = 'loyjjhalzgjpdcaytqsy';
  static const String _supabaseUrl = 'https://' + _projectRef + '.supabase.co';
  static const String _supabaseAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxveWpqaGFsemdqcGRjYXl0cXN5Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTY1MDMwODUsImV4cCI6MjExMjA3OTA4NX0.4NSAJGaoQ2Ho6lNyHL9Jasskox81Dqlrf4ZMoabkq3w';

  static const List<String> _syncBoxes = [
    'abasto_local_storage',
    'abasto_semaforos_storage',
    'abasto_donantes_storage',
    'abasto_historial_storage',
    'abasto_usuarios_storage',
    'abasto_zonas_storage',
    'abasto_regiones_storage',
  ];

  static bool _initialized = false;

  static Future<void> init() async {
    if (_initialized) return;
    try {
      await Supabase.initialize(
        url: _supabaseUrl,
        anonKey: _supabaseAnonKey,
      );
      _initialized = true;
    } catch (_) {
      // Si falla por falta de red, continúa en modo offline
    }
  }

  static dynamic _sanitizeForJson(dynamic value) {
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), _sanitizeForJson(v)));
    } else if (value is List) {
      return value.map(_sanitizeForJson).toList();
    }
    return value;
  }

  /// Descarga datos de la nube y los fusiona con Hive local
  static Future<bool> pullFromCloud() async {
    try {
      if (!_initialized) await init();
      final client = Supabase.instance.client;
      final response = await client
          .from('abasto_sync')
          .select('box_name, data')
          .timeout(const Duration(seconds: 5));

      for (final row in response) {
        final boxName = row['box_name']?.toString();
        final rawData = row['data'];
        if (boxName != null && _syncBoxes.contains(boxName) && rawData is Map) {
          final box = Hive.box(boxName);
          for (final entry in rawData.entries) {
            await box.put(entry.key.toString(), entry.value);
          }
          await box.flush();
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Sube el estado actual de todas las cajas de Hive a la nube
  static Future<bool> pushToCloud() async {
    try {
      if (!_initialized) await init();
      final client = Supabase.instance.client;
      final nowIso = DateTime.now().toIso8601String();

      for (final boxName in _syncBoxes) {
        final box = Hive.box(boxName);
        final Map<String, dynamic> mapData = {};
        for (final key in box.keys) {
          mapData[key.toString()] = _sanitizeForJson(box.get(key));
        }
        final cleanJson = jsonDecode(jsonEncode(mapData));
        await client.from('abasto_sync').upsert({
          'box_name': boxName,
          'data': cleanJson,
          'updated_at': nowIso,
        }).timeout(const Duration(seconds: 6));
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Sincronización completa bidireccional (descarga novedades y luego sube estado combinado)
  static Future<bool> syncAll() async { final pushed = await pushToCloud(); if (!pushed) return false; return await pullFromCloud(); }
}



