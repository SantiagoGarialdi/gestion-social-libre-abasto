import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../services/storage_service.dart';

class HistorialGlobalSection extends StatelessWidget {
  final bool isDark;
  final String? currentOperator;

  const HistorialGlobalSection({
    super.key,
    required this.isDark,
    this.currentOperator,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
            final histList = allKeys
                .map((k) => historialBox.get(k))
                .where((h) => h is Map)
                .cast<Map>()
                .toList();
            histList.sort((a, b) =>
                (b['fecha']?.toString() ?? '').compareTo(a['fecha']?.toString() ?? ''));

            if (histList.isEmpty) {
              return Container(
                padding: const EdgeInsets.all(20),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E1E1E) : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark ? Colors.white10 : Colors.grey.shade200,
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
                  _ => rawUnidad.toLowerCase().contains('kg')
                      ? 'kg'
                      : rawUnidad.toLowerCase().contains('litr')
                          ? 'L'
                          : rawUnidad.toLowerCase().contains('par')
                              ? 'pares'
                              : 'un.',
                };
                final detalle = item['detalle']?.toString() ?? '';
                final operador = item['operador']?.toString() ??
                    item['operador_nombre']?.toString() ??
                    currentOperator ??
                    'Sistema';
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
                String amountText = '+$formattedQty $suffix';

                if (tipo == 'EGRESO') {
                  actionColor = Colors.red;
                  actionIcon = Icons.arrow_downward;
                  amountText = '-$formattedQty $suffix';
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
      ],
    );
  }
}
