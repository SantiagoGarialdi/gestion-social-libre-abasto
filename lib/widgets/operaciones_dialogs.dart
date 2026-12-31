import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../services/storage_service.dart';
import '../services/raciones_service.dart';

class OperacionesDialogs {
  static void mostrarDialogoHistorialComedor(BuildContext context, String semaforoId, String comedorNombre) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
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

  static void mostrarDialogoCrearSemaforo(BuildContext context, {required ValueChanged<String?> onSemaforoSelected}) {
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
                    onSemaforoSelected(id);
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

  static void mostrarDialogoCrearDonante(BuildContext context) {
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

  static void mostrarDialogoEditarSemaforo(BuildContext context, String id, String nombreActual, String descActual) {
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

  static void confirmarBorrarSemaforo(BuildContext context, String id, String nombre, {required VoidCallback onDeleted}) {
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
                onDeleted();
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

  static void mostrarDialogoEditarProducto(BuildContext context, dynamic key, Map item) {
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

  static void mostrarDialogoEgreso(BuildContext context, dynamic key, Map item, String semaforoId) {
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

    final currentOperador = Hive.box('abasto_config_storage').get('current_logged_operator')?.toString() ?? 'Sistema';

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
                  currentOperador,
                  null,
                  unidadMedida,
                  motivoEgreso,
                  motivoEgreso == 'consumo_comedor' && esAlimento ? tipoComida : null,
                );

                if (dialogContext.mounted) {
                  Navigator.pop(dialogContext);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Egreso registrado por $currentOperador (-${StorageService.formatCantidad(retiro, unidadMedidaEgresoDialog)} $suffixEgresoDialog)'),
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
}
