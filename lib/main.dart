import 'services/cloud_sync_service.dart';
// Copyright (c) 2026 Santiago Garialdi. All Rights Reserved. DNDA Argentina Registered.
// Community & non-profit use licensed under GNU AGPLv3 (see LICENSE file).
// Commercial, cloud & ESG/RSE data services require separate Commercial License (see NOTICE file).
// Unauthorized commercial exploitation or network deployment without full source disclosure is prohibited.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_web_plugins/url_strategy.dart';
import 'services/storage_service.dart';
import 'screens/formulario_screen.dart';
import 'screens/login_screen.dart';
import 'widgets/admin_gestion_dialogs.dart';
import 'widgets/operaciones_dialogs.dart';

String getBaseOrigin() {
  final base = Uri.base;
  final host = base.host;
  if (host == 'localhost' || host == '127.0.0.1' || host == '192.168.1.194') {
    return 'http://192-168-1-194.sslip.io:${base.port}';
  }
  return base.origin;
}

String? getTokenParam() {
  final uri = Uri.base;
  var token = uri.queryParameters['t'] ?? uri.queryParameters['token'];
  if (token == null || token.isEmpty) {
    try {
      final fragment = uri.fragment;
      if (fragment.isNotEmpty) {
        final fragUri = Uri.parse(fragment.startsWith('/') ? 'http://localhost$fragment' : 'http://localhost/$fragment');
        token = fragUri.queryParameters['t'] ?? fragUri.queryParameters['token'];
      }
    } catch (_) {}
  }
  return token;
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrlStrategy();
  await StorageService.init();
  await CloudSyncService.init();

  final configBox = Hive.box('abasto_config_storage');
  final bool alreadyMigrated = configBox.get('abasto_legacy_migrated_v1') == true;
  if (!alreadyMigrated) {
    await CloudSyncService.pushToCloud(forceAll: true);
    await configBox.put('abasto_legacy_migrated_v1', true);
    await configBox.flush();
  }

  await CloudSyncService.pullFromCloud();
  for (final boxName in [
    'abasto_local_storage',
    'abasto_semaforos_storage',
    'abasto_donantes_storage',
    'abasto_historial_storage',
    'abasto_usuarios_storage',
    'abasto_zonas_storage',
    'abasto_regiones_storage',
  ]) {
    if (Hive.isBoxOpen(boxName)) {
      await Hive.box(boxName).flush();
    }
  }

  try {
    final tokenParam = getTokenParam();
    if (tokenParam != null && tokenParam.isNotEmpty) {
      try {
        final plaintext = decryptPayload(tokenParam);
        final parts = plaintext.split('|');
        if (parts.length == 2) {
          final user = parts[0];
          final seed = parts[1];
          final configBox = Hive.box('abasto_config_storage');
          configBox.put('seed_$user', seed);
          configBox.put('totp_secret_seed', seed);
          configBox.put('active_operator_name', user);
          configBox.put('current_logged_operator', user);
          configBox.put('is_linked', false);
          configBox.flush();

          final usuariosBox = Hive.box('abasto_usuarios_storage');
          final nowIso = DateTime.now().toIso8601String();
          usuariosBox.put(user, {
            'username': user,
            'password': '',
            'secret2FA': seed,
            'estadoActivo': true,
            'isSynced': false,
            'fechaAlta': nowIso,
            'ultimaActualizacion': nowIso,
          });
          usuariosBox.flush();
        }
      } catch (decryptionError) {
        StorageService.registrarAuditoriaGlobal(
          'ERROR_CIFRADO_TOKEN_GLOBAL',
          'Decryption or payload corruption failed for token: $tokenParam',
          'global',
          'TokenError',
          0.0,
        );
      }
    }
  } catch (e) {
    // ignore
  }

  runApp(const AbastoApp());
}

class AbastoApp extends StatefulWidget {
  const AbastoApp({super.key});

  @override
  State<AbastoApp> createState() => _AbastoAppState();
}

class _AbastoAppState extends State<AbastoApp> {
    bool _isDarkMode = false;
  bool _isSyncing = false; int _syncVersion = 0;
  String? _currentUsuarioLogueado;
  bool _hasRemoteUpdates = false;
  bool get _isAdmin => Hive.box('abasto_config_storage').get('current_logged_operator')?.toString().trim().toLowerCase() == 'admin';

  String? _semaforoSeleccionadoId;

  Future<void> _sincronizarConNube(BuildContext context) async {
    if (_isSyncing) return;
    setState(() => _isSyncing = true);
    final previousSemaforoId = _semaforoSeleccionadoId;
    final ok = await CloudSyncService.syncAll();
    if (mounted) {
      final semaforosBox = Hive.box('abasto_semaforos_storage');
      final keys = semaforosBox.keys.toList();
      if (keys.isNotEmpty) {
        if (previousSemaforoId != null && keys.contains(previousSemaforoId)) {
          _semaforoSeleccionadoId = previousSemaforoId;
        } else {
          _semaforoSeleccionadoId = keys.first.toString();
        }
      } else {
        _semaforoSeleccionadoId = null;
      }
      setState(() {
        _isSyncing = false;
        _syncVersion++;
      });
      final errorMsg = CloudSyncService.lastError;
      final message = ok && errorMsg == null
          ? 'Sincronización con la nube completada.'
          : (errorMsg != null
              ? 'Sincronización parcial: $errorMsg'
              : 'Sin conexión o error parcial. Datos en caché local.');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: ok && errorMsg == null ? Colors.green : Colors.orange.shade800,
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _isDarkMode = StorageService.obtenerTema();
  }

  Future<void> _toggleTheme() async {
    setState(() {
      _isDarkMode = !_isDarkMode;
    });
    await StorageService.guardarTema(_isDarkMode);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Abasto',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.light,
        primarySwatch: Colors.orange,
        scaffoldBackgroundColor: Colors.white,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.orange,
          foregroundColor: Colors.white,
        ),
      ),
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        primarySwatch: Colors.orange,
        scaffoldBackgroundColor: const Color(0xFF121212),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF1F1F1F),
          foregroundColor: Colors.orange,
        ),
      ),
      themeMode: _isDarkMode ? ThemeMode.dark : ThemeMode.light,
      home: Builder(builder: (context) => Scaffold(
        appBar: AppBar(
          title: ValueListenableBuilder<Box>(
            valueListenable: Hive.box('abasto_config_storage').listenable(),
            builder: (context, configBox, _) {
              final activeOp = configBox.get('current_logged_operator')?.toString() ?? _currentUsuarioLogueado ?? 'Invitado';
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Gestión Social Libre',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                      color: _isDarkMode ? Colors.orange : Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Operador: $activeOp',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _isDarkMode ? Colors.orangeAccent : Colors.orange.shade100,
                    ),
                  ),
                ],
              );
            },
          ),
          elevation: 2,
          actions: [
                        if (_currentUsuarioLogueado != null) ...[
              IconButton(
                icon: _isSyncing
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.cloud_sync_rounded),
                tooltip: 'Sincronizar con la Nube',
                onPressed: _isSyncing ? null : () => _sincronizarConNube(context),
              ),
              if (_isAdmin && _hasRemoteUpdates && !_isSyncing)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    backgroundColor: Colors.amber.shade700,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  icon: const Icon(Icons.notifications_active, size: 16),
                  label: const Text('Novedades', style: TextStyle(fontSize: 12)),
                  onPressed: () async {
                    setState(() {
                      _hasRemoteUpdates = false;
                    });
                    await _sincronizarConNube(context);
                  },
                ),
              ValueListenableBuilder<Box>(
                valueListenable: Hive.box('abasto_config_storage').listenable(),
                builder: (context, configBox, _) {
                  final currentOp = configBox.get('current_logged_operator')?.toString().trim().toLowerCase() ?? _currentUsuarioLogueado?.trim().toLowerCase() ?? '';
                  if (currentOp == 'admin') {
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.admin_panel_settings_rounded),
                          tooltip: 'Gestión de Usuarios (2FA)',
                          onPressed: () => AdminGestionDialogs.mostrarDialogoGestionUsuarios(context),
                        ),
                        IconButton(
                          icon: const Icon(Icons.picture_as_pdf_rounded),
                          tooltip: 'Informe PDF y Cierre de Período',
                          onPressed: () => AdminGestionDialogs.mostrarDialogoCierreYReporte(context, onStateChanged: () => setState(() => _syncVersion++)),
                        ),
                      ],
                    );
                  }
                  return const SizedBox.shrink();
                },
              ),
              IconButton(
                icon: const Icon(Icons.map_rounded),
                tooltip: 'Regiones y Zonas',
                onPressed: () => AdminGestionDialogs.mostrarDialogoGestionRegionesYZonas(context),
              ),
              IconButton(
                icon: const Icon(Icons.people_rounded),
                tooltip: 'Gestionar Donantes',
                onPressed: () => AdminGestionDialogs.mostrarDialogoGestionDonantes(context),
              ),
            ],
            IconButton(
              icon: Icon(_isDarkMode ? Icons.light_mode : Icons.dark_mode),
              tooltip: 'Cambiar modo de color',
              onPressed: _toggleTheme,
            ),
            if (_currentUsuarioLogueado != null)
              IconButton(
                icon: const Icon(Icons.logout),
                tooltip: 'Cerrar sesión',
                onPressed: () {
                  final configBox = Hive.box('abasto_config_storage');
                  configBox.delete('active_operator_name');
                  configBox.delete('current_logged_operator');
                  configBox.flush();
                  setState(() {
                    _currentUsuarioLogueado = null;
                  });
                },
              ),
          ],
        ),
        body: AnimatedSwitcher(
          duration: const Duration(milliseconds: 600),
          transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: child),
          child: _currentUsuarioLogueado == null
              ? LoginScreen(
                  onLoginSuccess: (username) async {
                    SystemSound.play(SystemSoundType.alert);
                    HapticFeedback.heavyImpact();
                    final configBox = Hive.box('abasto_config_storage');
                    configBox.put('active_operator_name', username);
                    configBox.put('current_logged_operator', username);
                    configBox.flush();
                    final previousSemaforoId = _semaforoSeleccionadoId;
                    setState(() { _currentUsuarioLogueado = username; });
                    await CloudSyncService.syncAll();
                    if (mounted) {
                      final semaforosBox = Hive.box('abasto_semaforos_storage');
                      final keys = semaforosBox.keys.toList();
                      if (keys.isNotEmpty) {
                        if (previousSemaforoId != null && keys.contains(previousSemaforoId)) {
                          _semaforoSeleccionadoId = previousSemaforoId;
                        } else {
                          _semaforoSeleccionadoId = keys.first.toString();
                        }
                      } else {
                        _semaforoSeleccionadoId = null;
                      }
                      setState(() {
                        _syncVersion++;
                      });
                    }
                  },
                )
              : HomeScreen(
                  key: ValueKey(_syncVersion),
                  currentUsuarioLogueado: _currentUsuarioLogueado!,
                  isDarkMode: _isDarkMode,
                  onThemeChanged: _toggleTheme,
                  selectedSemaforoId: _semaforoSeleccionadoId,
                  onSemaforoChanged: (id) {
                    setState(() {
                      _semaforoSeleccionadoId = id;
                    });
                  },
                  isSyncing: _isSyncing,
                  syncVersion: _syncVersion,
                  onRemoteUpdatesChanged: (hasUpdates) {
                    setState(() {
                      _hasRemoteUpdates = hasUpdates;
                    });
                  },
                ),
        ),
      ),
      ),
    );
  }


}

class HomeScreen extends StatefulWidget {
  final String currentUsuarioLogueado;
  final bool isDarkMode;
  final VoidCallback onThemeChanged;
  final String? selectedSemaforoId;
  final ValueChanged<String?>? onSemaforoChanged;
  final bool isSyncing;
  final int syncVersion;
  final ValueChanged<bool>? onRemoteUpdatesChanged;

  const HomeScreen({
    super.key,
    required this.currentUsuarioLogueado,
    required this.isDarkMode,
    required this.onThemeChanged,
    this.selectedSemaforoId,
    this.onSemaforoChanged,
    this.isSyncing = false,
    this.syncVersion = 0,
    this.onRemoteUpdatesChanged,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String? _selectedSemaforoId;
  bool _hasRemoteUpdates = false;
  Timer? _remoteUpdatesTimer;

  void _updateSelectedSemaforo(String? id) {
    setState(() {
      _selectedSemaforoId = id;
    });
    final configBox = Hive.box('abasto_config_storage');
    if (id != null) {
      configBox.put('active_semaforo_id', id);
    } else {
      configBox.delete('active_semaforo_id');
    }
    if (widget.onSemaforoChanged != null) {
      widget.onSemaforoChanged!(id);
    }
  }

  bool get _isAdmin => Hive.box('abasto_config_storage').get('current_logged_operator')?.toString().trim().toLowerCase() == 'admin';

  @override
  void initState() {
    super.initState();
    final configBox = Hive.box('abasto_config_storage');
    final savedActiveId = configBox.get('active_semaforo_id')?.toString();
    final semaforosBox = Hive.box('abasto_semaforos_storage');
    final tombstones = configBox.get('deleted_tombstones_abasto_semaforos_storage');
    List<String> tombstoneList = (tombstones is List) ? tombstones.map((e) => e.toString()).toList() : [];
    final keys = semaforosBox.keys.map((k) => k.toString()).where((k) => !tombstoneList.contains(k)).toList();

    if (widget.selectedSemaforoId != null && keys.contains(widget.selectedSemaforoId)) {
      _selectedSemaforoId = widget.selectedSemaforoId;
    } else if (savedActiveId != null && keys.contains(savedActiveId)) {
      _selectedSemaforoId = savedActiveId;
    } else if (keys.isNotEmpty) {
      _selectedSemaforoId = keys.first;
    }

    if (_selectedSemaforoId != null) {
      configBox.put('active_semaforo_id', _selectedSemaforoId);
      if (widget.onSemaforoChanged != null && widget.selectedSemaforoId != _selectedSemaforoId) {
        widget.onSemaforoChanged!(_selectedSemaforoId);
      }
    }

    _checkRemoteUpdatesInitial();
    _remoteUpdatesTimer = Timer.periodic(const Duration(seconds: 20), (_) async {
      if (_isAdmin && !widget.isSyncing) {
        final hasUpdates = await CloudSyncService.hasRemoteUpdates();
        if (mounted && hasUpdates != _hasRemoteUpdates) {
          setState(() {
            _hasRemoteUpdates = hasUpdates;
          });
          widget.onRemoteUpdatesChanged?.call(hasUpdates);
        }
      }
    });
  }

  Future<void> _checkRemoteUpdatesInitial() async {
    if (_isAdmin) {
      final hasUpdates = await CloudSyncService.hasRemoteUpdates();
      if (mounted) {
        setState(() {
          _hasRemoteUpdates = hasUpdates;
        });
        widget.onRemoteUpdatesChanged?.call(hasUpdates);
      }
    }
  }

  @override
  void dispose() {
    _remoteUpdatesTimer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.syncVersion != widget.syncVersion) {
      setState(() {});
    }
    if (widget.selectedSemaforoId != null && widget.selectedSemaforoId != oldWidget.selectedSemaforoId) {
      setState(() {
        _selectedSemaforoId = widget.selectedSemaforoId;
      });
      if (_selectedSemaforoId != null) {
        Hive.box('abasto_config_storage').put('active_semaforo_id', _selectedSemaforoId);
      }
    }
    final semaforosBox = Hive.box('abasto_semaforos_storage');
    final configBox = Hive.box('abasto_config_storage');
    final tombstones = configBox.get('deleted_tombstones_abasto_semaforos_storage');
    List<String> tombstoneList = (tombstones is List) ? tombstones.map((e) => e.toString()).toList() : [];
    final keys = semaforosBox.keys.map((k) => k.toString()).where((k) => !tombstoneList.contains(k)).toList();

    if (keys.isNotEmpty && (_selectedSemaforoId == null || !keys.contains(_selectedSemaforoId))) {
      final savedActiveId = configBox.get('active_semaforo_id')?.toString();
      if (savedActiveId != null && keys.contains(savedActiveId)) {
        setState(() {
          _selectedSemaforoId = savedActiveId;
        });
      } else {
        _updateSelectedSemaforo(keys.first);
      }
    }
  }





  Widget _buildOriginBadge(Map item) {
    final platform = item['originPlatform']?.toString() ?? 'DESKTOP';
    final operator = item['originOperator']?.toString() ?? item['operador']?.toString() ?? item['operador_nombre']?.toString() ?? 'Sistema';
    final isMobile = platform.toUpperCase() == 'MOBILE';
    final icon = isMobile ? Icons.phone_iphone : Icons.computer;
    final label = isMobile ? 'Móvil' : 'PC';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: isMobile ? Colors.teal.withValues(alpha: 0.15) : Colors.blue.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: isMobile ? Colors.teal.shade300 : Colors.blue.shade300, width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: isMobile ? Colors.teal : Colors.blue),
          const SizedBox(width: 4),
          Text(
            '[$label • $operator]',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: isMobile ? Colors.teal.shade700 : Colors.blue.shade700,
            ),
          ),
        ],
      ),
    );
  }













  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDarkMode;
    return ValueListenableBuilder<Box>(
      valueListenable: Hive.box('abasto_local_storage').listenable(),
      builder: (context, _, __) {
        return ValueListenableBuilder<Box>(
          valueListenable: Hive.box('abasto_historial_storage').listenable(),
          builder: (context, _, __) {
            return ValueListenableBuilder<Box>(
              valueListenable: Hive.box('abasto_semaforos_storage').listenable(),
              builder: (context, _, __) {
        final semaforosBox = Hive.box('abasto_semaforos_storage');
        final configBox = Hive.box('abasto_config_storage');
        final tombstones = configBox.get('deleted_tombstones_abasto_semaforos_storage');
        List<String> tombstoneList = [];
        if (tombstones is List) {
          tombstoneList = tombstones.map((e) => e.toString()).toList();
        }

        final Map<String, Map> activeSemaforosMap = {};
        for (var key in semaforosBox.keys) {
          final sem = semaforosBox.get(key);
          if (sem != null && sem is Map) {
            final idStr = (sem['id']?.toString() ?? key.toString());
            if (!tombstoneList.contains(idStr)) {
              activeSemaforosMap[idStr] = sem;
            }
          }
        }
        final allActiveIds = activeSemaforosMap.keys.toList();

        final effectiveSemaforoId = (_selectedSemaforoId != null && activeSemaforosMap.containsKey(_selectedSemaforoId))
            ? _selectedSemaforoId!
            : (configBox.get('active_semaforo_id')?.toString() != null && activeSemaforosMap.containsKey(configBox.get('active_semaforo_id').toString())
                ? configBox.get('active_semaforo_id').toString()
                : (allActiveIds.isNotEmpty ? allActiveIds.first.toString() : null));

        return SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
            const SizedBox(height: 16),

            // 1. PANEL DE CONTROL DINÁMICO DE DEPÓSITOS (ARRIBA DE TODO)
            AnimatedBuilder(
              animation: Listenable.merge([
                Hive.box('abasto_semaforos_storage').listenable(),
                Hive.box('abasto_regiones_storage').listenable(),
                Hive.box('abasto_zonas_storage').listenable(),
              ]),
              builder: (context, _) {
                final semaforosBox = Hive.box('abasto_semaforos_storage');
                final semaforoKeys = semaforosBox.keys.toList();

                if (semaforoKeys.isEmpty) {
                  return Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E1E1E) : Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.orange, width: 1.5),
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.warehouse, size: 48, color: Colors.orange),
                        const SizedBox(height: 12),
                        Text(
                          'No hay depósitos creados',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.white : Colors.black87,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Crea tu primer depósito o semáforo para empezar a gestionar donaciones.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: isDark ? Colors.white60 : Colors.black54,
                          ),
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.orange,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.add_circle),
                          label: const Text('Crear Primer Depósito'),
                          onPressed: () => OperacionesDialogs.mostrarDialogoCrearSemaforo(context, onSemaforoSelected: (id) { if (id != null) _updateSelectedSemaforo(id); }),
                        ),
                      ],
                    ),
                  );
                }

                final currentSemaforo = activeSemaforosMap[effectiveSemaforoId];
                final currentNombre = currentSemaforo?['nombre']?.toString() ?? 'Depósito';
                final currentDesc = currentSemaforo?['descripcion']?.toString() ?? '';
                final currentRegionNombre = currentSemaforo?['regionNombre']?.toString() ?? '';
                final currentZonaNombre = currentSemaforo?['zonaNombre']?.toString() ?? '';

                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E1E1E) : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isDark ? Colors.white24 : Colors.grey.shade300,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.warehouse, color: Colors.orange, size: 28),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        currentNombre,
                                        style: TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.bold,
                                          color: isDark ? Colors.white : Colors.black87,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (currentDesc.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    currentDesc,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontStyle: FontStyle.italic,
                                      color: isDark ? Colors.white60 : Colors.black54,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (currentRegionNombre.isNotEmpty || currentZonaNombre.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Center(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            alignment: WrapAlignment.center,
                            children: [
                              if (currentRegionNombre.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.orange.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: Colors.orange.shade300, width: 0.8),
                                  ),
                                  child: Text(
                                    'Región: $currentRegionNombre',
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.orange),
                                  ),
                                ),
                              if (currentZonaNombre.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.teal.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: Colors.teal.shade300, width: 0.8),
                                  ),
                                  child: Text(
                                    'Zona: $currentZonaNombre',
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.teal),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(foregroundColor: Colors.orange),
                            icon: const Icon(Icons.edit, size: 16),
                            label: const Text('Editar'),
                            onPressed: effectiveSemaforoId == null ? null : () => OperacionesDialogs.mostrarDialogoEditarSemaforo(
                              context,
                              effectiveSemaforoId,
                              currentNombre,
                              currentDesc,
                            ),
                          ),
                          if (Hive.box('abasto_config_storage').get('current_logged_operator')?.toString() == 'admin') ...[
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(foregroundColor: Colors.redAccent),
                              icon: const Icon(Icons.delete, size: 16),
                              label: const Text('Eliminar'),
                              onPressed: effectiveSemaforoId == null ? null : () => OperacionesDialogs.confirmarBorrarSemaforo(
                                context,
                                effectiveSemaforoId,
                                currentNombre,
                                onDeleted: () {
                                  final semaforosBox = Hive.box('abasto_semaforos_storage');
                                  final configBox = Hive.box('abasto_config_storage');
                                  final tombstones = configBox.get('deleted_tombstones_abasto_semaforos_storage');
                                  List<String> tombstoneList = (tombstones is List) ? tombstones.map((e) => e.toString()).toList() : [];
                                  final remainingKeys = semaforosBox.keys.map((k) => k.toString()).where((k) => !tombstoneList.contains(k)).toList();
                                  _updateSelectedSemaforo(remainingKeys.isNotEmpty ? remainingKeys.first : null);
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                      const Divider(height: 24),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          SizedBox(
                            width: 220,
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: isDark ? Colors.white : Colors.black87,
                                backgroundColor: isDark ? const Color(0xFF2A2A2A) : Colors.white,
                                side: BorderSide(color: isDark ? Colors.white24 : Colors.grey.shade300),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              onPressed: () {
                                showDialog(
                                  context: context,
                                  builder: (dialogContext) => AlertDialog(
                                    backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                                    title: Row(
                                      children: [
                                        const Icon(Icons.warehouse, color: Colors.orange),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Seleccionar Depósito',
                                            style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                                          ),
                                        ),
                                      ],
                                    ),
                                    content: SizedBox(
                                      width: 400,
                                      height: 300,
                                      child: ListView.builder(
                                        itemCount: allActiveIds.length,
                                        itemBuilder: (context, index) {
                                          final idStr = allActiveIds[index];
                                          final semaforo = activeSemaforosMap[idStr];
                                          final nombre = semaforo?['nombre']?.toString() ?? 'Sin nombre';
                                          final isSelected = idStr == effectiveSemaforoId;
                                          return ListTile(
                                            selected: isSelected,
                                            selectedTileColor: Colors.orange.withValues(alpha: 0.15),
                                            leading: Icon(
                                              Icons.warehouse,
                                              color: isSelected ? Colors.orange : (isDark ? Colors.white60 : Colors.black54),
                                            ),
                                            title: Text(
                                              nombre,
                                              style: TextStyle(
                                                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                                color: isDark ? Colors.white : Colors.black87,
                                              ),
                                            ),
                                            trailing: isSelected ? const Icon(Icons.check, color: Colors.orange) : null,
                                            onTap: () {
                                              Navigator.pop(dialogContext);
                                              _updateSelectedSemaforo(idStr);
                                            },
                                          );
                                        },
                                      ),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(dialogContext),
                                        child: const Text('Cancelar'),
                                      ),
                                    ],
                                  ),
                                );
                              },
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      currentNombre,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        color: isDark ? Colors.white : Colors.black87,
                                      ),
                                    ),
                                  ),
                                  const Icon(Icons.arrow_drop_down, color: Colors.orange),
                                ],
                              ),
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.orange,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                icon: const Icon(Icons.add, size: 18),
                                label: const Text('Depósito'),
                                onPressed: () => OperacionesDialogs.mostrarDialogoCrearSemaforo(context, onSemaforoSelected: (id) { if (id != null) _updateSelectedSemaforo(id); }),
                              ),
                              const SizedBox(width: 8),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.teal,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                icon: const Icon(Icons.person_add, size: 18),
                                label: const Text('Donante'),
                                onPressed: () => OperacionesDialogs.mostrarDialogoCrearDonante(context),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                );
                },
              ),

            const SizedBox(height: 24),

            // 2. BOTONES DE CARGA (EN EL MEDIO)
            Text(
              '¿Qué tipo de donación estás gestionando?',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
            const SizedBox(height: 24),

            _buildGiantButton(
              context: context,
              icon: '🍎',
              label: 'Alimentos',
              color: isDark ? const Color(0xFF2A1B15) : Colors.orange.shade50,
              borderColor: Colors.orange,
              onPressed: effectiveSemaforoId == null
                  ? null
                  : () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => FormularioScreen(
                            categoria: 'Alimentos',
                            semaforoId: effectiveSemaforoId,
                            operador: widget.currentUsuarioLogueado,
                          ),
                        ),
                      );
                    },
            ),
            const SizedBox(height: 16),

            _buildGiantButton(
              context: context,
              icon: '👕',
              label: 'Ropa y Abrigo',
              color: isDark ? const Color(0xFF152238) : Colors.blue.shade50,
              borderColor: Colors.blue,
              onPressed: effectiveSemaforoId == null
                  ? null
                  : () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => FormularioScreen(
                            categoria: 'Ropa',
                            semaforoId: effectiveSemaforoId,
                            operador: widget.currentUsuarioLogueado,
                          ),
                        ),
                      );
                    },
            ),
            const SizedBox(height: 16),

            _buildGiantButton(
              context: context,
              icon: '🧼',
              label: 'Higiene y Limpieza',
              color: isDark ? const Color(0xFF112A26) : Colors.teal.shade50,
              borderColor: Colors.teal,
              onPressed: effectiveSemaforoId == null
                  ? null
                  : () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => FormularioScreen(
                            categoria: 'Higiene',
                            semaforoId: effectiveSemaforoId,
                            operador: widget.currentUsuarioLogueado,
                          ),
                        ),
                      );
                    },
            ),
            const SizedBox(height: 32),

            // 3. SEMÁFORO / INVENTARIO (ABAJO DE LOS BOTONES)
            effectiveSemaforoId == null
                ? Container(
                    padding: const EdgeInsets.all(24),
                    alignment: Alignment.center,
                    child: Text(
                      'Selecciona o crea un depósito para ver sus suministros.',
                      style: TextStyle(color: isDark ? Colors.white60 : Colors.black54),
                    ),
                  )
                : ValueListenableBuilder<Box>(
                    valueListenable: Hive.box('abasto_semaforos_storage').listenable(),
                    builder: (context, semaforosBox, _) {
                      final currentSemaforo = activeSemaforosMap[effectiveSemaforoId];
                      final currentNombre = currentSemaforo?['nombre']?.toString() ?? 'Depósito';
                      final currentDesc = currentSemaforo?['descripcion']?.toString() ?? '';

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  currentNombre,
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold,
                                    color: isDark ? Colors.white : Colors.black87,
                                  ),
                                ),
                              ),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.orange,
                                  backgroundColor: isDark ? const Color(0xFF2A2A2A) : Colors.grey.shade100,
                                  side: BorderSide(color: Colors.orange.withValues(alpha: 0.5)),
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                                icon: const Icon(Icons.history, size: 16),
                                label: const Text('Historial'),
                                onPressed: () => OperacionesDialogs.mostrarDialogoHistorialComedor(context, effectiveSemaforoId, currentNombre),
                              ),
                            ],
                          ),
                          if (currentDesc.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              currentDesc,
                              style: TextStyle(
                                fontSize: 14,
                                fontStyle: FontStyle.italic,
                                color: isDark ? Colors.white60 : Colors.black54,
                              ),
                            ),
                          ],
                          const Divider(height: 24),

                          ValueListenableBuilder<Box>(
                            valueListenable: Hive.box('abasto_local_storage').listenable(),
                            builder: (context, box, _) {
                              final allKeys = box.keys.toList();
                              final filteredKeys = allKeys.where((key) {
                                final item = box.get(key);
                                if (item == null || item is! Map) return false;
                                return item['semaforoId']?.toString() == effectiveSemaforoId;
                              }).toList();

                              filteredKeys.sort((a, b) {
                                final itemA = box.get(a);
                                final itemB = box.get(b);
                                final fechaA = itemA is Map ? (itemA['fechaIngreso']?.toString() ?? '') : '';
                                final fechaB = itemB is Map ? (itemB['fechaIngreso']?.toString() ?? '') : '';
                                if (fechaA.isNotEmpty && fechaB.isNotEmpty) {
                                  return fechaB.compareTo(fechaA);
                                }
                                return b.toString().compareTo(a.toString());
                              });

                              if (filteredKeys.isEmpty) {
                                return Container(
                                  padding: const EdgeInsets.all(32),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: isDark ? const Color(0xFF1E1E1E) : Colors.grey.shade100,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: isDark ? Colors.white12 : Colors.grey.shade300,
                                    ),
                                  ),
                                  child: Text(
                                    'Depósito sin suministros registrados.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 16,
                                      color: isDark ? Colors.white60 : Colors.black54,
                                    ),
                                  ),
                                );
                              }

                              return ListView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: filteredKeys.length,
                                itemBuilder: (context, index) {
                                  final key = filteredKeys[index];
                                  final item = box.get(key);
                                  if (item == null || item is! Map) return const SizedBox.shrink();

                                  final nombre = item['nombre']?.toString() ?? 'Sin nombre';
                                  final cantidad = (item['cantidad'] as num?)?.toDouble() ?? 0.0;
                                  final categoria = item['categoria']?.toString() ?? 'General';
                                  final donante = item['donanteNombre']?.toString() ?? 'Donante Anónimo';
                                  
                                  final Color statusColor;
                                  final IconData statusIcon;
                                  if (cantidad <= 5.0) {
                                    statusColor = Colors.red;
                                    statusIcon = Icons.error_outline;
                                  } else if (cantidad <= 15.0) {
                                    statusColor = Colors.amber;
                                    statusIcon = Icons.warning_amber_rounded;
                                  } else {
                                    statusColor = Colors.green;
                                    statusIcon = Icons.check_circle_outline;
                                  }

                                  return Card(
                                    margin: const EdgeInsets.symmetric(vertical: 6),
                                    elevation: 2,
                                    color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      side: BorderSide(
                                        color: statusColor.withValues(alpha: 0.5),
                                        width: 1.5,
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(12.0),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          Row(
                                            children: [
                                              CircleAvatar(
                                                backgroundColor: statusColor.withValues(alpha: 0.2),
                                                child: Icon(
                                                  statusIcon,
                                                  color: statusColor,
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      nombre,
                                                      style: TextStyle(
                                                        fontWeight: FontWeight.bold,
                                                        fontSize: 16,
                                                        color: isDark ? Colors.white : Colors.black87,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 4),
                                                    Row(
                                                      children: [
                                                        Expanded(
                                                          child: Text(
                                                            'Categoría: $categoria • Donante: $donante',
                                                            style: TextStyle(
                                                              color: isDark ? Colors.white60 : Colors.black54,
                                                              fontSize: 12,
                                                            ),
                                                          ),
                                                        ),
                                                        const SizedBox(width: 8),
                                                        _buildOriginBadge(item),
                                                      ],
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 12),
                                          LayoutBuilder(
                                            builder: (ctx, constraints) {
                                              final badgeWidget = Container(
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 12,
                                                  vertical: 6,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: statusColor.withValues(alpha: 0.15),
                                                  borderRadius: BorderRadius.circular(20),
                                                ),
                                                child: Text(
                                                  '${StorageService.formatCantidad(cantidad, item['unidad_medida']?.toString() ?? 'Unidades')} ${item['unidad_medida'] ?? 'un.'}',
                                                  style: TextStyle(
                                                    color: statusColor,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              );

                                              final buttonsWidget = Wrap(
                                                spacing: 8,
                                                runSpacing: 8,
                                                alignment: WrapAlignment.center,
                                                children: [
                                                  ElevatedButton.icon(
                                                    style: ElevatedButton.styleFrom(
                                                      backgroundColor: Colors.orange.shade700,
                                                      foregroundColor: Colors.white,
                                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                                    ),
                                                    icon: const Icon(Icons.edit, size: 16),
                                                    label: const Text('Editar'),
                                                    onPressed: () => OperacionesDialogs.mostrarDialogoEditarProducto(context, key, item),
                                                  ),
                                                  ElevatedButton.icon(
                                                    style: ElevatedButton.styleFrom(
                                                      backgroundColor: Colors.orange,
                                                      foregroundColor: Colors.white,
                                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                                    ),
                                                    icon: const Icon(Icons.outbox_rounded, size: 16),
                                                    label: const Text('Registrar Salida'),
                                                    onPressed: () => OperacionesDialogs.mostrarDialogoEgreso(context, key, item, effectiveSemaforoId),
                                                  ),
                                                ],
                                              );

                                              if (constraints.maxWidth < 520) {
                                                return Column(
                                                  crossAxisAlignment: CrossAxisAlignment.center,
                                                  children: [
                                                    badgeWidget,
                                                    const SizedBox(height: 10),
                                                    buttonsWidget,
                                                  ],
                                                );
                                              } else {
                                                return Row(
                                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                  children: [
                                                    badgeWidget,
                                                    buttonsWidget,
                                                  ],
                                                );
                                              }
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              );
                            },
                          ),
                        ],
                      );
                    },
                  ),

            const SizedBox(height: 32),

            // 4. HISTORIAL GLOBAL
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Historial Global',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                ),
                Text(
                  'Todos los depósitos',
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.white60 : Colors.black54,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ValueListenableBuilder<Box>(
              valueListenable: Hive.box('abasto_historial_storage').listenable(),
              builder: (context, historialBox, _) {
                final allKeys = historialBox.keys.toList();
                final histList = allKeys.map((k) => historialBox.get(k)).where((h) => h is Map).cast<Map>().toList();
                histList.sort((a, b) => (b['fecha']?.toString() ?? '').compareTo(a['fecha']?.toString() ?? ''));

                if (histList.isEmpty) {
                  return Container(
                    padding: const EdgeInsets.all(20),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E1E1E) : Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isDark ? Colors.white12 : Colors.grey.shade200,
                      ),
                    ),
                    child: Text(
                      'No hay movimientos o eventos registrados en el sistema.',
                      style: TextStyle(
                        color: isDark ? Colors.white60 : Colors.black54,
                      ),
                    ),
                  );
                }

                final semaforosBox = Hive.box('abasto_semaforos_storage');

                return ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: histList.length,
                  itemBuilder: (context, index) {
                    final item = histList[index];
                    final tipo = item['tipo']?.toString() ?? 'INGRESO';
                    final producto = item['producto']?.toString() ?? 'Producto';
                    final cantidad = (item['cantidad'] as num?)?.toDouble() ?? 0.0;
                    final rawUnidad = item['unidad_medida']?.toString() ?? 'Unidades';
                    final String suffix = switch (rawUnidad) {
                      'Kilogramos (kg)' => 'kg',
                      'Litros (L)' => 'L',
                      'Pares' => 'pares',
                      _ => rawUnidad.toLowerCase().contains('kg') ? 'kg' : rawUnidad.toLowerCase().contains('litr') ? 'L' : rawUnidad.toLowerCase().contains('par') ? 'pares' : 'un.',
                    };
                    final detalle = item['detalle']?.toString() ?? '';
                    final operador = item['operador']?.toString() ?? item['operador_nombre']?.toString() ?? 'Sistema';
                    final fechaRaw = item['fecha']?.toString() ?? '';
                    final semId = item['semaforoId']?.toString().trim();
                    String depositoStr = 'Sistema / General';
                    if (semId != null && semId.isNotEmpty && semId.toLowerCase() != 'global') {
                      final semData = semaforosBox.get(semId);
                      if (semData != null && semData is Map) {
                        depositoStr = semData['nombre']?.toString() ?? 'Depósito';
                      } else {
                        depositoStr = 'Depósito Eliminado';
                      }
                    }

                    DateTime? parsedDate = DateTime.tryParse(fechaRaw);
                    String fechaStr = parsedDate != null
                        ? '${parsedDate.day.toString().padLeft(2, '0')}/${parsedDate.month.toString().padLeft(2, '0')}/${parsedDate.year} ${parsedDate.hour.toString().padLeft(2, '0')}:${parsedDate.minute.toString().padLeft(2, '0')}'
                        : 'Reciente';

                    Color actionColor = Colors.green;
                    IconData actionIcon = Icons.arrow_upward;
                    final formattedQty = StorageService.formatCantidad(cantidad, rawUnidad);
                    String amountText = '+${formattedQty} $suffix';

                    if (tipo == 'EGRESO') {
                      actionColor = Colors.red;
                      actionIcon = Icons.arrow_downward;
                      amountText = '-${formattedQty} $suffix';
                    } else if (tipo == 'EDITAR_PRODUCTO') {
                      actionColor = Colors.orange;
                      actionIcon = Icons.edit_note;
                      amountText = 'Editado';
                    } else {
                      actionColor = Colors.blue;
                      actionIcon = Icons.info;
                      amountText = tipo.replaceAll('_', ' ');
                    }

                    return Container(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E1E1E) : Colors.grey.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isDark ? Colors.white10 : Colors.grey.shade200,
                        ),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 16,
                            backgroundColor: actionColor.withValues(alpha: 0.2),
                            child: Icon(actionIcon, color: actionColor, size: 18),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        producto,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                          color: isDark ? Colors.white : Colors.black87,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Text(
                                      amountText,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: actionColor,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Depósito: $depositoStr • Op: $operador${detalle.isNotEmpty ? ' • $detalle' : ''}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: isDark ? Colors.white60 : Colors.black54,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      fechaStr,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: isDark ? Colors.white38 : Colors.black45,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildGiantButton({
    required BuildContext context,
    required String icon,
    required String label,
    required Color color,
    required Color borderColor,
    required VoidCallback? onPressed,
  }) {
    final isDark = widget.isDarkMode;
    final isEntry = onPressed != null;

    return Opacity(
      opacity: isEntry ? 1.0 : 0.5,
      child: Container(
        constraints: const BoxConstraints(minHeight: 100),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: borderColor, width: 2),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
              child: Row(
                children: [
                  Text(icon, style: const TextStyle(fontSize: 40)),
                  const SizedBox(width: 16),
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.arrow_forward_ios, color: borderColor, size: 18),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
