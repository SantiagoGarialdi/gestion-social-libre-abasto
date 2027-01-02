import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../services/storage_service.dart';
import 'operaciones_dialogs.dart';

class StockComedorPanel extends StatelessWidget {
  final bool isDark;
  final String? effectiveSemaforoId;
  final Map<String, Map> activeSemaforosMap;

  const StockComedorPanel({
    super.key,
    required this.isDark,
    required this.effectiveSemaforoId,
    required this.activeSemaforosMap,
  });

  Widget _buildOriginBadge(Map item) {
    final platform = item['originPlatform']?.toString() ?? 'DESKTOP';
    final operator = item['originOperator']?.toString() ?? item['operador']?.toString() ?? item['operador_nombre']?.toString() ?? 'Sistema';
    final isMobile = platform.toUpperCase() == 'MOBILE';
    final icon = isMobile ? Icons.phone_iphone : Icons.computer;
    final label = isMobile ? 'MÃ³vil' : 'PC';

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
            '[$label â€¢ $operator]',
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
    if (effectiveSemaforoId == null) {
      return Container(
        padding: const EdgeInsets.all(24),
        alignment: Alignment.center,
        child: Text(
          'Selecciona o crea un depÃ³sito para ver sus suministros.',
          style: TextStyle(color: isDark ? Colors.white60 : Colors.black54),
        ),
      );
    }

    final semaforoId = effectiveSemaforoId!;

    return ValueListenableBuilder<Box>(
      valueListenable: Hive.box('abasto_semaforos_storage').listenable(),
      builder: (context, semaforosBox, _) {
        final currentSemaforo = activeSemaforosMap[semaforoId];
        final currentNombre = currentSemaforo?['nombre']?.toString() ?? 'DepÃ³sito';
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
                  onPressed: () => OperacionesDialogs.mostrarDialogoHistorialComedor(context, semaforoId, currentNombre),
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
                  return item['semaforoId']?.toString() == semaforoId;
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
                      'DepÃ³sito sin suministros registrados.',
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
                    final donante = item['donanteNombre']?.toString() ?? 'Donante AnÃ³nimo';
                    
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
                                              'CategorÃ­a: $categoria â€¢ Donante: $donante',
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
                                      onPressed: () => OperacionesDialogs.mostrarDialogoEgreso(context, key, item, semaforoId),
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
    );
  }
}
