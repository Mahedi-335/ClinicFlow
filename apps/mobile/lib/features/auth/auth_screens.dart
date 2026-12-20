import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/widgets/widgets.dart';
import '../shell/role_shell.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) Get.offAll<void>(() => const LoginScreen());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: clinicGradient),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(Space.xxl),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const BrandMark(size: 96),
                  const SizedBox(height: Space.xl),
                  Text(
                    'app_name'.tr,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 36,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                    ),
                  ),
                  const SizedBox(height: Space.sm),
                  Text(
                    'tagline'.tr,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.86),
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: Space.xxl),
                  SizedBox(
                    width: 120,
                    child: LinearProgressIndicator(
                      color: Colors.white,
                      backgroundColor: Colors.white.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(Radii.pill),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _org = TextEditingController(text: 'demo-clinic');
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _org.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (!mounted) return;
    setState(() => _busy = false);
    // Demo judgement flow: any valid form continues to MFA. Phase 9 calls
    // POST /auth/login and only shows MFA when the API asks for it.
    Get.to<void>(() => const MfaScreen());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: Space.xxl),
          children: [
            GradientHeader(
              title: 'app_name'.tr,
              subtitle: 'tagline'.tr,
              trailing: const DemoBadge(),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.page,
                Space.xl,
                Space.page,
                0,
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SectionHeader(title: 'login'.tr, subtitle: 'demo_note'.tr),
                    const SizedBox(height: Space.xl),
                    TextFormField(
                      controller: _org,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: 'organization'.tr,
                        hintText: 'demo-clinic',
                        prefixIcon: const Icon(Icons.apartment_rounded),
                      ),
                      validator: (value) =>
                          (value == null || value.trim().length < 3)
                          ? 'Enter your organization code'
                          : null,
                    ),
                    const SizedBox(height: Space.lg),
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: 'email'.tr,
                        hintText: 'doctor@clinic.example',
                        prefixIcon: const Icon(Icons.mail_outline_rounded),
                      ),
                      validator: (value) {
                        final text = value?.trim() ?? '';
                        if (!text.contains('@') || !text.contains('.')) {
                          return 'Enter a valid email address';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: Space.lg),
                    TextFormField(
                      controller: _password,
                      obscureText: _obscure,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: 'password'.tr,
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                        suffixIcon: IconButton(
                          tooltip: _obscure ? 'Show password' : 'Hide password',
                          onPressed: () => setState(() => _obscure = !_obscure),
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_rounded
                                : Icons.visibility_off_rounded,
                          ),
                        ),
                      ),
                      validator: (value) => (value == null || value.length < 8)
                          ? 'Password must be at least 8 characters'
                          : null,
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: Space.lg),
                      Container(
                        padding: const EdgeInsets.all(Space.lg),
                        decoration: BoxDecoration(
                          color: ClinicColors.redSoft,
                          borderRadius: BorderRadius.circular(Radii.inner),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.error_rounded,
                              color: ClinicColors.red,
                            ),
                            const SizedBox(width: Space.sm),
                            Expanded(child: Text(_error!)),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: Space.xl),
                    PrimaryButton(
                      label: _busy ? 'Checking…' : 'login'.tr,
                      icon: Icons.arrow_forward_rounded,
                      onPressed: _busy ? null : _submit,
                    ),
                    const SizedBox(height: Space.md),
                    OutlinedButton.icon(
                      onPressed: () =>
                          Get.to<void>(() => const SetupWizardScreen()),
                      icon: const Icon(Icons.add_business_rounded),
                      label: const Text('Set up a new clinic'),
                    ),
                    const SizedBox(height: Space.lg),
                    TextButton(
                      onPressed: () => showClinicSnack(
                        'Password reset email arrives with the live API in Phase 9.',
                      ),
                      child: const Text('Forgot password?'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MfaScreen extends StatefulWidget {
  const MfaScreen({super.key});

  @override
  State<MfaScreen> createState() => _MfaScreenState();
}

class _MfaScreenState extends State<MfaScreen> {
  final _code = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _verify() {
    if (_code.text.trim().length != 6) {
      setState(() => _error = 'Enter the 6-digit code from your authenticator');
      return;
    }
    Get.offAll<void>(() => const RoleShell());
  }

  @override
  Widget build(BuildContext context) {
    return ClinicPage(
      title: 'Two-step verification',
      subtitle: 'Extra protection for patient data',
      children: [
        PremiumCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(
                Icons.shield_rounded,
                color: ClinicColors.tealDark,
                size: 42,
              ),
              const SizedBox(height: Space.lg),
              Text(
                'Enter authenticator code',
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: Space.sm),
              Text(
                'Demo: any 6 digits continue. Live TOTP verification is Phase 9.',
                style: Theme.of(context).textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: Space.xl),
              TextField(
                controller: _code,
                keyboardType: TextInputType.number,
                maxLength: 6,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 8,
                ),
                decoration: InputDecoration(
                  hintText: '000000',
                  counterText: '',
                  errorText: _error,
                ),
              ),
              const SizedBox(height: Space.lg),
              PrimaryButton(
                label: 'Verify and enter',
                icon: Icons.verified_user_rounded,
                onPressed: _verify,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class SetupWizardScreen extends StatefulWidget {
  const SetupWizardScreen({super.key});

  @override
  State<SetupWizardScreen> createState() => _SetupWizardScreenState();
}

class _SetupWizardScreenState extends State<SetupWizardScreen> {
  int _step = 0;
  String _facilityType = 'Multi-doctor clinic';
  final Set<String> _modules = {'Appointments', 'Queue', 'Billing'};

  static const _types = [
    'Single-doctor chamber',
    'Multi-doctor clinic',
    'Polyclinic',
    'Diagnostic center',
    'Multi-branch network',
  ];
  static const _allModules = [
    'Appointments',
    'Queue',
    'Prescriptions',
    'Diagnostics',
    'Billing',
    'Reports',
  ];

  @override
  Widget build(BuildContext context) {
    return ClinicPage(
      title: 'Set up your clinic',
      subtitle: 'Step ${_step + 1} of 3 · demo wizard',
      children: [
        Row(
          children: [
            for (var i = 0; i < 3; i++) ...[
              Expanded(
                child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                    color: i <= _step
                        ? ClinicColors.teal
                        : ClinicColors.cardBorder,
                    borderRadius: BorderRadius.circular(Radii.pill),
                  ),
                ),
              ),
              if (i < 2) const SizedBox(width: Space.sm),
            ],
          ],
        ),
        const SizedBox(height: Space.xl),
        if (_step == 0) ...[
          const SectionHeader(
            title: 'Organization',
            subtitle: 'Clinic name, owner account and defaults',
          ),
          const SizedBox(height: Space.lg),
          const TextField(
            decoration: InputDecoration(
              labelText: 'Clinic name',
              hintText: 'Demo Care Clinic',
              prefixIcon: Icon(Icons.local_hospital_rounded),
            ),
          ),
          const SizedBox(height: Space.lg),
          const TextField(
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(
              labelText: 'Owner email',
              prefixIcon: Icon(Icons.mail_outline_rounded),
            ),
          ),
          const SizedBox(height: Space.lg),
          const Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    labelText: 'Timezone',
                    hintText: 'Asia/Dhaka',
                  ),
                ),
              ),
              SizedBox(width: Space.md),
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    labelText: 'Currency',
                    hintText: 'BDT ৳',
                  ),
                ),
              ),
            ],
          ),
        ] else if (_step == 1) ...[
          const SectionHeader(
            title: 'First facility',
            subtitle: 'Chamber or branch patients visit',
          ),
          const SizedBox(height: Space.lg),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final type in _types)
                ChoiceChip(
                  label: Text(type),
                  selected: _facilityType == type,
                  onSelected: (_) => setState(() => _facilityType = type),
                ),
            ],
          ),
          const SizedBox(height: Space.lg),
          const TextField(
            decoration: InputDecoration(
              labelText: 'Facility name',
              hintText: 'Main chamber',
              prefixIcon: Icon(Icons.apartment_rounded),
            ),
          ),
          const SizedBox(height: Space.lg),
          const TextField(
            decoration: InputDecoration(
              labelText: 'Address',
              prefixIcon: Icon(Icons.place_rounded),
            ),
          ),
        ] else ...[
          const SectionHeader(
            title: 'Modules',
            subtitle: 'Turn on only what this clinic uses',
          ),
          const SizedBox(height: Space.lg),
          PremiumCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final module in _allModules)
                  SwitchListTile(
                    title: Text(module),
                    value: _modules.contains(module),
                    activeThumbColor: ClinicColors.teal,
                    onChanged: (on) => setState(() {
                      if (on) {
                        _modules.add(module);
                      } else {
                        _modules.remove(module);
                      }
                    }),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: Space.xl),
        Row(
          children: [
            if (_step > 0) ...[
              Expanded(
                child: OutlinedButton(
                  onPressed: () => setState(() => _step--),
                  child: const Text('Back'),
                ),
              ),
              const SizedBox(width: Space.md),
            ],
            Expanded(
              flex: 2,
              child: PrimaryButton(
                label: _step == 2 ? 'Create clinic (demo)' : 'Continue',
                icon: Icons.arrow_forward_rounded,
                onPressed: () {
                  if (_step < 2) {
                    setState(() => _step++);
                  } else {
                    Get.offAll<void>(() => const RoleShell());
                  }
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}
