import 'package:flutter/material.dart';
import 'operaciones_dialogs.dart';

class ComedorSelector extends StatelessWidget {
  final Map<String, Map> activeSemaforosMap;
  final String? effectiveSemaforoId;
  final bool isAdmin;
  final bool isDark;
  final ValueChanged<String> onSelectSemaforo;
  final VoidCallback onCreateSemaforo;
  final VoidCallback onEditSemaforo;
  final VoidCallback onDeleteSemaforo;

  const ComedorSelector({
    super.key,
    required this.activeSemaforosMap,
    required this.effectiveSemaforoId,
    required this.isAdmin,
    required this.isDark,
    required this.onSelectSemaforo,
    required this.onCreateSemaforo,
    required this.onEditSemaforo,
    required this.onDeleteSemaforo,
  });

  @override
  Widget build(BuildContext context) {
    final currentSemaforo = effectiveSemaforoId != null ? activeSemaforosMap[effectiveSemaforoId] : null;
    final currentNombre = currentSemaforo?['nombre']?.toString() ?? 'Depósito';
    final allActiveIds = activeSemaforosMap.keys.toList();

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: Colors.orange),
              icon: const Icon(Icons.edit, size: 16),
              label: const Text('Editar'),
              onPressed: effectiveSemaforoId == null ? null : onEditSemaforo,
            ),
            if (isAdmin) ...[
              const SizedBox(width: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: Colors.redAccent),
                icon: const Icon(Icons.delete, size: 16),
                label: const Text('Eliminar'),
                onPressed: effectiveSemaforoId == null ? null : onDeleteSemaforo,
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
                                onSelectSemaforo(idStr);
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
                  onPressed: onCreateSemaforo,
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
    );
  }
}
