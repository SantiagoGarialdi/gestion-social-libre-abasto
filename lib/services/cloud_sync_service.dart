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
  static String? lastError;
  static DateTime? _lastCheckedRemoteMaxUpdatedAt;

  static Future<void> _updateLastCloudSyncTime() async {
    try {
      if (!Hive.isBoxOpen('abasto_config_storage')) {
        await Hive.openBox('abasto_config_storage');
      }
      final configBox = Hive.box('abasto_config_storage');
      await configBox.put('last_cloud_sync_at', DateTime.now().toUtc().toIso8601String());
      await configBox.flush();
    } catch (_) {}
  }

  static Future<bool> hasRemoteUpdates() async {
    keepAlivePing();
    if (!await _ensureInitialized()) return false;
    try {
      final client = Supabase.instance.client;
      final response = await client
          .from('abasto_items')
          .select('updated_at')
          .order('updated_at', ascending: false)
          .limit(1)
          .timeout(const Duration(seconds: 6));

      if (response is List && response.isNotEmpty) {
        final latestStr = response.first['updated_at']?.toString();
        if (latestStr != null) {
          final remoteDt = DateTime.tryParse(latestStr)?.toUtc();
          if (remoteDt != null) {
            DateTime? lastCloudSyncAt;
            try {
              if (!Hive.isBoxOpen('abasto_config_storage')) {
                await Hive.openBox('abasto_config_storage');
              }
              final configBox = Hive.box('abasto_config_storage');
              final lastSyncStr = configBox.get('last_cloud_sync_at')?.toString();
              if (lastSyncStr != null) {
                lastCloudSyncAt = DateTime.tryParse(lastSyncStr)?.toUtc();
              }
            } catch (_) {}

            if (lastCloudSyncAt == null) {
              if (_lastCheckedRemoteMaxUpdatedAt == null) {
                _lastCheckedRemoteMaxUpdatedAt = remoteDt;
                return false;
              }
              return remoteDt.isAfter(_lastCheckedRemoteMaxUpdatedAt!);
            } else {
              return remoteDt.isAfter(lastCloudSyncAt);
            }
          }
        }
      }
    } catch (e) {
      print('Error hasRemoteUpdates: $e');
    }
    return false;
  }

  static Future<bool> _ensureInitialized() async {
    if (_initialized) return true;
    try {
      // ignore: unnecessary_statements
      Supabase.instance.client;
      _initialized = true;
      return true;
    } catch (_) {}

    try {
      await Supabase.initialize(
        url: _supabaseUrl,
        anonKey: _supabaseAnonKey,
        authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      );
      _initialized = true;
      return true;
    } catch (e) {
      if (e.toString().contains('already been initialized')) {
        _initialized = true;
        return true;
      }
      lastError = e.toString();
      _initialized = false;
      return false;
    }
  }

  static Future<void> init() async {
    await _ensureInitialized();
  }

  /// Lightweight fire-and-forget ping to keep Supabase Free Tier active
  static void keepAlivePing() {
    Future.microtask(() async {
      if (!await _ensureInitialized()) return;
      try {
        final client = Supabase.instance.client;
        await client
            .from('abasto_items')
            .select('item_id')
            .limit(1)
            .timeout(const Duration(seconds: 4));
      } catch (_) {
        // Silently ignore network failures for offline continuity
      }
    });
  }

  static dynamic _sanitizeForJson(dynamic value) {
    if (value is Map) {
      final sanitized = <String, dynamic>{};
      value.forEach((k, v) {
        final keyStr = k.toString();
        if (keyStr != 'isSynced') {
          sanitized[keyStr] = _sanitizeForJson(v);
        }
      });
      return sanitized;
    } else if (value is List) {
      return value.map(_sanitizeForJson).toList();
    } else if (value is DateTime) {
      return value.toUtc().toIso8601String();
    }
    return value;
  }

  static DateTime _extractTimestamp(dynamic item) {
    if (item is Map) {
      for (final key in ['updated_at', 'ultimaActualizacion', 'fecha', 'fechaCreacion', 'fechaAlta', 'fechaIngreso']) {
        final val = item[key];
        if (val != null) {
          final dt = DateTime.tryParse(val.toString());
          if (dt != null) return dt.toUtc();
        }
      }
    }
    return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  }

  /// Granular pull from Supabase `public.abasto_items` with conflict resolution
  static Future<bool> pullFromCloud() async {
    keepAlivePing();
    if (!await _ensureInitialized()) return false;
    try {
      final client = Supabase.instance.client;
      final response = await client
          .from('abasto_items')
          .select('box_name, item_id, payload, deleted, updated_at')
          .timeout(const Duration(seconds: 10));

      DateTime? maxRemoteDt;
      for (final row in response) {
        final updatedAtStr = row['updated_at']?.toString();
        final dt = DateTime.tryParse(updatedAtStr ?? '')?.toUtc();
        if (dt != null) {
          if (maxRemoteDt == null || dt.isAfter(maxRemoteDt)) {
            maxRemoteDt = dt;
          }
        }
      }
      if (maxRemoteDt != null) {
        _lastCheckedRemoteMaxUpdatedAt = maxRemoteDt;
      }

      final touchedBoxes = <String>{};

      for (final row in response) {
        final boxName = row['box_name']?.toString();
        final itemId = row['item_id']?.toString();
        if (boxName == null || itemId == null || !_syncBoxes.contains(boxName)) continue;

        if (!Hive.isBoxOpen(boxName)) {
          await Hive.openBox(boxName);
        }
        final box = Hive.box(boxName);
        touchedBoxes.add(boxName);

        final intKey = int.tryParse(itemId);
        final localRecord = box.get(itemId) ?? (intKey != null ? box.get(intKey) : null);
        final remoteDeleted = row['deleted'] == true;
        final remoteUpdatedAtStr = row['updated_at']?.toString();
        final remoteDt = DateTime.tryParse(remoteUpdatedAtStr ?? '')?.toUtc() ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
        final localDt = _extractTimestamp(localRecord);
        final bool isLocalUnsynced = localRecord is Map && localRecord['isSynced'] != true;

        if (remoteDeleted) {
          if (!(isLocalUnsynced && localDt.isAfter(remoteDt))) {
            await box.delete(itemId);
            if (intKey != null) {
              await box.delete(intKey);
            }
          }
        } else {
          final payload = row['payload'];
          final localMap = localRecord is Map ? localRecord : null;
          final isSyncedVal = localMap != null ? localMap['isSynced'] : null;
          if (localRecord == null || isSyncedVal != false || remoteDt.isAfter(localDt)) {
            final Map<String, dynamic> dataToWrite = payload is Map
                ? Map<String, dynamic>.from(payload)
                : {'payload': payload};
            dataToWrite['isSynced'] = true;
            dataToWrite['id'] = itemId;
            
            await box.delete(itemId);
            if (intKey != null) {
              await box.delete(intKey);
            }
            await box.put(itemId, dataToWrite);
          }
        }
      }

      for (final boxName in touchedBoxes) {
        if (Hive.isBoxOpen(boxName)) {
          await Hive.box(boxName).flush();
        }
      }
      await _updateLastCloudSyncTime();
      return true;
    } catch (e) {
      print('Error pullFromCloud: $e');
      return false;
    }
  }

  /// Granular push to Supabase `public.abasto_items`
  static Future<bool> pushToCloud({bool forceAll = false}) async {
    keepAlivePing();
    lastError = null;
    if (!await _ensureInitialized()) return false;
    bool hasError = false;
    try {
      final client = Supabase.instance.client;
      if (!Hive.isBoxOpen('abasto_config_storage')) {
        await Hive.openBox('abasto_config_storage');
      }
      final configBox = Hive.box('abasto_config_storage');

      for (final boxName in _syncBoxes) {
        // Push pending tombstones stored in abasto_config_storage under deleted_tombstones_<boxName>
        final tombstoneKey = 'deleted_tombstones_$boxName';
        final pendingTombstones = configBox.get(tombstoneKey);
        if (pendingTombstones is List && pendingTombstones.isNotEmpty) {
          final tombstoneIds = pendingTombstones.map((e) => e.toString()).toList();
          final nowIso = DateTime.now().toUtc().toIso8601String();
          for (final itemId in tombstoneIds) {
            try {
              await client.from('abasto_items').upsert({
                'box_name': boxName,
                'item_id': itemId,
                'payload': {},
                'deleted': true,
                'updated_at': nowIso,
              }, onConflict: 'box_name,item_id').timeout(const Duration(seconds: 5));
            } catch (e) {
              print('Error pushing tombstone $boxName:$itemId: $e');
            }
          }
          await configBox.delete(tombstoneKey);
          await configBox.flush();
        }

        if (!Hive.isBoxOpen(boxName)) {
          await Hive.openBox(boxName);
        }
        final box = Hive.box(boxName);

        final batchList = <Map<String, dynamic>>[];
        final recordKeys = <String>[];

        for (final key in box.keys) {
          final record = box.get(key);
          if (record is Map) {
            final isSynced = record['isSynced'] == true;
            if (!forceAll && isSynced) continue;

            final itemId = key.toString();
            final payloadMap = Map<String, dynamic>.from(record);
            final cleanPayload = _sanitizeForJson(payloadMap);
            final updatedAt = _extractTimestamp(record);
            final updatedAtStr = updatedAt.year > 1970 
                ? updatedAt.toIso8601String() 
                : DateTime.now().toUtc().toIso8601String();

            batchList.add({
              'box_name': boxName,
              'item_id': itemId,
              'payload': cleanPayload,
              'deleted': false,
              'updated_at': updatedAtStr,
            });
            recordKeys.add(itemId);
          }
        }

        if (batchList.isEmpty) continue;

        try {
          await client.from('abasto_items').upsert(
            batchList,
            onConflict: 'box_name,item_id',
          ).timeout(const Duration(seconds: 8));

          for (final itemId in recordKeys) {
            final record = box.get(itemId);
            if (record is Map) {
              final updatedLocal = Map<String, dynamic>.from(record);
              updatedLocal['isSynced'] = true;
              await box.put(itemId, updatedLocal);
            }
          }
        } catch (batchError) {
          hasError = true;
          for (int i = 0; i < batchList.length; i++) {
            final itemRow = batchList[i];
            final itemId = recordKeys[i];
            try {
              await client.from('abasto_items').upsert(
                itemRow,
                onConflict: 'box_name,item_id',
              ).timeout(const Duration(seconds: 5));

              final record = box.get(itemId);
              if (record is Map) {
                final updatedLocal = Map<String, dynamic>.from(record);
                updatedLocal['isSynced'] = true;
                await box.put(itemId, updatedLocal);
              }
            } catch (itemError) {
              lastError = '$boxName:$itemId';
              print('Error pushing item $boxName:$itemId: $itemError');
            }
          }
        }
        await box.flush();
      }
      await _updateLastCloudSyncTime();
      return lastError == null && !hasError;
    } catch (e) {
      lastError = e.toString();
      print('Error pushToCloud: $e');
      return false;
    }
  }

  /// Sincronización completa bidireccional
  static Future<bool> syncAll() async {
    final pulled = await pullFromCloud();
    final pushed = await pushToCloud();
    return pulled || pushed;
  }

  // Métodos de compatibilidad / alias
  static Future<bool> pullRemoteRecords() => pullFromCloud();
  static Future<bool> pushPendingRecords() => pushToCloud();

  static Future<void> recordTombstone(String boxName, String itemId) async {
    if (!await _ensureInitialized()) return;
    try {
      final client = Supabase.instance.client;
      final nowIso = DateTime.now().toUtc().toIso8601String();
      await client.from('abasto_items').upsert({
        'box_name': boxName,
        'item_id': itemId,
        'payload': {},
        'deleted': true,
        'updated_at': nowIso,
      }, onConflict: 'box_name,item_id').timeout(const Duration(seconds: 6));
    } catch (e) {
      print('Error recordTombstone: $e');
    }
  }

  static Future<void> recordTombstonesForBox(String boxName, Iterable<dynamic> itemIds) async {
    if (!await _ensureInitialized()) return;
    try {
      final client = Supabase.instance.client;
      final nowIso = DateTime.now().toUtc().toIso8601String();
      for (final id in itemIds) {
        if (id == null) continue;
        await client.from('abasto_items').upsert({
          'box_name': boxName,
          'item_id': id.toString(),
          'payload': {},
          'deleted': true,
          'updated_at': nowIso,
        }, onConflict: 'box_name,item_id').timeout(const Duration(seconds: 6));
      }
    } catch (e) {
      print('Error recordTombstonesForBox: $e');
    }
  }

  static void triggerSilentPush() {
    Future.microtask(() async {
      try {
        await pushToCloud();
      } catch (_) {}
    });
  }
}
