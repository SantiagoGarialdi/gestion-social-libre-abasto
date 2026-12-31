import 'services/cloud_sync_service.dart';
// Copyright (c) 2026 Santiago Garialdi. All Rights Reserved. DNDA Argentina Registered.
// Community & non-profit use licensed under GNU AGPLv3 (see LICENSE file).
// Commercial, cloud & ESG/RSE data services require separate Commercial License (see NOTICE file).
// Unauthorized commercial exploitation or network deployment without full source disclosure is prohibited.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:otp/otp.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:encrypt/encrypt.dart' as enc;
// ignore: depend_on_referenced_packages
import 'package:flutter_web_plugins/url_strategy.dart';
import 'services/storage_service.dart';
import 'services/raciones_service.dart';
import 'screens/formulario_screen.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

final enc.Key _masterSecretKey = enc.Key.fromUtf8('AbastoSecureKey1234567890Project');

String getBaseOrigin() {
  final base = Uri.base;
  final host = base.host;
  if (host == 'localhost' || host == '127.0.0.1' || host == '192.168.1.194') {
    return 'http://192-168-1-194.sslip.io:${base.port}';
  }
  return base.origin;
}

String _limpiarDetalleMovimiento(Map h) {
  final raw = h['detalle']?.toString() ?? '';
  if (raw.isEmpty) return '';

  if (raw.contains('->') || raw.contains('Cant:') || raw.contains('Cat:')) {
    return raw
        .replaceAll('Se editó el producto', 'Se actualizó la ficha de')
        .replaceAll('Cant:', 'stock')
        .replaceAll('Cat:', 'categoría')
        .replaceAll('->', 'a');
  }

  if (raw.contains(' ingresó ')) {
    final parts = raw.split(' ingresó ');
    if (parts.length > 1) {
      return 'Ingreso de ${parts[1]}';
    }
  }

  return raw;
}

String encryptPayload(String username, String seed) {
  final cleanSeed = seed.replaceAll('=', '');
  final rawPayload = '$username|$cleanSeed';
  final iv = enc.IV.fromSecureRandom(16);
  final encrypted = enc.Encrypter(enc.AES(_masterSecretKey)).encrypt(rawPayload, iv: iv);

  final combined = Uint8List.fromList([...iv.bytes, ...encrypted.bytes]);
  var b64Url = base64UrlEncode(combined);
  while (b64Url.endsWith('=')) {
    b64Url = b64Url.substring(0, b64Url.length - 1);
  }
  return b64Url;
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

String decryptPayload(String tokenStr) {
  final normalized = base64Url.normalize(tokenStr);
  final combined = base64Url.decode(normalized);
  if (combined.length <= 16) throw Exception('Invalid token length');

  final ivBytes = combined.sublist(0, 16);
  final cipherBytes = combined.sublist(16);

  final iv = enc.IV(ivBytes);
  final encrypted = enc.Encrypted(cipherBytes);

  return enc.Encrypter(enc.AES(_masterSecretKey)).decrypt(encrypted, iv: iv);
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
                          onPressed: () => _mostrarDialogoGestionUsuarios(context),
                        ),
                        IconButton(
                          icon: const Icon(Icons.picture_as_pdf_rounded),
                          tooltip: 'Informe PDF y Cierre de Período',
                          onPressed: () => _mostrarDialogoCierreYReporte(context),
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
                onPressed: () => _mostrarDialogoGestionRegionesYZonas(context),
              ),
              IconButton(
                icon: const Icon(Icons.people_rounded),
                tooltip: 'Gestionar Donantes',
                onPressed: () => _mostrarDialogoGestionDonantes(context),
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

  String _generateRandomBase32Seed() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    final random = DateTime.now().microsecondsSinceEpoch;
    String seed = '';
    for (int i = 0; i < 16; i++) {
      seed += chars[(random + i * 7) % chars.length];
    }
    return seed;
  }

  void _mostrarDialogoGestionUsuarios(BuildContext context) {
    if (Hive.box('abasto_config_storage').get('current_logged_operator')?.toString().trim().toLowerCase() != 'admin') return;
    final userController = TextEditingController();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setDialogState) {
            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
              title: Row(
                children: [
                  const Icon(Icons.admin_panel_settings, color: Colors.orange),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Control Central de Gestores',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Dar de Alta Nuevo Dispositivo/Gestor',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: isDark ? Colors.orangeAccent : Colors.orange,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: userController,
                        style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                        decoration: InputDecoration(
                          labelText: 'Identificador',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.orange,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.person_add, size: 18),
                        label: const Text('+ Registrar'),
                        onPressed: () async {
                          final u = userController.text.trim();
                          if (u.isNotEmpty) {
                            final autoSeed = _generateRandomBase32Seed();
                            await StorageService.guardarUsuario(u, '', autoSeed);
                            CloudSyncService.pushToCloud();
                            userController.clear();
                            setDialogState(() {});
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Gestor "$u" registrado con éxito.'),
                                  backgroundColor: Colors.green,
                                ),
                              );
                            }
                          }
                        },
                      ),
                      const Divider(height: 32),
                      Text(
                        'Gestores y Dispositivos Autorizados',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ValueListenableBuilder<Box>(
                        valueListenable: Hive.box('abasto_usuarios_storage').listenable(),
                        builder: (BuildContext context, Box usuariosBox, Widget? child) {
                          final keys = usuariosBox.keys.toList();
                          if (keys.isEmpty) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12.0),
                              child: Text(
                                'No hay gestores dados de alta.',
                                style: TextStyle(color: isDark ? Colors.white60 : Colors.black54),
                              ),
                            );
                          }

                          return ListView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: keys.length,
                            itemBuilder: (BuildContext context, int index) {
                              final key = keys[index];
                              final u = usuariosBox.get(key);
                              if (u == null || u is! Map) return const SizedBox.shrink();

                              final bool activo = u['estadoActivo'] ?? true;
                              final username = u['username']?.toString() ?? key.toString();

                              return Container(
                                margin: const EdgeInsets.symmetric(vertical: 4),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: isDark ? const Color(0xFF2A2A2A) : Colors.grey.shade50,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: isDark ? Colors.white10 : Colors.grey.shade200,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        CircleAvatar(
                                          radius: 14,
                                          backgroundColor: activo ? Colors.teal.shade100 : Colors.red.shade100,
                                          child: Icon(
                                            activo ? Icons.person : Icons.block,
                                            color: activo ? Colors.teal : Colors.red,
                                            size: 16,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                username,
                                                style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  color: isDark ? Colors.white : Colors.black87,
                                                  decoration: activo ? TextDecoration.none : TextDecoration.lineThrough,
                                                ),
                                              ),
                                              Text(
                                                activo ? 'Activo' : 'Revocado',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: activo ? Colors.green : Colors.redAccent,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                      children: [
                                        IconButton(
                                          icon: const Icon(Icons.link, color: Colors.blueAccent, size: 20),
                                          tooltip: 'Generar Enlace de Activación Cifrado',
                                          onPressed: () {
                                            final secret = u['secret2FA']?.toString() ?? _generateRandomBase32Seed();
                                            final compactToken = encryptPayload(username, secret);
                                            final origin = getBaseOrigin();
                                            final magicLink = '$origin/?t=$compactToken';
                                            Clipboard.setData(ClipboardData(text: magicLink));
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              const SnackBar(
                                                content: Text('Enlace mágico cifrado copiado al portapapeles.'),
                                                backgroundColor: Colors.blue,
                                              ),
                                            );
                                          },
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.send, color: Colors.green, size: 20),
                                          tooltip: 'Enviar por WhatsApp',
                                          onPressed: () async {
                                            final secret = u['secret2FA']?.toString() ?? _generateRandomBase32Seed();
                                            final compactToken = encryptPayload(username, secret);
                                            final origin = getBaseOrigin();
                                            final magicLink = '$origin/?t=$compactToken';
                                            final message = 'Hola $username, este es tu enlace de acceso único a Proyecto Abasto \n(abrilo una vez para activar tu cuenta): \n\n$magicLink';
                                            final waUrl = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(message)}');

                                            await StorageService.registrarAuditoriaGlobal(
                                              'ENVIAR_WHATSAPP_GESTOR',
                                              'Admin generated WhatsApp share link for: $username',
                                              'global',
                                              username,
                                              0.0,
                                            );

                                            try {
                                              if (await canLaunchUrl(waUrl)) {
                                                await launchUrl(waUrl, mode: LaunchMode.externalApplication);
                                              } else {
                                                await launchUrl(waUrl, mode: LaunchMode.externalApplication);
                                              }
                                            } catch (_) {
                                              Clipboard.setData(ClipboardData(text: magicLink));
                                            }
                                          },
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.qr_code, color: Colors.orange, size: 20),
                                          tooltip: 'Mostrar Código QR',
                                          onPressed: () {
                                            final secret = u['secret2FA']?.toString() ?? _generateRandomBase32Seed();
                                            final qrUri = 'otpauth://totp/Abasto:${Uri.encodeComponent(username)}?secret=${Uri.encodeComponent(secret)}&issuer=ProyectoAbasto';
                                            showDialog(
                                              context: context,
                                              builder: (qrContext) => AlertDialog(
                                                backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                                                title: Row(
                                                  children: [
                                                    const Icon(Icons.qr_code, color: Colors.orange),
                                                    const SizedBox(width: 8),
                                                    Expanded(
                                                      child: Text(
                                                        'QR de Provisión: $username',
                                                        style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                                                        maxLines: 2,
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                content: SizedBox(
                                                  width: 280,
                                                  height: 280,
                                                  child: Center(
                                                    child: QrImageView(
                                                      data: qrUri,
                                                      version: QrVersions.auto,
                                                      size: 240.0,
                                                      backgroundColor: Colors.white,
                                                    ),
                                                  ),
                                                ),
                                                actions: [
                                                  ElevatedButton(
                                                    style: ElevatedButton.styleFrom(
                                                      backgroundColor: Colors.orange,
                                                      foregroundColor: Colors.white,
                                                    ),
                                                    onPressed: () => Navigator.pop(qrContext),
                                                    child: const Text('Cerrar'),
                                                  ),
                                                ],
                                              ),
                                            );
                                          },
                                        ),
                                        activo
                                            ? (_isAdmin
                                                ? IconButton(
                                                    icon: const Icon(Icons.block_rounded, color: Colors.redAccent, size: 20),
                                                    tooltip: 'Desactivar / Revocar Acceso (Kill-Switch)',
                                                    onPressed: () async {
                                                      await StorageService.revocarDispositivo(key.toString());
                                                      setDialogState(() {});
                                                      if (context.mounted) {
                                                        ScaffoldMessenger.of(context).showSnackBar(
                                                          SnackBar(
                                                            content: Text('Acceso revocado para "$username".'),
                                                            backgroundColor: Colors.red,
                                                          ),
                                                        );
                                                      }
                                                    },
                                                  )
                                                : const SizedBox.shrink())
                                            : Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                decoration: BoxDecoration(
                                                  color: Colors.red.shade50,
                                                  borderRadius: BorderRadius.circular(4),
                                                ),
                                                child: const Text(
                                                  'Revocado',
                                                  style: TextStyle(color: Colors.red, fontSize: 11, fontWeight: FontWeight.bold),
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
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDark ? Colors.grey.shade800 : Colors.grey.shade300,
                    foregroundColor: isDark ? Colors.white : Colors.black87,
                  ),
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

  String _formatearFechaHumana(String? rawFecha) {
    if (rawFecha == null || rawFecha.isEmpty) return 'Sin fecha';
    final parsedDate = DateTime.tryParse(rawFecha);
    if (parsedDate != null) {
      final day = parsedDate.day.toString().padLeft(2, '0');
      final month = parsedDate.month.toString().padLeft(2, '0');
      final year = parsedDate.year;
      final hour = parsedDate.hour.toString().padLeft(2, '0');
      final minute = parsedDate.minute.toString().padLeft(2, '0');
      return '$day/$month/$year - $hour:$minute hs';
    }
    return rawFecha.length >= 19 ? rawFecha.replaceAll('T', ' ').substring(0, 19) : rawFecha;
  }

  Future<Uint8List> _generarPdfBytes([String? fechaFormateada, bool isDarkMode = true]) async {
    final now = DateTime.now();
    final fecha = fechaFormateada ?? '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final pdf = pw.Document(
      title: 'GSL_Abasto_Reporte_$fecha',
      author: 'Gestión Social Libre (GSL)',
    );

    final bgPageColor = isDarkMode ? PdfColor.fromHex('#181A20') : PdfColors.white;
    final cardSurfaceColor = isDarkMode ? PdfColor.fromHex('#242731') : PdfColors.white;
    final summaryBoxBgColor = isDarkMode ? PdfColor.fromHex('#242731') : PdfColor.fromHex('#FFF8F0');
    final borderColor = isDarkMode ? PdfColor.fromHex('#353945') : PdfColors.grey300;
    final accentBorderColor = isDarkMode ? PdfColors.orangeAccent : PdfColors.orange800;
    final textColor = isDarkMode ? PdfColors.grey100 : PdfColors.grey900;
    final secondaryTextColor = isDarkMode ? PdfColor.fromHex('#A0A3BD') : PdfColors.grey700;
    final primaryAccentColor = isDarkMode ? PdfColors.orangeAccent : PdfColors.orange800;
    final tableHeaderBg = isDarkMode ? PdfColor.fromHex('#2F333D') : PdfColors.grey200;

    final pageTheme = pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      buildBackground: (pw.Context context) {
        return pw.FullPage(
          ignoreMargins: true,
          child: pw.Container(
            color: bgPageColor,
          ),
        );
      },
    );

    final semaforosBox = Hive.box('abasto_semaforos_storage');
    final resourcesBox = Hive.box('abasto_local_storage');
    final historialBox = Hive.box('abasto_historial_storage');
    final donantesBox = Hive.box('abasto_donantes_storage');
    final usuariosBox = Hive.box('abasto_usuarios_storage');

    final timestamp = _formatearFechaHumana(DateTime.now().toIso8601String());

    pdf.addPage(
      pw.MultiPage(
        pageTheme: pageTheme,
        build: (pw.Context context) {
          return [
            pw.Header(
              level: 0,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('Gestión Social Libre: Abasto', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: textColor)),
                  pw.SizedBox(height: 4),
                  pw.Text('Informe Oficial de Gestión y Auditoría', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: primaryAccentColor)),
                  pw.SizedBox(height: 8),
                  pw.Text('Fecha de Generación: $timestamp', style: pw.TextStyle(fontSize: 10, color: secondaryTextColor)),
                  pw.Text('Firma de Auditoría / Administrador: admin', style: pw.TextStyle(fontSize: 10, color: secondaryTextColor)),
                ],
              ),
            ),
            pw.Header(
              level: 1,
              margin: const pw.EdgeInsets.only(top: 18, bottom: 8),
              child: pw.Text('Sección 1: Inventario Actual por Depósito', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: textColor)),
            ),
            ...semaforosBox.keys.map((semKey) {
              final sem = semaforosBox.get(semKey);
              if (sem == null || sem is! Map) return pw.SizedBox.shrink();
              final semName = sem['nombre']?.toString() ?? 'Depósito';
              final region = sem['regionNombre']?.toString() ?? 'Sin Región';
              final zona = sem['zonaNombre']?.toString() ?? 'Sin Zona';

              final items = resourcesBox.values.where((item) => item is Map && item['semaforoId']?.toString() == semKey.toString()).toList();

              return pw.Container(
                margin: const pw.EdgeInsets.only(bottom: 12),
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  color: cardSurfaceColor,
                  border: pw.Border.all(color: borderColor),
                  borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Depósito: $semName (Región: $region | Zona: $zona)', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11, color: textColor)),
                    pw.SizedBox(height: 6),
                    if (items.isEmpty)
                      pw.Text('Sin productos en inventario.', style: pw.TextStyle(fontSize: 10, color: secondaryTextColor))
                    else
                      pw.Table.fromTextArray(
                        headerCount: 1,
                        headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: textColor),
                        cellStyle: pw.TextStyle(fontSize: 9, color: textColor),
                        headerDecoration: pw.BoxDecoration(color: tableHeaderBg),
                        headers: ['Producto', 'Cantidad', 'Unidad', 'Categoría', 'Donante', 'Estado'],
                        data: items.map((item) {
                          final cant = (item['cantidad'] as num?)?.toDouble() ?? 0.0;
                          final unidad = item['unidad_medida']?.toString() ?? 'Unidades';
                          final status = cant <= 5.0 ? 'Crítico' : (cant <= 15.0 ? 'Atención' : 'Óptimo');
                          return [
                            item['nombre']?.toString() ?? '',
                            StorageService.formatCantidad(cant, unidad),
                            unidad,
                            item['categoria']?.toString() ?? '',
                            item['donanteNombre']?.toString() ?? '',
                            status,
                          ];
                        }).toList(),
                      ),
                  ],
                ),
              );
            }),
            pw.Header(
              level: 1,
              margin: const pw.EdgeInsets.only(top: 18, bottom: 8),
              child: pw.Text('Sección 2: Historial Cronológico de Movimientos', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: textColor)),
            ),
            (() {
              final histKeys = historialBox.keys.toList();
              final histList = histKeys.map((k) => historialBox.get(k)).where((h) => h is Map).cast<Map>().toList();
              histList.sort((a, b) => (b['fecha']?.toString() ?? '').compareTo(a['fecha']?.toString() ?? ''));

              if (histList.isEmpty) {
                return pw.Text('No hay movimientos registrados.', style: pw.TextStyle(fontSize: 10, color: secondaryTextColor));
              }

              return pw.Table.fromTextArray(
                headerCount: 1,
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: textColor),
                cellStyle: pw.TextStyle(fontSize: 8, color: textColor),
                headerDecoration: pw.BoxDecoration(color: tableHeaderBg),
                headers: ['Fecha y Hora', 'Tipo', 'Depósito / Ámbito', 'Producto', 'Cantidad', 'Operador', 'Detalle'],
                columnWidths: {
                  0: const pw.FixedColumnWidth(75),
                  1: const pw.FixedColumnWidth(70),
                  2: const pw.FixedColumnWidth(80),
                  3: const pw.FixedColumnWidth(75),
                  4: const pw.FixedColumnWidth(55),
                  5: const pw.FixedColumnWidth(70),
                  6: const pw.FlexColumnWidth(1),
                },
                data: histList.take(100).map((h) {
                  final fechaRaw = h['fecha']?.toString() ?? '';
                  final fechaStr = _formatearFechaHumana(fechaRaw);

                  final rawTipo = h['tipo']?.toString() ?? '';
                  final tipoStr = switch (rawTipo) {
                    'APERTURA_PERIODO' => 'Apertura de Período',
                    'EDITAR_DEPOSITO' => 'Edición de Depósito',
                    'CREAR_DEPOSITO' => 'Creación de Depósito',
                    'ELIMINAR_DEPOSITO' => 'Eliminación de Depósito',
                    'INGRESO' => 'Ingreso',
                    'EGRESO' => 'Egreso',
                    'EDITAR_PRODUCTO' => 'Edición de Producto',
                    'CREAR_DONANTE' => 'Creación de Donante',
                    'EDITAR_DONANTE' => 'Edición de Donante',
                    'REGISTRAR_GESTOR' => 'Registro de Gestor',
                    'REVOCAR_GESTOR' => 'Revocación de Gestor',
                    'CREAR_REGION' => 'Creación de Región',
                    'EDITAR_REGION' => 'Edición de Región',
                    'ELIMINAR_REGION' => 'Eliminación de Región',
                    'CREAR_ZONA' => 'Creación de Zona',
                    'EDITAR_ZONA' => 'Edición de Zona',
                    'ELIMINAR_ZONA' => 'Eliminación de Zona',
                    _ => rawTipo.replaceAll('_', ' ').toLowerCase().split(' ').map((w) => w.isNotEmpty ? '${w[0].toUpperCase()}${w.substring(1)}' : '').join(' '),
                  };

                  final semId = h['semaforoId']?.toString().trim();
                  String depositoStr = 'Sistema / General';
                  if (semId != null && semId.isNotEmpty && semId.toLowerCase() != 'global') {
                    final semData = semaforosBox.get(semId);
                    if (semData != null && semData is Map) {
                      depositoStr = semData['nombre']?.toString() ?? 'Depósito';
                    } else {
                      depositoStr = 'Depósito Eliminado';
                    }
                  }

                  final rawUnidadPdf = h['unidad_medida']?.toString() ?? 'Unidades';
                  final suffixPdf = StorageService.obtenerAbreviaturaUnidad(rawUnidadPdf);
                  final cantidadNum = (h['cantidad'] as num?)?.toDouble() ?? 0.0;
                  final cantidadStrPdf = '${StorageService.formatCantidad(cantidadNum, rawUnidadPdf)} $suffixPdf';
                  
                  String rawDetalle = _limpiarDetalleMovimiento(h);
                  final op = h['operador']?.toString() ?? h['operador_nombre']?.toString() ?? '';
                  final donante = h['donanteNombre']?.toString() ?? h['donante']?.toString() ?? h['donante_nombre']?.toString() ?? '';

                  String detalleStrPdf = rawDetalle;

                  if (rawTipo == 'EGRESO') {
                    final motivoEgreso = h['motivoEgreso']?.toString() ?? 'consumo_comedor';
                    final tipoComida = h['tipoComida']?.toString();
                    final causePrefix = motivoEgreso == 'donacion_externa'
                        ? 'Donación / Derivación directa'
                        : (tipoComida != null && tipoComida.isNotEmpty
                            ? 'Consumo en comedor ($tipoComida)'
                            : 'Consumo en comedor');
                    final opPrefix = (op.isNotEmpty && op != 'Sistema') ? 'Op: $op' : '';

                    if (opPrefix.isNotEmpty && detalleStrPdf.isNotEmpty) {
                      detalleStrPdf = '$causePrefix · $opPrefix - $detalleStrPdf';
                    } else if (opPrefix.isNotEmpty) {
                      detalleStrPdf = '$causePrefix · $opPrefix';
                    } else if (detalleStrPdf.isNotEmpty) {
                      detalleStrPdf = '$causePrefix · $detalleStrPdf';
                    } else {
                      detalleStrPdf = causePrefix;
                    }
                  } else if (rawTipo == 'INGRESO') {
                    if (donante.isNotEmpty && donante != 'Donante Anónimo' && !detalleStrPdf.contains('Donante:')) {
                      if (detalleStrPdf.isNotEmpty) {
                        detalleStrPdf = '$detalleStrPdf (Donante: $donante)';
                      } else {
                        detalleStrPdf = 'Donante: $donante';
                      }
                    }
                  }

                  return [
                    fechaStr,
                    tipoStr,
                    depositoStr,
                    h['producto']?.toString() ?? '',
                    cantidadStrPdf,
                    h['operador']?.toString() ?? h['operador_nombre']?.toString() ?? '',
                    detalleStrPdf,
                  ];
                }).toList(),
              );
            })(),
            pw.Header(
              level: 1,
              margin: const pw.EdgeInsets.only(top: 18, bottom: 8),
              child: pw.Text('Sección 3: Registro de Donantes', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: textColor)),
            ),
            (() {
              final donantesKeys = donantesBox.keys.toList();
              final donantesList = donantesKeys.map((k) => donantesBox.get(k)).where((d) => d is Map).cast<Map>().toList();

              if (donantesList.isEmpty) {
                return pw.Text('No hay donantes registrados.', style: pw.TextStyle(fontSize: 10, color: secondaryTextColor));
              }

              return pw.Table.fromTextArray(
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: textColor),
                cellStyle: pw.TextStyle(fontSize: 9, color: textColor),
                headerDecoration: pw.BoxDecoration(color: tableHeaderBg),
                headers: ['Nombre / Entidad', 'Tipo de Donante', 'Fecha de Registro'],
                columnWidths: {
                  0: const pw.FlexColumnWidth(2),
                  1: const pw.FlexColumnWidth(1.5),
                  2: const pw.FlexColumnWidth(1.5),
                },
                data: donantesList.map((d) {
                  final nombre = d['nombre']?.toString() ?? 'Sin nombre';
                  final tipo = d['tipo']?.toString() ?? 'Particular';
                  final fechaRaw = d['fechaCreacion']?.toString() ?? '';
                  final fechaStr = fechaRaw.isNotEmpty ? _formatearFechaHumana(fechaRaw) : 'N/A';
                  return [nombre, tipo, fechaStr];
                }).toList(),
              );
            })(),
            pw.Header(
              level: 1,
              margin: const pw.EdgeInsets.only(top: 18, bottom: 8),
              child: pw.Text('Sección 4: Registro de Gestores', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: textColor)),
            ),
            (() {
              final usuariosKeys = usuariosBox.keys.toList();
              final usuariosList = usuariosKeys.map((k) => usuariosBox.get(k)).where((u) => u is Map).cast<Map>().toList();

              if (usuariosList.isEmpty) {
                return pw.Text('No hay gestores dados de alta.', style: pw.TextStyle(fontSize: 10, color: secondaryTextColor));
              }

              return pw.Table.fromTextArray(
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: textColor),
                cellStyle: pw.TextStyle(fontSize: 9, color: textColor),
                headerDecoration: pw.BoxDecoration(color: tableHeaderBg),
                headers: ['Identificador de Gestor', 'Estado', 'Fecha de Alta'],
                columnWidths: {
                  0: const pw.FlexColumnWidth(2),
                  1: const pw.FlexColumnWidth(1),
                  2: const pw.FlexColumnWidth(1.5),
                },
                data: usuariosList.map((u) {
                  final username = u['username']?.toString() ?? 'Gestor';
                  final bool activo = (u['estadoActivo'] as bool?) ?? true;
                  final estadoStr = activo ? 'Activo' : 'Revocado';
                  final fechaRaw = u['fechaAlta']?.toString() ?? '';
                  final fechaStr = fechaRaw.isNotEmpty ? _formatearFechaHumana(fechaRaw) : 'N/A';
                  return [username, estadoStr, fechaStr];
                }).toList(),
              );
            })(),
            pw.Wrap(
              crossAxisAlignment: pw.WrapCrossAlignment.start,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Header(
                      level: 1,
                      margin: const pw.EdgeInsets.only(top: 18, bottom: 8),
                      child: pw.Text('Sección 5: Resumen Ejecutivo de Raciones Equivalentes', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: textColor)),
                    ),
                    (() {
                      final histList = historialBox.values.where((h) => h is Map).cast<Map>().toList();
                      final racionesTotales = RacionesService.calcularTotalesPeriodo(histList);
                      final totalPlatos = racionesTotales['platosPrincipales'] ?? 0;
                      final totalMeriendas = racionesTotales['meriendasDesayunos'] ?? 0;
                      final totalRaciones = racionesTotales['totalRaciones'] ?? 0;
                      final donacionExternaVolumen = RacionesService.calcularTotalDonacionExterna(histList);

                      return pw.Container(
                        padding: const pw.EdgeInsets.all(12),
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(color: accentBorderColor, width: 1.5),
                          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
                          color: summaryBoxBgColor,
                        ),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Row(
                              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                              children: [
                                pw.Text('Total Raciones Equivalentes:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12, color: textColor)),
                                pw.Text('$totalRaciones raciones', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12, color: primaryAccentColor)),
                              ],
                            ),
                            pw.SizedBox(height: 6),
                            pw.Divider(color: borderColor),
                            pw.SizedBox(height: 6),
                            pw.Row(
                              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                              children: [
                                pw.Row(
                                  children: [
                                    pw.Container(
                                      width: 5,
                                      height: 5,
                                      decoration: pw.BoxDecoration(
                                        shape: pw.BoxShape.circle,
                                        color: primaryAccentColor,
                                      ),
                                    ),
                                    pw.SizedBox(width: 6),
                                    pw.Text('Platos principales estimados:', style: pw.TextStyle(fontSize: 10, color: textColor)),
                                  ],
                                ),
                                pw.Text('$totalPlatos raciones', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: textColor)),
                              ],
                            ),
                            pw.SizedBox(height: 4),
                            pw.Row(
                              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                              children: [
                                pw.Row(
                                  children: [
                                    pw.Container(
                                      width: 5,
                                      height: 5,
                                      decoration: pw.BoxDecoration(
                                        shape: pw.BoxShape.circle,
                                        color: primaryAccentColor,
                                      ),
                                    ),
                                    pw.SizedBox(width: 6),
                                    pw.Text('Meriendas / desayunos estimados:', style: pw.TextStyle(fontSize: 10, color: textColor)),
                                  ],
                                ),
                                pw.Text('$totalMeriendas raciones', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: textColor)),
                              ],
                            ),
                            if (donacionExternaVolumen.isNotEmpty) ...[
                              pw.SizedBox(height: 8),
                              pw.Divider(color: borderColor),
                              pw.SizedBox(height: 8),
                              pw.Row(
                                crossAxisAlignment: pw.CrossAxisAlignment.start,
                                children: [
                                  pw.Text(
                                    'Mercadería derivada / donación directa: ',
                                    style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: textColor),
                                  ),
                                  pw.Expanded(
                                    child: pw.Text(
                                      donacionExternaVolumen,
                                      style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: primaryAccentColor),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            pw.SizedBox(height: 8),
                            pw.Text(
                              'Nota metodológica y de privacidad: Estimación automática por gramaje estándar según servicio de comida e insumo. Arquitectura Privacy-by-Design sin registro nominal (Ley N° 25.326).',
                              style: pw.TextStyle(fontSize: 8, color: secondaryTextColor),
                            ),
                          ],
                        ),
                      );
                    })(),
                  ],
                ),
              ],
            ),
          ];
        },
      ),
    );

    return pdf.save();
  }

  Future<void> _generarInformePDF(BuildContext context) async {
    final isDarkTheme = Theme.of(context).brightness == Brightness.dark;
    bool localIsDarkMode = true;

    final result = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setDialogState) {
            return AlertDialog(
              backgroundColor: isDarkTheme ? const Color(0xFF1E1E1E) : Colors.white,
              title: Row(
                children: [
                  Icon(localIsDarkMode ? Icons.dark_mode : Icons.print, color: Colors.orange),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Generar Reporte PDF',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: isDarkTheme ? Colors.white : Colors.black87,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Seleccione el modo visual para el informe PDF:',
                      style: TextStyle(color: isDarkTheme ? Colors.white70 : Colors.black87),
                    ),
                    const SizedBox(height: 16),
                    SwitchListTile(
                      title: Text(
                        localIsDarkMode
                            ? 'Modo Oscuro (Lectura en pantalla)'
                            : 'Modo Claro (Ahorro de tinta)',
                      ),
                      subtitle: Text(
                        localIsDarkMode
                            ? 'Ideal para celular y WhatsApp'
                            : 'Optimizado para imprimir en papel',
                      ),
                      secondary: Icon(
                        localIsDarkMode ? Icons.dark_mode : Icons.print,
                        color: Colors.orange,
                      ),
                      value: localIsDarkMode,
                      onChanged: (val) {
                        setDialogState(() {
                          localIsDarkMode = val;
                        });
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, null),
                  child: const Text('Cancelar'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => Navigator.pop(dialogContext, localIsDarkMode),
                  child: const Text('Descargar PDF'),
                ),
              ],
            );
          },
        );
      },
    );

    if (result == null) return;
    final isDarkMode = result;

    final now = DateTime.now();
    final fechaFormateada = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final pdfBytes = await _generarPdfBytes(fechaFormateada, isDarkMode);
    await Printing.sharePdf(
      bytes: pdfBytes,
      filename: 'GSL_Abasto_Reporte_$fechaFormateada.pdf',
    );
  }

  void _mostrarDialogoCierreYReporte(BuildContext context) {
    if (Hive.box('abasto_config_storage').get('current_logged_operator')?.toString().trim().toLowerCase() != 'admin') return;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final semaforosBox = Hive.box('abasto_semaforos_storage');
    final resourcesBox = Hive.box('abasto_local_storage');
    final historialBox = Hive.box('abasto_historial_storage');
    final usuariosBox = Hive.box('abasto_usuarios_storage');

    final warehousesCount = semaforosBox.length;
    final stockItemsCount = resourcesBox.length;
    final movementsCount = historialBox.length;
    final activeOperatorsCount = usuariosBox.values.where((u) => u is Map && u['estadoActivo'] == true).length;

    showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setDialogState) {
            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
              title: Row(
                children: [
                  const Icon(Icons.picture_as_pdf_rounded, color: Colors.orange),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Informe PDF y Cierre de Período',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 460,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Métricas del Período Actual',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: isDark ? Colors.orangeAccent : Colors.orange,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF2A2A2A) : Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: isDark ? Colors.white10 : Colors.grey.shade300),
                        ),
                        child: Column(
                          children: [
                            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                              const Text('Depósitos / Semáforos:', style: TextStyle(fontWeight: FontWeight.w600)),
                              Text('$warehousesCount', style: const TextStyle(fontWeight: FontWeight.bold)),
                            ]),
                            const Divider(height: 12),
                            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                              const Text('Ítems de Stock Registrados:', style: TextStyle(fontWeight: FontWeight.w600)),
                              Text('$stockItemsCount', style: const TextStyle(fontWeight: FontWeight.bold)),
                            ]),
                            const Divider(height: 12),
                            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                              const Text('Movimientos en Historial:', style: TextStyle(fontWeight: FontWeight.w600)),
                              Text('$movementsCount', style: const TextStyle(fontWeight: FontWeight.bold)),
                            ]),
                            const Divider(height: 12),
                            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                              const Text('Gestores Activos:', style: TextStyle(fontWeight: FontWeight.w600)),
                              Text('$activeOperatorsCount', style: const TextStyle(fontWeight: FontWeight.bold)),
                            ]),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.orange,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                        label: const Text('Descargar / Imprimir Informe PDF'),
                        onPressed: () async {
                          try {
                            await _generarInformePDF(context);
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Error al generar PDF: $e'), backgroundColor: Colors.red),
                              );
                            }
                          }
                        },
                      ),
                      const Divider(height: 32),
                      Text(
                        'Cierre de Período y Opciones de Cierre',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: isDark ? Colors.orangeAccent : Colors.orange.shade800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Elige el modo de cierre de período. En ambos casos se genera el informe PDF oficial y se conservan siempre los catálogos operativos (Gestores, Donantes, Regiones, Zonas y Comedores/Depósitos).',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.grey.shade400 : Colors.grey.shade700,
                        ),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.teal.shade700,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.check_circle_rounded, size: 18),
                        label: const Text('Cerrar Mes y Generar PDF (Conservar Stock)'),
                        onPressed: () {
                          showDialog(
                            context: context,
                            builder: (confirmContext) => AlertDialog(
                              backgroundColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                              title: const Text('Confirmar Cierre de Período (Conservar Stock)'),
                              content: const Text(
                                '¿Estás seguro de cerrar el período? Se generará el informe PDF oficial y se limpiará únicamente el historial de movimientos. El stock actual y todos los catálogos (Gestores, Donantes, Regiones, Zonas y Depósitos) se conservarán intactos.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(confirmContext),
                                  child: const Text('Cancelar'),
                                ),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(backgroundColor: Colors.teal, foregroundColor: Colors.white),
                                  onPressed: () async {
                                    Navigator.pop(confirmContext);
                                    Navigator.pop(dialogContext);

                                    try {
                                      await _generarInformePDF(context);
                                    } catch (e) {
                                      print('Error generando informe PDF en cierre de período: $e');
                                    }

                                    final historialBox = Hive.box('abasto_historial_storage');
                                    await CloudSyncService.recordTombstonesForBox('abasto_historial_storage', historialBox.keys);
                                    await historialBox.clear();
                                    await historialBox.flush();

                                    await StorageService.registrarAuditoriaGlobal(
                                      'APERTURA_PERIODO',
                                      'Cierre mensual ejecutado. Saldo de inventario y catálogos vigentes conservados.',
                                      'global',
                                      'Cierre de Período',
                                      0.0,
                                    );

                                    try {
                                      await CloudSyncService.pushToCloud();
                                    } catch (e) {
                                      print('Error sincronizando cierre a la nube: $e');
                                    }

                                    setState(() {
                                      _syncVersion++;
                                    });

                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text('Cierre de período ejecutado. Stock y catálogos conservados.'),
                                          backgroundColor: Colors.green,
                                        ),
                                      );
                                    }
                                  },
                                  child: const Text('Confirmar Cierre'),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red.shade700,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Cerrar Mes y Vaciar Stock en Cero'),
                        onPressed: () {
                          showDialog(
                            context: context,
                            builder: (confirmContext) => AlertDialog(
                              backgroundColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                              title: const Text('Confirmar Cierre y Vaciar Stock'),
                              content: const Text(
                                '¿Estás seguro de cerrar el período y vaciar el stock en cero? Se generará el informe PDF oficial y se limpiarán el historial de movimientos y el inventario actual. Los catálogos (Gestores, Donantes, Regiones, Zonas y Depósitos) se conservarán intactos.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(confirmContext),
                                  child: const Text('Cancelar'),
                                ),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
                                  onPressed: () async {
                                    Navigator.pop(confirmContext);
                                    Navigator.pop(dialogContext);

                                    try {
                                      await _generarInformePDF(context);
                                    } catch (e) {
                                      print('Error generando informe PDF en cierre de período: $e');
                                    }

                                    final historialBox = Hive.box('abasto_historial_storage');
                                    final resourcesBox = Hive.box('abasto_local_storage');
                                    await CloudSyncService.recordTombstonesForBox('abasto_historial_storage', historialBox.keys);
                                    await CloudSyncService.recordTombstonesForBox('abasto_local_storage', resourcesBox.keys);
                                    await historialBox.clear();
                                    await resourcesBox.clear();
                                    await historialBox.flush();
                                    await resourcesBox.flush();

                                    await StorageService.registrarAuditoriaGlobal(
                                      'APERTURA_PERIODO_SIN_STOCK',
                                      'Cierre mensual ejecutado con vaciado de stock en cero. Catálogos vigentes conservados.',
                                      'global',
                                      'Cierre de Período sin Stock',
                                      0.0,
                                    );

                                    try {
                                      await CloudSyncService.pushToCloud();
                                    } catch (e) {
                                      print('Error sincronizando cierre a la nube: $e');
                                    }

                                    setState(() {
                                      _syncVersion++;
                                    });

                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text('Cierre de período ejecutado. Stock vaciado en cero y catálogos conservados.'),
                                          backgroundColor: Colors.green,
                                        ),
                                      );
                                    }
                                  },
                                  child: const Text('Confirmar y Vaciar Stock'),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDark ? Colors.grey.shade800 : Colors.grey.shade300,
                    foregroundColor: isDark ? Colors.white : Colors.black87,
                  ),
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

  void _mostrarDialogoGestionDonantes(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          title: Row(
            children: [
              const Icon(Icons.people_rounded, color: Colors.teal),
              const SizedBox(width: 8),
              Text(
                'Gestión de Donantes',
                style: TextStyle(color: isDark ? Colors.white : Colors.black87),
              ),
            ],
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.teal,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.person_add),
                  label: const Text('Registrar Nuevo Donante'),
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    _mostrarDialogoCrearDonante(context);
                  },
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 250,
                  child: ValueListenableBuilder<Box>(
                    valueListenable: Hive.box('abasto_donantes_storage').listenable(),
                    builder: (context, donantesBox, _) {
                      final keys = donantesBox.keys.toList();
                      if (keys.isEmpty) {
                        return Center(
                          child: Text(
                            'No hay donantes registrados.',
                            style: TextStyle(color: isDark ? Colors.white60 : Colors.black54),
                          ),
                        );
                      }
                      return ListView.builder(
                        shrinkWrap: true,
                        itemCount: keys.length,
                        itemBuilder: (context, index) {
                          final d = donantesBox.get(keys[index]);
                          if (d == null || d is! Map) return const SizedBox.shrink();
                          return Container(
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF2A2A2A) : Colors.grey.shade50,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: isDark ? Colors.white10 : Colors.grey.shade200),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    const CircleAvatar(
                                      radius: 16,
                                      backgroundColor: Colors.teal,
                                      child: Icon(Icons.favorite, color: Colors.white, size: 18),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(d['nombre'] ?? '', style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black87)),
                                          Text('Tipo: ${d['tipo'] ?? 'Particular'}', style: TextStyle(color: isDark ? Colors.white60 : Colors.black54, fontSize: 12)),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    TextButton.icon(
                                      style: TextButton.styleFrom(foregroundColor: Colors.blueAccent),
                                      icon: const Icon(Icons.edit, size: 18),
                                      label: const Text('Editar'),
                                      onPressed: () {
                                        Navigator.pop(dialogContext);
                                        _mostrarDialogoEditarDonante(context, keys[index], d);
                                      },
                                    ),
                                    if (_isAdmin) ...[
                                      const SizedBox(width: 8),
                                      TextButton.icon(
                                        style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
                                        icon: const Icon(Icons.delete, size: 18),
                                        label: const Text('Eliminar'),
                                        onPressed: () async {
                                          final donorName = d['nombre']?.toString() ?? 'Desconocido';
                                          await StorageService.borrarDonante(keys[index].toString());
                                          await StorageService.registrarAuditoriaGlobal(
                                            'ELIMINAR_DONANTE',
                                            'Donor $donorName was removed',
                                            'GLOBAL',
                                            donorName,
                                            0.0,
                                          );
                                          setDialogState(() {});
                                        },
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
                if (_isAdmin) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.redAccent,
                      side: BorderSide(color: Colors.redAccent.withOpacity(0.5)),
                    ),
                    icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                    label: const Text('Resetear Lista de Donantes'),
                    onPressed: () {
                      showDialog(
                        context: context,
                        builder: (confirmContext) => AlertDialog(
                          backgroundColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                          title: const Text('Confirmar Reseteo de Donantes'),
                          content: const Text('¿Estás seguro de resetear la lista completa de donantes? Esta acción borrará todos los donantes registrados y no se puede deshacer.'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(confirmContext),
                              child: const Text('Cancelar'),
                            ),
                                    ElevatedButton(
                              style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
                              onPressed: () async {
                                Navigator.pop(confirmContext);
                                await StorageService.resetDonantes();
                                await StorageService.registrarAuditoriaGlobal(
                                  'RESET_DONANTES',
                                  'Lista de donantes reseteada por administrador',
                                  'global',
                                  'Donantes',
                                  0.0,
                                );
                                try {
                                  await CloudSyncService.pushToCloud();
                                } catch (e) {
                                  print('Error sincronizando reseteo de donantes: $e');
                                }
                                setDialogState(() {});
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Lista de donantes reseteada con éxito.'),
                                      backgroundColor: Colors.green,
                                    ),
                                  );
                                }
                              },
                              child: const Text('Sí, Resetear Donantes'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: isDark ? Colors.grey.shade800 : Colors.grey.shade300,
                foregroundColor: isDark ? Colors.white : Colors.black87,
              ),
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cerrar'),
            ),
          ],
        ),
      ),
    );
  }

  void _mostrarDialogoEditarDonante(BuildContext context, dynamic key, Map donorData) {
    final nombreController = TextEditingController(text: donorData['nombre']?.toString() ?? '');
    String tipoSeleccionado = donorData['tipo']?.toString() ?? 'Particular';
    final oldName = donorData['nombre']?.toString() ?? 'Desconocido';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          title: Row(
            children: [
              const Icon(Icons.edit, color: Colors.teal),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Editar Donante',
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nombreController,
                textCapitalization: TextCapitalization.sentences,
                autofocus: true,
                style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                decoration: InputDecoration(
                  labelText: 'Nombre del Donante / Empresa',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: tipoSeleccionado,
                dropdownColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                decoration: InputDecoration(
                  labelText: 'Tipo de Donante',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                items: ['Particular', 'Empresa'].map((tipo) {
                  return DropdownMenuItem(
                    value: tipo,
                    child: Text(tipo, style: TextStyle(color: isDark ? Colors.white : Colors.black87)),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) {
                    setDialogState(() {
                      tipoSeleccionado = val;
                    });
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final newName = nombreController.text.trim();
                if (newName.isNotEmpty) {
                  final donantesBox = Hive.box('abasto_donantes_storage');
                  final updated = Map<String, dynamic>.from(donorData);
                  updated['nombre'] = newName;
                  updated['tipo'] = tipoSeleccionado;
                  await donantesBox.put(key, updated);
                  await donantesBox.flush();

                  await StorageService.registrarAuditoriaGlobal(
                    'EDITAR_DONANTE',
                    'Donor $oldName updated to $newName',
                    'GLOBAL',
                    newName,
                    0.0,
                  );

                  if (dialogContext.mounted) {
                    Navigator.pop(dialogContext);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Donante actualizado con éxito.'),
                        backgroundColor: Colors.green,
                      ),
                    );
                  }
                }
              },
              child: const Text('Guardar Cambios'),
            ),
          ],
        ),
      ),
    );
  }

  void _mostrarDialogoCrearDonante(BuildContext context) {
    final nombreController = TextEditingController();
    String tipoSeleccionado = 'Particular';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          title: Row(
            children: [
              const Icon(Icons.person_add, color: Colors.teal),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Registrar Nuevo Donante',
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nombreController,
                textCapitalization: TextCapitalization.sentences,
                autofocus: true,
                style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                decoration: InputDecoration(
                  labelText: 'Nombre del Donante / Empresa',
                  hintText: 'Ej. Juan Pérez o Supermercado Sol',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: tipoSeleccionado,
                dropdownColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                decoration: InputDecoration(
                  labelText: 'Tipo de Donante',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                items: ['Particular', 'Empresa'].map((tipo) {
                  return DropdownMenuItem(
                    value: tipo,
                    child: Text(
                      tipo,
                      style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                    ),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) {
                    setDialogState(() {
                      tipoSeleccionado = val;
                    });
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final nombre = nombreController.text.trim();
                if (nombre.isNotEmpty) {
                  await StorageService.guardarDonante(nombre, tipoSeleccionado);
                  if (dialogContext.mounted) {
                    Navigator.pop(dialogContext);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Donante "$nombre" ($tipoSeleccionado) registrado con éxito.'),
                        backgroundColor: Colors.green,
                      ),
                    );
                  }
                }
              },
              child: const Text('Guardar Donante'),
            ),
          ],
        ),
      ),
    );
  }

  void _mostrarDialogoGestionRegionesYZonas(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          title: Row(
            children: [
              const Icon(Icons.map_rounded, color: Colors.orange),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Gestión de Regiones y Zonas',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 450,
            height: 420,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, foregroundColor: Colors.white),
                          icon: const Icon(Icons.add_location_alt),
                          label: const Text('Nueva Región'),
                          onPressed: () {
                            _mostrarDialogoCrearRegion(context, () => setDialogState(() {}));
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(backgroundColor: Colors.teal, foregroundColor: Colors.white),
                          icon: const Icon(Icons.add_location),
                          label: const Text('Nueva Zona'),
                          onPressed: () {
                            _mostrarDialogoCrearZona(context, () => setDialogState(() {}));
                          },
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  Text(
                    'Regiones Registradas:',
                    style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.white70 : Colors.black87),
                  ),
                  const SizedBox(height: 8),
                  ValueListenableBuilder<Box>(
                    valueListenable: Hive.box('abasto_regiones_storage').listenable(),
                    builder: (context, regBox, _) {
                      final keys = regBox.keys.toList();
                      if (keys.isEmpty) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6.0),
                          child: Text('Sin regiones registradas.', style: TextStyle(fontSize: 12, color: isDark ? Colors.white38 : Colors.grey)),
                        );
                      }
                      return ListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: keys.length,
                        itemBuilder: (context, index) {
                          final r = regBox.get(keys[index]);
                          if (r == null || r is! Map) return const SizedBox.shrink();
                          final nombre = r['nombre'] ?? '';
                          return Container(
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF2A2A2A) : Colors.grey.shade50,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: isDark ? Colors.white10 : Colors.grey.shade200),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    const CircleAvatar(radius: 12, backgroundColor: Colors.orange, child: Icon(Icons.public, size: 14, color: Colors.white)),
                                    const SizedBox(width: 10),
                                    Expanded(child: Text(nombre, style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black87))),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    TextButton.icon(
                                      style: TextButton.styleFrom(foregroundColor: Colors.orange, visualDensity: VisualDensity.compact),
                                      icon: const Icon(Icons.edit, size: 16),
                                      label: const Text('Editar'),
                                      onPressed: () {
                                        _mostrarDialogoEditarRegion(context, keys[index].toString(), nombre, () => setDialogState(() {}));
                                      },
                                    ),
                                    if (_isAdmin) ...[
                                      const SizedBox(width: 4),
                                      TextButton.icon(
                                        style: TextButton.styleFrom(foregroundColor: Colors.redAccent, visualDensity: VisualDensity.compact),
                                        icon: const Icon(Icons.delete, size: 16),
                                        label: const Text('Eliminar'),
                                        onPressed: () async {
                                          await StorageService.borrarRegion(keys[index].toString());
                                          setDialogState(() {});
                                        },
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                  const Divider(height: 24),
                  Text(
                    'Zonas Registradas:',
                    style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.white70 : Colors.black87),
                  ),
                  const SizedBox(height: 8),
                  ValueListenableBuilder<Box>(
                    valueListenable: Hive.box('abasto_zonas_storage').listenable(),
                    builder: (context, zonaBox, _) {
                      final keys = zonaBox.keys.toList();
                      if (keys.isEmpty) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6.0),
                          child: Text('Sin zonas registradas.', style: TextStyle(fontSize: 12, color: isDark ? Colors.white38 : Colors.grey)),
                        );
                      }
                      return ListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: keys.length,
                        itemBuilder: (context, index) {
                          final z = zonaBox.get(keys[index]);
                          if (z == null || z is! Map) return const SizedBox.shrink();
                          final nombre = z['nombre'] ?? '';
                          final regNombre = z['regionNombre']?.toString() ?? '';
                          return Container(
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF2A2A2A) : Colors.grey.shade50,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: isDark ? Colors.white10 : Colors.grey.shade200),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    const CircleAvatar(radius: 12, backgroundColor: Colors.teal, child: Icon(Icons.place, size: 14, color: Colors.white)),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(nombre, style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black87)),
                                          if (regNombre.isNotEmpty)
                                            Text('Región: $regNombre', style: TextStyle(fontSize: 11, color: isDark ? Colors.white54 : Colors.black54)),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    TextButton.icon(
                                      style: TextButton.styleFrom(foregroundColor: Colors.teal, visualDensity: VisualDensity.compact),
                                      icon: const Icon(Icons.edit, size: 16),
                                      label: const Text('Editar'),
                                      onPressed: () {
                                        final regId = z['regionId']?.toString();
                                        _mostrarDialogoEditarZona(context, keys[index].toString(), nombre, regId, regNombre, () => setDialogState(() {}));
                                      },
                                    ),
                                    if (_isAdmin) ...[
                                      const SizedBox(width: 4),
                                      TextButton.icon(
                                        style: TextButton.styleFrom(foregroundColor: Colors.redAccent, visualDensity: VisualDensity.compact),
                                        icon: const Icon(Icons.delete, size: 16),
                                        label: const Text('Eliminar'),
                                        onPressed: () async {
                                          await StorageService.borrarZona(keys[index].toString());
                                          setDialogState(() {});
                                        },
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                  if (_isAdmin) ...[
                  const Divider(height: 24),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.redAccent,
                      side: BorderSide(color: Colors.redAccent.withOpacity(0.5)),
                    ),
                    icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                    label: const Text('Resetear Zonas y Regiones'),
                    onPressed: () {
                      showDialog(
                        context: context,
                        builder: (confirmContext) => AlertDialog(
                          backgroundColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                          title: const Text('Confirmar Reseteo de Zonas y Regiones'),
                          content: const Text('¿Estás seguro de resetear todas las zonas y regiones? Esta acción borrará la configuración geográfica registrada y no se puede deshacer.'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(confirmContext),
                              child: const Text('Cancelar'),
                            ),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
                              onPressed: () async {
                                Navigator.pop(confirmContext);
                                await StorageService.resetZonasYRegiones();
                                await StorageService.registrarAuditoriaGlobal(
                                  'RESET_REGIONES_ZONAS',
                                  'Zonas y regiones reseteadas por administrador',
                                  'global',
                                  'Zonas/Regiones',
                                  0.0,
                                );
                                try {
                                  await CloudSyncService.pushToCloud();
                                } catch (e) {
                                  print('Error sincronizando reseteo de zonas y regiones: $e');
                                }
                                setDialogState(() {});
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Zonas y regiones reseteadas con éxito.'),
                                      backgroundColor: Colors.green,
                                    ),
                                  );
                                }
                              },
                              child: const Text('Sí, Resetear Zonas y Regiones'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: isDark ? Colors.grey.shade800 : Colors.grey.shade300,
                foregroundColor: isDark ? Colors.white : Colors.black87,
              ),
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cerrar'),
            ),
          ],
        ),
      ),
    );
  }

  void _mostrarDialogoCrearRegion(BuildContext context, VoidCallback onSaved) {
    final controller = TextEditingController();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
        title: Row(
          children: [
            const Icon(Icons.add_location_alt, color: Colors.orange),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Registrar Nueva Región',
                style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: TextField(
          controller: controller,
          textCapitalization: TextCapitalization.sentences,
          autofocus: true,
          style: TextStyle(color: isDark ? Colors.white : Colors.black87),
          decoration: InputDecoration(
            labelText: 'Nombre de la Región',
            hintText: 'Ej. Región Pampeana, Región NOA...',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, foregroundColor: Colors.white),
            onPressed: () async {
              final nombre = controller.text.trim();
              if (nombre.isNotEmpty) {
                final id = DateTime.now().millisecondsSinceEpoch.toString();
                await StorageService.guardarRegion(id, nombre);
                if (ctx.mounted) Navigator.pop(ctx);
                onSaved();
              }
            },
            child: const Text('Guardar Región'),
          ),
        ],
      ),
    );
  }

  void _mostrarDialogoCrearZona(BuildContext context, VoidCallback onSaved) {
    final controller = TextEditingController();
    String? selectedRegionId;
    String? selectedRegionNombre;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          title: Row(
            children: [
              const Icon(Icons.add_location, color: Colors.teal),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Registrar Nueva Zona',
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                textCapitalization: TextCapitalization.sentences,
                autofocus: true,
                style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                decoration: InputDecoration(
                  labelText: 'Nombre de la Zona',
                  hintText: 'Ej. Zona Norte, Zona Centro...',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 16),
              ValueListenableBuilder<Box>(
                valueListenable: Hive.box('abasto_regiones_storage').listenable(),
                builder: (context, regBox, _) {
                  final keys = regBox.keys.toList();
                  return DropdownButtonFormField<String>(
                    initialValue: selectedRegionId,
                    dropdownColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                    decoration: InputDecoration(
                      labelText: 'Región Padre (Opcional)',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    items: [
                      const DropdownMenuItem<String>(value: null, child: Text('Sin Región Padre')),
                      ...keys.map((k) {
                        final r = regBox.get(k);
                        return DropdownMenuItem<String>(
                          value: k.toString(),
                          child: Text(r['nombre'] ?? ''),
                        );
                      }),
                    ],
                    onChanged: (val) {
                      setDlgState(() {
                        selectedRegionId = val;
                        if (val != null) {
                          final r = regBox.get(val);
                          selectedRegionNombre = r?['nombre']?.toString();
                        } else {
                          selectedRegionNombre = null;
                        }
                      });
                    },
                  );
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.teal, foregroundColor: Colors.white),
              onPressed: () async {
                final nombre = controller.text.trim();
                if (nombre.isNotEmpty) {
                  final id = DateTime.now().millisecondsSinceEpoch.toString();
                  await StorageService.guardarZona(id, nombre, selectedRegionId, selectedRegionNombre);
                  if (ctx.mounted) Navigator.pop(ctx);
                  onSaved();
                }
              },
              child: const Text('Guardar Zona'),
            ),
          ],
        ),
      ),
    );
  }

  void _mostrarDialogoEditarRegion(BuildContext context, String id, String nombreActual, VoidCallback onSaved) {
    final controller = TextEditingController(text: nombreActual);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
        title: Row(
          children: [
            const Icon(Icons.edit, color: Colors.orange),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Editar Región',
                style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: TextField(
          controller: controller,
          textCapitalization: TextCapitalization.sentences,
          autofocus: true,
          style: TextStyle(color: isDark ? Colors.white : Colors.black87),
          decoration: InputDecoration(
            labelText: 'Nombre de la Región',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, foregroundColor: Colors.white),
            onPressed: () async {
              final nombre = controller.text.trim();
              if (nombre.isNotEmpty) {
                await StorageService.editarRegion(id, nombre);
                if (ctx.mounted) Navigator.pop(ctx);
                onSaved();
              }
            },
            child: const Text('Guardar Cambios'),
          ),
        ],
      ),
    );
  }

  void _mostrarDialogoEditarZona(BuildContext context, String id, String nombreActual, String? regionIdActual, String? regionNombreActual, VoidCallback onSaved) {
    final controller = TextEditingController(text: nombreActual);
    String? selectedRegionId = regionIdActual;
    String? selectedRegionNombre = regionNombreActual;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          title: Row(
            children: [
              const Icon(Icons.edit, color: Colors.teal),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Editar Zona',
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                textCapitalization: TextCapitalization.sentences,
                autofocus: true,
                style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                decoration: InputDecoration(
                  labelText: 'Nombre de la Zona',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 16),
              ValueListenableBuilder<Box>(
                valueListenable: Hive.box('abasto_regiones_storage').listenable(),
                builder: (context, regBox, _) {
                  final keys = regBox.keys.toList();
                  return DropdownButtonFormField<String>(
                    value: selectedRegionId?.isNotEmpty == true ? selectedRegionId : null,
                    dropdownColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                    decoration: InputDecoration(
                      labelText: 'Región Padre (Opcional)',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    items: [
                      const DropdownMenuItem<String>(value: null, child: Text('Sin Región Padre')),
                      ...keys.map((k) {
                        final r = regBox.get(k);
                        return DropdownMenuItem<String>(
                          value: k.toString(),
                          child: Text(r['nombre'] ?? ''),
                        );
                      }),
                    ],
                    onChanged: (val) {
                      setDlgState(() {
                        selectedRegionId = val;
                        if (val != null) {
                          final r = regBox.get(val);
                          selectedRegionNombre = r?['nombre']?.toString();
                        } else {
                          selectedRegionNombre = null;
                        }
                      });
                    },
                  );
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.teal, foregroundColor: Colors.white),
              onPressed: () async {
                final nombre = controller.text.trim();
                if (nombre.isNotEmpty) {
                  await StorageService.editarZona(id, nombre, selectedRegionId ?? '', selectedRegionNombre ?? '');
                  if (ctx.mounted) Navigator.pop(ctx);
                  onSaved();
                }
              },
              child: const Text('Guardar Cambios'),
            ),
          ],
        ),
      ),
    );
  }
}

class LoginScreen extends StatefulWidget {
  final Function(String username) onLoginSuccess;

  const LoginScreen({super.key, required this.onLoginSuccess});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _userController = TextEditingController();
  final _tokenController = TextEditingController();
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkMagicLinkActivation();
    });
  }

  void _checkMagicLinkActivation() {
    try {
      final uri = Uri.base;
      final queryParams = uri.queryParameters;
      final tokenParam = queryParams['t'] ?? queryParams['token'];

      if (tokenParam != null && tokenParam.isNotEmpty) {
        try {
          final plaintext = decryptPayload(tokenParam);
          final parts = plaintext.split('|');
          if (parts.length != 2) throw Exception('Invalid payload format');
          final user = parts[0];
          final seed = parts[1];

          if (user.isNotEmpty && seed.isNotEmpty) {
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
          } else {
            throw Exception('Missing user or seed fields in decoded payload');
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
      // General error fallback
    }
  }

  @override
  void dispose() {
    _userController.dispose();
    _tokenController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Center(
        child: SingleChildScrollView(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 400),
            padding: const EdgeInsets.all(24),
            margin: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.1),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
              border: Border.all(
                color: isDark ? Colors.white12 : Colors.grey.shade200,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 70,
                    height: 70,
                    decoration: BoxDecoration(
                      color: Colors.orange,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(Icons.volunteer_activism, size: 48, color: Colors.white),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Bienvenido/a',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Ponga sus credenciales',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: isDark ? Colors.white60 : Colors.black54,
                  ),
                ),
                const SizedBox(height: 16),
                ValueListenableBuilder<Box>(
                  valueListenable: Hive.box('abasto_config_storage').listenable(),
                  builder: (context, configBox, _) {
                    final isLinked = configBox.get('is_linked') ?? true;
                    if (!isLinked) {
                      final seed = configBox.get('totp_secret_seed')?.toString() ?? 'JBSWY3DPEHPK3PXP';
                      final user = configBox.get('active_operator_name')?.toString() ?? 'Gestor';
                      final cleanSeed = seed.replaceAll('=', '');
                      final otpUriStr = 'otpauth://totp/Abasto:$user?secret=$cleanSeed&issuer=ProyectoAbasto';

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 16.0),
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.orange,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(Icons.qr_code_scanner, size: 20),
                          label: const Text('Vincular con Google Authenticator'),
                          onPressed: () async {
                            final uri = Uri.parse(otpUriStr);
                            try {
                              if (await canLaunchUrl(uri)) {
                                await launchUrl(uri, mode: LaunchMode.externalApplication);
                              } else {
                                await launchUrl(uri, mode: LaunchMode.externalApplication);
                              }
                            } catch (_) {}
                            configBox.put('is_linked', true);
                            configBox.flush();
                            setState(() {});
                          },
                        ),
                      );
                    }
                    return const SizedBox.shrink();
                  },
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: _userController,
                  textCapitalization: TextCapitalization.none,
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.person),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _tokenController,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.security),
                    counterText: '',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                if (_errorMsg != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _errorMsg!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold),
                  ),
                ],
                const SizedBox(height: 24),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () {
                    final user = _userController.text.trim();
                    final token = _tokenController.text.trim();

                    // Step A: Read entered Username and Key. If either is empty, reject immediately.
                    if (user.isEmpty || token.isEmpty) {
                      setState(() {
                        _errorMsg = 'Complete todos los campos.';
                        _tokenController.clear();
                      });
                      return;
                    }

                    // CRITICAL FIX: Restore developer bypass unconditionally at the top before seed evaluation
                    if (user == 'admin' && token == '123456') {
                      setState(() {
                        _errorMsg = null;
                      });
                      final configBox = Hive.box('abasto_config_storage');
                      configBox.put('active_operator_name', 'admin');
                      configBox.put('current_logged_operator', 'admin');
                      configBox.flush();
                      widget.onLoginSuccess('admin');
                      return;
                    }

                    // Step B: Fetch operator-specific seed 'seed_${user}' from 'abasto_config_storage' Hive box.
                    final configBox = Hive.box('abasto_config_storage');
                    final operatorSeed = configBox.get('seed_$user') ?? configBox.get('totp_secret_seed');

                    if (operatorSeed == null || operatorSeed.toString().isEmpty) {
                      setState(() {
                        _errorMsg = 'Credenciales inválidas o usuario no registrado.';
                        _tokenController.clear();
                      });
                      return;
                    }

                    // Step C: Cryptographic Matching against operator seed
                    try {
                      final cleanSeed = operatorSeed.toString().replaceAll('=', '');
                      final expectedToken = OTP.generateTOTPCodeString(
                        cleanSeed,
                        DateTime.now().millisecondsSinceEpoch,
                        length: 6,
                        interval: 30,
                        algorithm: Algorithm.SHA1,
                        isGoogle: true,
                      );

                      if (token == expectedToken) {
                        setState(() {
                          _errorMsg = null;
                        });
                        configBox.put('active_operator_name', user);
                        configBox.put('current_logged_operator', user);
                        configBox.flush();
                        widget.onLoginSuccess(user);
                        return;
                      } else {
                        setState(() {
                          _errorMsg = 'Identificador o código TOTP incorrecto.';
                          _tokenController.clear();
                        });
                        return;
                      }
                    } catch (e) {
                      setState(() {
                        _errorMsg = 'Error al validar token criptográfico.';
                        _tokenController.clear();
                      });
                      return;
                    }
                  },
                  child: const Text('Ingresar', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ],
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
  String? _selectedRegionFilter;
  String? _selectedZonaFilter;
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

  void _mostrarDialogoHistorialComedor(BuildContext context, String semaforoId, String comedorNombre) {
    final isDark = widget.isDarkMode;
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
        title: Row(
          children: [
            const Icon(Icons.history_rounded, color: Colors.orange),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Historial: $comedorNombre',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : Colors.black87,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 500,
          height: 500,
          child: ValueListenableBuilder<Box>(
            valueListenable: Hive.box('abasto_historial_storage').listenable(),
            builder: (context, historialBox, _) {
              final allKeys = historialBox.keys.toList();
              final filteredKeys = allKeys.where((key) {
                final item = historialBox.get(key);
                if (item == null || item is! Map) return false;
                final itemSemaforo = item['semaforoId']?.toString().toLowerCase() ?? '';
                return itemSemaforo == semaforoId.toLowerCase();
              }).toList();

              filteredKeys.sort((a, b) => b.toString().compareTo(a.toString()));

              if (filteredKeys.isEmpty) {
                return Center(
                  child: Text(
                    'No hay movimientos registrados para este comedor.',
                    style: TextStyle(color: isDark ? Colors.white60 : Colors.black54),
                  ),
                );
              }

              return ListView.builder(
                itemCount: filteredKeys.length,
                itemBuilder: (context, index) {
                  final key = filteredKeys[index];
                  final item = historialBox.get(key);
                  if (item == null || item is! Map) return const SizedBox.shrink();

                  final producto = item['producto']?.toString() ?? 'Producto';
                  final cantidad = (item['cantidad'] as num?)?.toDouble() ?? 0.0;
                  final rawUnidad = item['unidad_medida']?.toString() ?? 'Unidades';
                  final String suffix = switch (rawUnidad) {
                    'Kilogramos (kg)' => 'kg',
                    'Litros (L)' => 'L',
                    'Pares' => 'pares',
                    _ => rawUnidad.toLowerCase().contains('kg') ? 'kg' : rawUnidad.toLowerCase().contains('litr') ? 'L' : rawUnidad.toLowerCase().contains('par') ? 'pares' : 'un.',
                  };
                  final tipo = item['tipo']?.toString() ?? 'INGRESO';
                  final detalle = item['detalle']?.toString() ?? '';
                  final operador = item['operador']?.toString() ?? item['operador_nombre']?.toString() ?? 'Sistema';
                  final fechaRaw = item['fecha']?.toString() ?? '';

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
                  }

                  return Container(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF2A2A2A) : Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: isDark ? Colors.white10 : Colors.grey.shade200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 14,
                              backgroundColor: actionColor.withValues(alpha: 0.2),
                              child: Icon(actionIcon, color: actionColor, size: 14),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                producto,
                                style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black87),
                              ),
                            ),
                            Text(
                              amountText,
                              style: TextStyle(fontWeight: FontWeight.bold, color: actionColor, fontSize: 13),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Tipo: $tipo • Op: $operador',
                          style: TextStyle(fontSize: 11, color: isDark ? Colors.orangeAccent : Colors.orange.shade800, fontWeight: FontWeight.w600),
                        ),
                        if (detalle.isNotEmpty)
                          Text(
                            detalle,
                            style: TextStyle(fontSize: 11, color: isDark ? Colors.white60 : Colors.black54),
                          ),
                        const SizedBox(height: 2),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            fechaStr,
                            style: TextStyle(fontSize: 10, color: isDark ? Colors.white38 : Colors.black45),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: isDark ? Colors.grey.shade800 : Colors.grey.shade300,
              foregroundColor: isDark ? Colors.white : Colors.black87,
            ),
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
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

  void _mostrarDialogoCrearSemaforo(BuildContext context) {
    final nombreController = TextEditingController();
    final descController = TextEditingController();
    String? selectedRegionId;
    String? selectedRegionNombre;
    String? selectedZonaId;
    String? selectedZonaNombre;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          title: Row(
            children: [
              const Icon(Icons.warehouse, color: Colors.orange),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Crear Nuevo Depósito / Semáforo',
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nombreController,
                  textCapitalization: TextCapitalization.sentences,
                  autofocus: true,
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  decoration: InputDecoration(
                    labelText: 'Nombre del Depósito',
                    hintText: 'Ej. Depósito Norte, Comedor Sur',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: descController,
                  textCapitalization: TextCapitalization.sentences,
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  decoration: InputDecoration(
                    labelText: 'Descripción breve',
                    hintText: 'Ej. Ubicado en calle principal, zona norte',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 16),
                ValueListenableBuilder<Box>(
                  valueListenable: Hive.box('abasto_regiones_storage').listenable(),
                  builder: (context, regBox, _) {
                    final keys = regBox.keys.toList();
                    return DropdownButtonFormField<String>(
                      initialValue: selectedRegionId,
                      dropdownColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                      decoration: InputDecoration(
                        labelText: 'Región (Opcional)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      items: [
                        const DropdownMenuItem<String>(value: null, child: Text('Sin Región / Ninguna')),
                        ...keys.map((k) {
                          final r = regBox.get(k);
                          return DropdownMenuItem<String>(
                            value: k.toString(),
                            child: Text(r['nombre'] ?? ''),
                          );
                        }),
                      ],
                      onChanged: (val) {
                        setDialogState(() {
                          selectedRegionId = val;
                          if (val != null) {
                            final r = regBox.get(val);
                            selectedRegionNombre = r?['nombre']?.toString();
                          } else {
                            selectedRegionNombre = null;
                          }
                          selectedZonaId = null;
                          selectedZonaNombre = null;
                        });
                      },
                    );
                  },
                ),
                const SizedBox(height: 16),
                ValueListenableBuilder<Box>(
                  valueListenable: Hive.box('abasto_zonas_storage').listenable(),
                  builder: (context, zonaBox, _) {
                    final keys = zonaBox.keys.toList();
                    final filteredKeys = keys.where((k) {
                      final z = zonaBox.get(k);
                      if (selectedRegionId == null || selectedRegionId!.isEmpty) return true;
                      return z['regionId']?.toString() == selectedRegionId;
                    }).toList();

                    return DropdownButtonFormField<String>(
                      initialValue: selectedZonaId,
                      dropdownColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                      decoration: InputDecoration(
                        labelText: 'Zona (Opcional)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      items: [
                        const DropdownMenuItem<String>(value: null, child: Text('Sin Zona / Ninguna')),
                        ...filteredKeys.map((k) {
                          final z = zonaBox.get(k);
                          return DropdownMenuItem<String>(
                            value: k.toString(),
                            child: Text(z['nombre'] ?? ''),
                          );
                        }),
                      ],
                      onChanged: (val) {
                        setDialogState(() {
                          selectedZonaId = val;
                          if (val != null) {
                            final z = zonaBox.get(val);
                            selectedZonaNombre = z?['nombre']?.toString();
                          } else {
                            selectedZonaNombre = null;
                          }
                        });
                      },
                    );
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final nombre = nombreController.text.trim();
                final desc = descController.text.trim();
                if (nombre.isNotEmpty) {
                  final id = DateTime.now().millisecondsSinceEpoch.toString();
                  await StorageService.guardarSemaforo(
                    id,
                    nombre,
                    desc,
                    selectedZonaId,
                    selectedZonaNombre,
                    selectedRegionId,
                    selectedRegionNombre,
                  );
                  if (dialogContext.mounted) {
                    Navigator.pop(dialogContext);
                    _updateSelectedSemaforo(id);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Depósito "$nombre" creado con éxito.'),
                        backgroundColor: Colors.green,
                      ),
                    );
                  }
                }
              },
              child: const Text('Crear'),
            ),
          ],
        ),
      ),
    );
  }

  void _mostrarDialogoCrearDonante(BuildContext context) {
    final nombreController = TextEditingController();
    String tipoSeleccionado = 'Particular';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          title: Row(
            children: [
              const Icon(Icons.person_add, color: Colors.teal),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Registrar Nuevo Donante',
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nombreController,
                textCapitalization: TextCapitalization.sentences,
                autofocus: true,
                style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                decoration: InputDecoration(
                  labelText: 'Nombre del Donante / Empresa',
                  hintText: 'Ej. Juan Pérez o Supermercado Sol',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: tipoSeleccionado,
                dropdownColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                decoration: InputDecoration(
                  labelText: 'Tipo de Donante',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                items: ['Particular', 'Empresa'].map((tipo) {
                  return DropdownMenuItem(
                    value: tipo,
                    child: Text(
                      tipo,
                      style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                    ),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) {
                    setDialogState(() {
                      tipoSeleccionado = val;
                    });
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final nombre = nombreController.text.trim();
                if (nombre.isNotEmpty) {
                  await StorageService.guardarDonante(nombre, tipoSeleccionado);
                  if (dialogContext.mounted) {
                    Navigator.pop(dialogContext);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Donante "$nombre" ($tipoSeleccionado) registrado con éxito.'),
                        backgroundColor: Colors.green,
                      ),
                    );
                  }
                }
              },
              child: const Text('Guardar Donante'),
            ),
          ],
        ),
      ),
    );
  }

  void _mostrarDialogoEditarSemaforo(BuildContext context, String id, String nombreActual, String descActual) {
    final semaforosBox = Hive.box('abasto_semaforos_storage');
    final currentData = semaforosBox.get(id);
    final nombreController = TextEditingController(text: nombreActual);
    final descController = TextEditingController(text: descActual);

    String? selectedRegionId = (currentData is Map && currentData['regionId'] != null && currentData['regionId'].toString().isNotEmpty) ? currentData['regionId'].toString() : null;
    String? selectedRegionNombre = (currentData is Map) ? currentData['regionNombre']?.toString() : null;
    String? selectedZonaId = (currentData is Map && currentData['zonaId'] != null && currentData['zonaId'].toString().isNotEmpty) ? currentData['zonaId'].toString() : null;
    String? selectedZonaNombre = (currentData is Map) ? currentData['zonaNombre']?.toString() : null;

    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          title: Row(
            children: [
              const Icon(Icons.edit, color: Colors.orange),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Editar Depósito / Semáforo',
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nombreController,
                  textCapitalization: TextCapitalization.sentences,
                  autofocus: true,
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  decoration: InputDecoration(
                    labelText: 'Nombre del Depósito',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: descController,
                  textCapitalization: TextCapitalization.sentences,
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  decoration: InputDecoration(
                    labelText: 'Descripción breve',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 16),
                ValueListenableBuilder<Box>(
                  valueListenable: Hive.box('abasto_regiones_storage').listenable(),
                  builder: (context, regBox, _) {
                    final keys = regBox.keys.toList();
                    return DropdownButtonFormField<String>(
                      initialValue: selectedRegionId,
                      dropdownColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                      decoration: InputDecoration(
                        labelText: 'Región (Opcional)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      items: [
                        const DropdownMenuItem<String>(value: null, child: Text('Sin Región / Ninguna')),
                        ...keys.map((k) {
                          final r = regBox.get(k);
                          return DropdownMenuItem<String>(
                            value: k.toString(),
                            child: Text(r['nombre'] ?? ''),
                          );
                        }),
                      ],
                      onChanged: (val) {
                        setDialogState(() {
                          selectedRegionId = val;
                          if (val != null) {
                            final r = regBox.get(val);
                            selectedRegionNombre = r?['nombre']?.toString();
                          } else {
                            selectedRegionNombre = null;
                          }
                          selectedZonaId = null;
                          selectedZonaNombre = null;
                        });
                      },
                    );
                  },
                ),
                const SizedBox(height: 16),
                ValueListenableBuilder<Box>(
                  valueListenable: Hive.box('abasto_zonas_storage').listenable(),
                  builder: (context, zonaBox, _) {
                    final keys = zonaBox.keys.toList();
                    final filteredKeys = keys.where((k) {
                      final z = zonaBox.get(k);
                      if (selectedRegionId == null || selectedRegionId!.isEmpty) return true;
                      return z['regionId']?.toString() == selectedRegionId;
                    }).toList();

                    return DropdownButtonFormField<String>(
                      initialValue: selectedZonaId,
                      dropdownColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                      decoration: InputDecoration(
                        labelText: 'Zona (Opcional)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      items: [
                        const DropdownMenuItem<String>(value: null, child: Text('Sin Zona / Ninguna')),
                        ...filteredKeys.map((k) {
                          final z = zonaBox.get(k);
                          return DropdownMenuItem<String>(
                            value: k.toString(),
                            child: Text(z['nombre'] ?? ''),
                          );
                        }),
                      ],
                      onChanged: (val) {
                        setDialogState(() {
                          selectedZonaId = val;
                          if (val != null) {
                            final z = zonaBox.get(val);
                            selectedZonaNombre = z?['nombre']?.toString();
                          } else {
                            selectedZonaNombre = null;
                          }
                        });
                      },
                    );
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final nuevoNombre = nombreController.text.trim();
                final nuevaDesc = descController.text.trim();
                if (nuevoNombre.isNotEmpty) {
                  await StorageService.editarSemaforo(
                    id,
                    nuevoNombre,
                    nuevaDesc,
                    selectedZonaId ?? '',
                    selectedZonaNombre ?? '',
                    selectedRegionId ?? '',
                    selectedRegionNombre ?? '',
                  );
                  if (dialogContext.mounted) {
                    Navigator.pop(dialogContext);
                    setState(() {});
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Depósito actualizado con éxito.'),
                        backgroundColor: Colors.green,
                      ),
                    );
                  }
                }
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmarBorrarSemaforo(BuildContext context, String id, String nombre) {
    if (Hive.box('abasto_config_storage').get('current_logged_operator')?.toString().trim().toLowerCase() != 'admin') return;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
        title: Row(
          children: [
            const Icon(Icons.delete, color: Colors.red),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Eliminar Depósito',
                style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: Text(
          '¿Estás seguro de eliminar el depósito "$nombre"? Se borrarán también todos los recursos registrados en él.',
          style: TextStyle(color: isDark ? Colors.white70 : Colors.black87),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              await StorageService.borrarSemaforo(id);
              if (dialogContext.mounted) {
                Navigator.pop(dialogContext);
                final semaforosBox = Hive.box('abasto_semaforos_storage');
                final configBox = Hive.box('abasto_config_storage');
                final tombstones = configBox.get('deleted_tombstones_abasto_semaforos_storage');
                List<String> tombstoneList = (tombstones is List) ? tombstones.map((e) => e.toString()).toList() : [];
                final remainingKeys = semaforosBox.keys.map((k) => k.toString()).where((k) => !tombstoneList.contains(k)).toList();
                _updateSelectedSemaforo(remainingKeys.isNotEmpty ? remainingKeys.first : null);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Depósito y sus recursos eliminados.'),
                    backgroundColor: Colors.redAccent,
                  ),
                );
              }
            },
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
  }

  void _mostrarDialogoEditarProducto(BuildContext context, dynamic key, Map item) {
    final nombreController = TextEditingController(text: item['nombre']?.toString() ?? '');
    final cantidadController = TextEditingController(text: (item['cantidad'] as num?)?.toString() ?? '0');
    
    String selectedCategoria = item['categoria']?.toString() ?? 'Alimentos';
    if (!['Alimentos', 'Ropa', 'Higiene', 'Ropa y Abrigo'].contains(selectedCategoria)) {
      selectedCategoria = 'Alimentos';
    }
    
    String selectedDonante = item['donanteNombre']?.toString() ?? 'Donante Anónimo';
    final unidadMedida = item['unidad_medida']?.toString() ?? 'Unidades';
    final semaforoId = item['semaforoId']?.toString() ?? 'global';
    
    final isDark = Theme.of(context).brightness == Brightness.dark;
    String? errorMessage;

    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          title: Row(
            children: [
              const Icon(Icons.edit, color: Colors.orange),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Editar Producto: ${item['nombre']}',
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: nombreController,
                  textCapitalization: TextCapitalization.sentences,
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  decoration: InputDecoration(
                    labelText: 'Nombre del Producto',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  value: ['Alimentos', 'Ropa', 'Higiene'].contains(selectedCategoria) ? selectedCategoria : 'Alimentos',
                  dropdownColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                  decoration: InputDecoration(
                    labelText: 'Categoría',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'Alimentos', child: Text('Alimentos')),
                    DropdownMenuItem(value: 'Ropa', child: Text('Ropa')),
                    DropdownMenuItem(value: 'Higiene', child: Text('Higiene')),
                  ],
                  onChanged: (val) {
                    if (val != null) {
                      setDialogState(() {
                        selectedCategoria = val;
                      });
                    }
                  },
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: cantidadController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  decoration: InputDecoration(
                    labelText: 'Cantidad ($unidadMedida)',
                    hintText: 'Ej. 10.5 o 10,5',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 16),
                ValueListenableBuilder<Box>(
                  valueListenable: Hive.box('abasto_donantes_storage').listenable(),
                  builder: (context, donantesBox, _) {
                    List<String> donantesList = ['Donante Anónimo'];
                    for (var dKey in donantesBox.keys) {
                      final donante = donantesBox.get(dKey);
                      if (donante != null && donante is Map) {
                        final nombre = donante['nombre']?.toString();
                        final tipo = donante['tipo']?.toString();
                        if (nombre != null && nombre.isNotEmpty) {
                          donantesList.add('$nombre ($tipo)');
                        }
                      }
                    }
                    if (!donantesList.contains(selectedDonante)) {
                      final match = donantesList.firstWhere(
                        (d) => d.startsWith(selectedDonante),
                        orElse: () => 'Donante Anónimo',
                      );
                      selectedDonante = match;
                    }

                    return DropdownButtonFormField<String>(
                      value: selectedDonante,
                      dropdownColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                      decoration: InputDecoration(
                        labelText: 'Donante',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      items: donantesList.map((d) {
                        return DropdownMenuItem(
                          value: d,
                          child: Text(d, style: TextStyle(color: isDark ? Colors.white : Colors.black87)),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setDialogState(() {
                            selectedDonante = val;
                          });
                        }
                      },
                    );
                  },
                ),
                if (errorMessage != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    errorMessage!,
                    style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final nombreNuevo = nombreController.text.trim();
                final rawCantidad = cantidadController.text.trim().replaceAll(',', '.');
                final cantidadNueva = double.tryParse(rawCantidad);

                if (nombreNuevo.isEmpty) {
                  setDialogState(() {
                    errorMessage = 'El nombre no puede estar vacío.';
                  });
                  return;
                }
                if (cantidadNueva == null || cantidadNueva < 0) {
                  setDialogState(() {
                    errorMessage = 'Ingrese una cantidad válida.';
                  });
                  return;
                }

                final box = Hive.box('abasto_local_storage');
                final existingMap = Map<dynamic, dynamic>.from(item);
                
                final nombreAnterior = existingMap['nombre']?.toString() ?? nombreNuevo;
                final cantidadAnterior = (existingMap['cantidad'] as num?)?.toDouble() ?? 0.0;
                final categoriaAnterior = existingMap['categoria']?.toString() ?? 'Alimentos';
                final donanteAnterior = existingMap['donanteNombre']?.toString() ?? 'Donante Anónimo';

                final suffixEdit = StorageService.obtenerAbreviaturaUnidad(unidadMedida);

                List<String> cambios = [];
                if (nombreAnterior != nombreNuevo) {
                  cambios.add('se actualizó el nombre de "$nombreAnterior" a "$nombreNuevo"');
                }
                if (cantidadAnterior != cantidadNueva) {
                  cambios.add('se ajustó el stock de $nombreNuevo de ${cantidadAnterior.toStringAsFixed(1)} $suffixEdit a ${cantidadNueva.toStringAsFixed(1)} $suffixEdit');
                }
                if (categoriaAnterior != selectedCategoria) {
                  cambios.add('se cambió la categoría de $nombreNuevo a $selectedCategoria');
                }
                if (donanteAnterior != selectedDonante) {
                  cambios.add('se actualizó el donante de $nombreNuevo a $selectedDonante');
                }

                existingMap['nombre'] = nombreNuevo;
                existingMap['cantidad'] = cantidadNueva;
                existingMap['categoria'] = selectedCategoria;
                existingMap['donanteNombre'] = selectedDonante;
                existingMap['isSynced'] = false;
                existingMap['ultimaActualizacion'] = DateTime.now().toUtc().toIso8601String();

                await box.put(key, existingMap);
                await box.flush();

                final detalle = cambios.isEmpty
                    ? 'Se actualizó la ficha de $nombreNuevo (${cantidadNueva.toStringAsFixed(1)} $suffixEdit, Donante: $selectedDonante).'
                    : cambios.length == 1
                        ? '${cambios.first[0].toUpperCase()}${cambios.first.substring(1)}.'
                        : 'Se actualizó la ficha de $nombreNuevo: ${cambios.join(', ')}.';
                await StorageService.registrarMovimiento(
                  semaforoId,
                  'EDITAR_PRODUCTO',
                  nombreNuevo,
                  cantidadNueva,
                  detalle,
                );

                Navigator.pop(dialogContext);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Producto actualizado correctamente.'), backgroundColor: Colors.green),
                );
              },
              child: const Text('Guardar Cambios'),
            ),
          ],
        ),
      ),
    );
  }

  void _mostrarDialogoEgreso(BuildContext context, dynamic key, Map item, String semaforoId) {
    final nombreProducto = item['nombre']?.toString() ?? 'Producto';
    final categoriaProducto = item['categoria']?.toString() ?? '';
    final categoriaNormalized = categoriaProducto.toLowerCase().trim();
    final esAlimento = categoriaNormalized.contains('alimento') ||
        (!categoriaNormalized.contains('ropa') &&
         !categoriaNormalized.contains('higiene') &&
         !categoriaNormalized.contains('limpieza'));
    final stockActual = (item['cantidad'] as num?)?.toDouble() ?? 0.0;
    final unidadMedidaEgresoDialog = item['unidad_medida']?.toString() ?? 'Unidades';
    final suffixEgresoDialog = StorageService.obtenerAbreviaturaUnidad(unidadMedidaEgresoDialog);
    final cantidadController = TextEditingController();
    final motivoController = TextEditingController();
    String motivoEgreso = 'consumo_comedor';
    String tipoComida = RacionesService.obtenerTipoComidaPorHora();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    String? errorMessage;

    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          title: Row(
            children: [
              const Icon(Icons.outbox_rounded, color: Colors.orange),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Registrar Egreso de: $nombreProducto',
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Stock actual disponible: ${StorageService.formatCantidad(stockActual, unidadMedidaEgresoDialog)} $suffixEgresoDialog',
                  style: TextStyle(
                    color: isDark ? Colors.white70 : Colors.black54,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: cantidadController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  autofocus: true,
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  decoration: InputDecoration(
                    labelText: 'Cantidad a retirar',
                    hintText: 'Ej. 5.0',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Propósito del egreso:',
                  style: TextStyle(
                    color: isDark ? Colors.white70 : Colors.black87,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: motivoEgreso,
                  dropdownColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                  decoration: InputDecoration(
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'consumo_comedor',
                      child: Text('Consumo / Elaboración en comedor'),
                    ),
                    DropdownMenuItem(
                      value: 'donacion_externa',
                      child: Text('Donación directa / Derivación externa'),
                    ),
                  ],
                  onChanged: (val) {
                    if (val != null) {
                      setDialogState(() {
                        motivoEgreso = val;
                      });
                    }
                  },
                ),
                if (motivoEgreso == 'consumo_comedor' && esAlimento) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Servicio de comida:',
                    style: TextStyle(
                      color: isDark ? Colors.white70 : Colors.black87,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: tipoComida,
                    dropdownColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                    decoration: InputDecoration(
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'Desayuno',
                        child: Text('Desayuno'),
                      ),
                      DropdownMenuItem(
                        value: 'Almuerzo',
                        child: Text('Almuerzo'),
                      ),
                      DropdownMenuItem(
                        value: 'Merienda',
                        child: Text('Merienda'),
                      ),
                      DropdownMenuItem(
                        value: 'Cena',
                        child: Text('Cena'),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() {
                          tipoComida = val;
                        });
                      }
                    },
                  ),
                ],
                const SizedBox(height: 16),
                TextField(
                  controller: motivoController,
                  textCapitalization: TextCapitalization.sentences,
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  decoration: InputDecoration(
                    labelText: 'Destino o Motivo (Opcional)',
                    hintText: 'Ej. Viandas del martes',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                if (errorMessage != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    errorMessage!,
                    style: const TextStyle(
                      color: Colors.redAccent,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final textVal = cantidadController.text.trim();
                final retiro = double.tryParse(textVal);

                if (retiro == null || retiro <= 0) {
                  setDialogState(() {
                    errorMessage = 'Ingrese una cantidad válida mayor a 0.';
                  });
                  return;
                }

                if (retiro > stockActual) {
                  setDialogState(() {
                    errorMessage = 'Stock insuficiente (Disponible: ${StorageService.formatCantidad(stockActual, unidadMedidaEgresoDialog)} $suffixEgresoDialog)';
                  });
                  return;
                }

                final box = Hive.box('abasto_local_storage');
                final nuevoStock = stockActual - retiro;

                if (nuevoStock <= 0) {
                  await StorageService.borrarRecursoItem(key);
                } else {
                  final updated = Map<String, dynamic>.from(item);
                  updated['cantidad'] = nuevoStock;
                  updated['isSynced'] = false;
                  updated['ultimaActualizacion'] = DateTime.now().toUtc().toIso8601String();
                  await box.put(key, updated);
                }
                await box.flush();

                // Registrar movimiento de egreso en el historial con el operador actual
                final rawUnidadEgreso = item['unidad_medida']?.toString() ?? 'Unidades';
                final suffixEgreso = StorageService.obtenerAbreviaturaUnidad(rawUnidadEgreso);
                final motivo = motivoController.text.trim();
                final detalleEgreso = motivo.isEmpty
                    ? 'Entrega de ${StorageService.formatCantidad(retiro, rawUnidadEgreso)} $suffixEgreso de $nombreProducto.'
                    : 'Entrega de ${StorageService.formatCantidad(retiro, rawUnidadEgreso)} $suffixEgreso de $nombreProducto ($motivo).';
                final unidadMedida = item['unidad_medida']?.toString() ?? 'Unidades';
                await StorageService.registrarMovimiento(
                  semaforoId,
                  'EGRESO',
                  nombreProducto,
                  retiro,
                  detalleEgreso,
                  widget.currentUsuarioLogueado,
                  null,
                  unidadMedida,
                  motivoEgreso,
                  motivoEgreso == 'consumo_comedor' && esAlimento ? tipoComida : null,
                );

                if (dialogContext.mounted) {
                  Navigator.pop(dialogContext);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Egreso registrado por ${widget.currentUsuarioLogueado} (-${StorageService.formatCantidad(retiro, unidadMedidaEgresoDialog)} $suffixEgresoDialog)'),
                      backgroundColor: Colors.green,
                    ),
                  );
                }
              },
              child: const Text('Confirmar Salida'),
            ),
          ],
        ),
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
                          onPressed: () => _mostrarDialogoCrearSemaforo(context),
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
                            onPressed: effectiveSemaforoId == null ? null : () => _mostrarDialogoEditarSemaforo(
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
                              onPressed: effectiveSemaforoId == null ? null : () => _confirmarBorrarSemaforo(
                                context,
                                effectiveSemaforoId,
                                currentNombre,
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
                                onPressed: () => _mostrarDialogoCrearSemaforo(context),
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
                                onPressed: () => _mostrarDialogoCrearDonante(context),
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
                                onPressed: () => _mostrarDialogoHistorialComedor(context, effectiveSemaforoId, currentNombre),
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
                                                    onPressed: () => _mostrarDialogoEditarProducto(context, key, item),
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
                                                    onPressed: () => _mostrarDialogoEgreso(context, key, item, effectiveSemaforoId),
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
