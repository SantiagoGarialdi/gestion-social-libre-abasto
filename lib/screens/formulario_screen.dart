import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../services/storage_service.dart';

class FormularioScreen extends StatefulWidget {
  final String categoria;
  final String semaforoId;
  final String operador;

  const FormularioScreen({
    super.key,
    required this.categoria,
    required this.semaforoId,
    required this.operador,
  });

  @override
  State<FormularioScreen> createState() => _FormularioScreenState();
}

class _FormularioScreenState extends State<FormularioScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nombreController = TextEditingController();
  final _cantidadController = TextEditingController();
  String _selectedDonante = 'Donante Anónimo';
  late String _selectedUnidad;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    final unidades = _unidadesDisponibles;
    _selectedUnidad = unidades.first;
  }

  @override
  void dispose() {
    _nombreController.dispose();
    _cantidadController.dispose();
    super.dispose();
  }

  List<String> get _unidadesDisponibles {
    if (widget.categoria == 'Ropa y Abrigo' || widget.categoria == 'Ropa') {
      return ['Unidades', 'Pares'];
    } else if (widget.categoria == 'Alimentos') {
      return ['Kilogramos (kg)', 'Gramos (g)', 'Litros (L)', 'Unidades'];
    } else if (widget.categoria == 'Higiene') {
      return ['Unidades', 'Litros (L)', 'Mililitros (ml)'];
    }
    return ['Unidades'];
  }

  String get _hintRecurso {
    if (widget.categoria == 'Alimentos') {
      return 'Ej: Arroz, Fideos, Leche en polvo...';
    } else if (widget.categoria == 'Ropa') {
      return 'Ej: Camperas de abrigo, Pantalones, Zapatillas...';
    } else if (widget.categoria == 'Higiene') {
      return 'Ej: Jabón blanco, Lavandina, Pañales G...';
    }
    return 'Ej: Insumo general';
  }

  String get _hintCantidad {
    if (widget.categoria == 'Alimentos') {
      return 'Cantidad en Kilos o Litros';
    } else if (widget.categoria == 'Ropa') {
      return 'Cantidad de prendas o pares';
    } else if (widget.categoria == 'Higiene') {
      return 'Cantidad de unidades o litros';
    }
    return 'Ej: 15.0';
  }

  Future<void> _guardar() async {
    if (_formKey.currentState?.validate() ?? false) {
      setState(() {
        _isLoading = true;
      });

      final nombre = _nombreController.text.trim();
      final cantidad = double.tryParse(_cantidadController.text.trim().replaceAll(',', '.')) ?? 0.0;

      try {
        await StorageService.guardarRecurso(
          nombre,
          cantidad,
          widget.categoria,
          widget.semaforoId,
          _selectedDonante,
          _selectedUnidad,
          widget.operador,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('¡Recurso guardado con éxito en el depósito!'),
              backgroundColor: Colors.green,
            ),
          );
          Navigator.pop(context);
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error al guardar: $e'),
              backgroundColor: Colors.red,
            ),
          );
        }
      } finally {
        if (mounted) {
          setState(() {
            _isLoading = false;
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text('Ingreso: ${widget.categoria}'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Form(
          key: _formKey,
          child: ListView(
            children: [
              Text(
                'Registrar nuevo recurso (${widget.categoria})',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
              const SizedBox(height: 24),

              // Selector de Donante (Reactivo a abasto_donantes_storage)
              ValueListenableBuilder<Box>(
                valueListenable: Hive.box('abasto_donantes_storage').listenable(),
                builder: (context, donantesBox, _) {
                  final donanteKeys = donantesBox.keys.toList();
                  List<String> donantesList = ['Donante Anónimo'];

                  for (var key in donanteKeys) {
                    final donante = donantesBox.get(key);
                    if (donante != null && donante is Map) {
                      final nombre = donante['nombre']?.toString();
                      final tipo = donante['tipo']?.toString();
                      if (nombre != null && nombre.isNotEmpty) {
                        donantesList.add('$nombre ($tipo)');
                      }
                    }
                  }

                  if (!donantesList.contains(_selectedDonante)) {
                    _selectedDonante = 'Donante Anónimo';
                  }

                  return DropdownButtonFormField<String>(
                    initialValue: _selectedDonante,
                    dropdownColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                    decoration: InputDecoration(
                      labelText: 'Donante',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      prefixIcon: const Icon(Icons.person),
                    ),
                    items: donantesList.map((donante) {
                      return DropdownMenuItem(
                        value: donante,
                        child: Text(
                          donante,
                          style: TextStyle(
                            color: isDark ? Colors.white : Colors.black87,
                          ),
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setState(() {
                          _selectedDonante = val;
                        });
                      }
                    },
                  );
                },
              ),
              const SizedBox(height: 20),

              ValueListenableBuilder<Box>(
                valueListenable: Hive.box('abasto_local_storage').listenable(),
                builder: (context, box, _) {
                  Map<String, Map<String, dynamic>> existingProducts = {};
                  for (var key in box.keys) {
                    final item = box.get(key);
                    if (item is Map && item['semaforoId']?.toString() == widget.semaforoId) {
                      final name = item['nombre']?.toString() ?? '';
                      final normName = name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
                      final unidad = item['unidad_medida']?.toString() ?? 'Unidades';
                      existingProducts[normName] = {'name': name, 'unidad': unidad};
                    }
                  }

                  final currentNormName = _nombreController.text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
                  final existingMatch = existingProducts[currentNormName];

                  List<String> availableUnidades = _unidadesDisponibles;
                  if (existingMatch != null) {
                    final extUnidad = existingMatch['unidad']!;
                    if (extUnidad == 'Kilogramos (kg)') {
                      availableUnidades = ['Kilogramos (kg)', 'Gramos (g)'];
                    } else if (extUnidad == 'Litros (L)') {
                      availableUnidades = ['Litros (L)', 'Mililitros (ml)'];
                    } else {
                      availableUnidades = [extUnidad];
                    }
                    if (!availableUnidades.contains(_selectedUnidad)) {
                      _selectedUnidad = availableUnidades.first;
                    }
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Autocomplete<String>(
                        optionsBuilder: (TextEditingValue textEditingValue) {
                          final query = textEditingValue.text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
                          if (query.isEmpty) return const Iterable<String>.empty();
                          return existingProducts.values.map((e) => e['name'] as String).where((name) => name.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').contains(query));
                        },
                        onSelected: (String selection) {
                          _nombreController.text = selection;
                          setState(() {});
                        },
                        fieldViewBuilder: (context, textController, focusNode, onSubmitted) {
                          if (textController.text != _nombreController.text) {
                            textController.text = _nombreController.text;
                            textController.selection = TextSelection.fromPosition(TextPosition(offset: textController.text.length));
                          }
                          return TextFormField(
                            controller: textController,
                            focusNode: focusNode,
                            textCapitalization: TextCapitalization.sentences,
                            onChanged: (val) {
                              _nombreController.text = val;
                              setState(() {});
                            },
                            decoration: InputDecoration(
                              labelText: '¿Qué ingresa?',
                              hintText: _hintRecurso,
                              floatingLabelBehavior: FloatingLabelBehavior.always,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              prefixIcon: const Icon(Icons.inventory_2),
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Por favor ingrese el nombre del recurso';
                              }
                              return null;
                            },
                          );
                        },
                      ),
                      if (existingMatch != null) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Icon(Icons.info_outline, size: 16, color: Colors.blue),
                            const SizedBox(width: 4),
                            Text(
                              'Se sumará al stock existente (${existingMatch['unidad']})',
                              style: const TextStyle(fontSize: 12, color: Colors.blue, fontWeight: FontWeight.w500),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 20),
                      TextFormField(
                        controller: _cantidadController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: 'Cantidad',
                          hintText: _hintCantidad,
                          floatingLabelBehavior: FloatingLabelBehavior.always,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          prefixIcon: const Icon(Icons.format_list_numbered),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Por favor ingrese la cantidad';
                          }
                          if (double.tryParse(value.trim().replaceAll(',', '.')) == null) {
                            return 'Ingrese un número válido';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 20),
                      DropdownButtonFormField<String>(
                        value: _selectedUnidad,
                        dropdownColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                        decoration: InputDecoration(
                          labelText: 'Unidad de Medida',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          prefixIcon: const Icon(Icons.straighten),
                        ),
                        items: availableUnidades.map((unidad) {
                          return DropdownMenuItem(
                            value: unidad,
                            child: Text(
                              unidad,
                              style: TextStyle(
                                color: isDark ? Colors.white : Colors.black87,
                              ),
                            ),
                          );
                        }).toList(),
                        onChanged: availableUnidades.length > 1 ? (val) {
                          if (val != null) {
                            setState(() {
                              _selectedUnidad = val;
                            });
                          }
                        } : null,
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 32),
              SizedBox(
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: _isLoading ? null : _guardar,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: _isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Icon(Icons.save),
                  label: Text(
                    _isLoading ? 'Guardando...' : 'Confirmar Ingreso',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
