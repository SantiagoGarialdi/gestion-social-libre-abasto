import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/storage_service.dart';
import '../services/pdf_export_service.dart';
import '../services/cloud_sync_service.dart';
import '../screens/login_screen.dart';

class AdminGestionDialogs {
  static String _generateRandomBase32Seed() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    final random = DateTime.now().microsecondsSinceEpoch;
    String seed = '';
    for (int i = 0; i < 16; i++) {
      seed += chars[(random + i * 7) % chars.length];
    }
    return seed;
  }

  static String _getBaseOrigin() {
    final base = Uri.base;
    final host = base.host;
    if (host == 'localhost' || host == '127.0.0.1' || host == '192.168.1.194') {
      return 'http://192-168-1-194.sslip.io:${base.port}';
    }
    return base.origin;
  }

  static bool get _isAdmin => Hive.box('abasto_config_storage').get('current_logged_operator')?.toString().trim().toLowerCase() == 'admin';

  static void mostrarDialogoGestionUsuarios(BuildContext context) {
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
                                            final origin = _getBaseOrigin();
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
                                            final origin = _getBaseOrigin();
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

  static Future<void> _generarInformePDF(BuildContext context) async {
    return PdfExportService.exportarInformePDF(context);
  }

  static void mostrarDialogoCierreYReporte(BuildContext context, {VoidCallback? onStateChanged}) {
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

                                    onStateChanged?.call();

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

                                    onStateChanged?.call();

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

  static void mostrarDialogoGestionDonantes(BuildContext context) {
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

  static void _mostrarDialogoEditarDonante(BuildContext context, dynamic key, Map donorData) {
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

  static void _mostrarDialogoCrearDonante(BuildContext context) {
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

  static void mostrarDialogoGestionRegionesYZonas(BuildContext context) {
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

  static void _mostrarDialogoCrearRegion(BuildContext context, VoidCallback onSaved) {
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

  static void _mostrarDialogoCrearZona(BuildContext context, VoidCallback onSaved) {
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

  static void _mostrarDialogoEditarRegion(BuildContext context, String id, String nombreActual, VoidCallback onSaved) {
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

  static void _mostrarDialogoEditarZona(BuildContext context, String id, String nombreActual, String? regionIdActual, String? regionNombreActual, VoidCallback onSaved) {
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
