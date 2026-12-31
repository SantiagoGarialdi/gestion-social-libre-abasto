import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:otp/otp.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:encrypt/encrypt.dart' as enc;
import '../services/storage_service.dart';

final enc.Key _masterSecretKey = enc.Key.fromUtf8('AbastoSecureKey1234567890Project');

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
                    child: const Icon(Icons.flutter_dash, size: 48, color: Colors.white),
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
