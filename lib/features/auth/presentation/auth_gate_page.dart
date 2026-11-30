import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/network/care_connect_api_client.dart';
import '../../../core/theme/theme.dart';
import '../../../core/widgets/widgets.dart';
import '../../caregiver/data/agenda/agenda_bindings.dart';
import '../../caregiver/data/caregiver_repository.dart';
import '../../caregiver/presentation/caregiver_main_page.dart';
import '../data/session_manager.dart';

class CaregiverAuthGate extends StatefulWidget {
  const CaregiverAuthGate({super.key});

  @override
  State<CaregiverAuthGate> createState() => _CaregiverAuthGateState();
}

class _CaregiverAuthGateState extends State<CaregiverAuthGate> {
  CaregiverRepository? _repository;
  AgendaBindings? _bindings;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final preferences = await SharedPreferences.getInstance();
    final sessionManager = SessionManager(preferences);
    final repository = CaregiverRepository(
      apiClient: CareConnectApiClient(),
      sessionManager: sessionManager,
      preferences: preferences,
    );
    if (!mounted) return;
    setState(() {
      _repository = repository;
      _bindings = AgendaBindings.create(sessionManager);
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final repository = _repository;
    final bindings = _bindings;
    if (_loading || repository == null || bindings == null) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (repository.session.hasCaregiverSession) {
      return CaregiverMainPage(
        repository: repository,
        bindings: bindings,
        onLoggedOut: () => setState(() {}),
      );
    }

    return _CaregiverLoginPage(
      repository: repository,
      onAuthenticated: () => setState(() {}),
    );
  }
}

class _CaregiverLoginPage extends StatefulWidget {
  const _CaregiverLoginPage({
    required this.repository,
    required this.onAuthenticated,
  });

  final CaregiverRepository repository;
  final VoidCallback onAuthenticated;

  @override
  State<_CaregiverLoginPage> createState() => _CaregiverLoginPageState();
}

class _CaregiverLoginPageState extends State<_CaregiverLoginPage> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _registerMode = false;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() => _error = 'Ingresá tu correo y contraseña.');
      return;
    }
    if (_registerMode && _nameController.text.trim().isEmpty) {
      setState(() => _error = 'Ingresá tu nombre completo.');
      return;
    }
    if (_registerMode && password.length < 8) {
      setState(
        () => _error = 'La contraseña debe tener al menos 8 caracteres.',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      if (_registerMode) {
        await widget.repository.registerCaregiver(
          fullName: _nameController.text,
          email: email,
          password: password,
        );
      } else {
        await widget.repository.signInCaregiver(
          email: email,
          password: password,
        );
      }
      widget.onAuthenticated();
    } on ApiException catch (error) {
      setState(() => _error = error.message);
    } catch (_) {
      setState(() => _error = 'No se pudo iniciar sesión. Intentá nuevamente.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.screenPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 24),
              Text(
                'CareConnect',
                style: AppTextStyles.titleLarge.copyWith(
                  color: AppColors.primaryDark,
                ),
              ),
              const SizedBox(height: 28),
              Text(
                _registerMode ? 'Crear cuenta cuidador' : 'Iniciar sesión' v.1',
                style: AppTextStyles.headlineLarge,
              ),
              const SizedBox(height: 28),
              CareCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_registerMode) ...[
                      Text(
                        'NOMBRES Y APELLIDOS',
                        style: AppTextStyles.labelMedium.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _nameController,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          hintText: 'Ej: Patricia López',
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    Text(
                      'CORREO ELECTRÓNICO',
                      style: AppTextStyles.labelMedium.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        hintText: 'nombre@ejemplo.com',
                        prefixIcon: Icon(Icons.email_outlined),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'CONTRASEÑA',
                      style: AppTextStyles.labelMedium.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _passwordController,
                      obscureText: true,
                      onSubmitted: (_) => _submit(),
                      decoration: const InputDecoration(
                        hintText: '••••••••',
                        prefixIcon: Icon(Icons.lock_outline),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Text(
                        _error!,
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: AppColors.redDark,
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    CarePrimaryButton(
                      label: _submitting
                          ? (_registerMode
                                ? 'Creando cuenta...'
                                : 'Ingresando...')
                          : (_registerMode ? 'Crear cuenta' : 'Ingresar'),
                      icon: _registerMode ? Icons.arrow_forward : null,
                      enabled: !_submitting,
                      onPressed: _submit,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Center(
                child: TextButton(
                  onPressed: _submitting
                      ? null
                      : () => setState(() => _registerMode = !_registerMode),
                  child: Text(
                    _registerMode
                        ? '¿Ya tienes una cuenta? Inicia sesión'
                        : '¿No tienes cuenta? Crear cuenta',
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
