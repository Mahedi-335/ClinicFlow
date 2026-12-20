import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/session/clinic_data.dart';
import '../../core/session/session.dart';
import '../../core/widgets/widgets.dart';
import '../shell/role_shell.dart';
import '../shell/shell_controller.dart';

SessionController get _session => Get.find<SessionController>();

Future<void> enterApp() async {
  Get.find<ShellController>().applySessionRole();
  await Get.find<ClinicData>().start();
  Get.offAll<void>(() => const RoleShell());
}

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
    _timer = Timer(const Duration(milliseconds: 900), () async {
      if (!mounted) return;
      if (_session.isLive && await _session.restore()) {
        if (mounted) await enterApp();
      } else if (mounted) {
        Get.offAll<void>(() => const LoginScreen());
      }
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
        decoration: const BoxDecoration(gradient: heroGradient),
        child: Stack(
          children: [
            const Positioned.fill(child: PulseMotif(opacity: 0.9)),
            SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(Space.xxl),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0.82, end: 1),
                        duration: const Duration(milliseconds: 700),
                        curve: Curves.easeOutBack,
                        builder: (context, scale, child) =>
                            Transform.scale(scale: scale, child: child),
                        child: const BrandMark(size: 104),
                      ),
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
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.lock_rounded,
                            size: 15,
                            color: Colors.white.withValues(alpha: 0.8),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Private clinic data · Role-based access',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.8),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: Space.xl),
                      SizedBox(
                        width: 140,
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
          ],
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
    if (!_session.isLive) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!mounted) return;
      setState(() => _busy = false);
      Get.to<void>(() => const MfaScreen());
      return;
    }
    try {
      final result = await _session.login(
        organizationSlug: _org.text,
        email: _email.text,
        password: _password.text,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      switch (result) {
        case LoginSuccess():
          await enterApp();
        case LoginMfaRequired(:final challengeToken):
          Get.to<void>(
            () => MfaScreen(
              challengeToken: challengeToken,
              organizationSlug: _org.text.trim(),
            ),
          );
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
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
              trailing: _session.isLive ? null : const DemoBadge(),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.page,
                Space.xl,
                Space.page,
                0,
              ),
              child: AnimatedEntrance(
                child: PremiumCard(
                  padding: const EdgeInsets.all(Space.xl),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SectionHeader(
                          title: 'login'.tr,
                          subtitle: _session.isLive
                              ? 'Sign in to your clinic'
                              : 'demo_note'.tr,
                        ),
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
                              tooltip:
                                  _obscure ? 'Show password' : 'Hide password',
                              onPressed: () =>
                                  setState(() => _obscure = !_obscure),
                              icon: Icon(
                                _obscure
                                    ? Icons.visibility_rounded
                                    : Icons.visibility_off_rounded,
                              ),
                            ),
                          ),
                          validator: (value) =>
                              (value == null || value.length < 8)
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
                        const SizedBox(height: Space.sm),
                        const Divider(),
                        const SizedBox(height: Space.md),
                        const Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            _TrustItem(
                              icon: Icons.shield_rounded,
                              label: 'Private',
                            ),
                            _TrustItem(
                              icon: Icons.groups_rounded,
                              label: 'Role access',
                            ),
                            _TrustItem(
                              icon: Icons.sync_rounded,
                              label: 'Live queue',
                            ),
                          ],
                        ),
                        TextButton(
                          onPressed: () => showClinicSnack(
                            _session.isLive
                                ? 'Ask your clinic administrator to reset your password, or use the reset email link.'
                                : 'Password reset email arrives with the live API.',
                          ),
                          child: const Text('Forgot password?'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrustItem extends StatelessWidget {
  const _TrustItem({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: ClinicColors.tealSoft,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(icon, color: ClinicColors.tealDark, size: 20),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: ClinicColors.slate,
          ),
        ),
      ],
    );
  }
}

class MfaScreen extends StatefulWidget {
  const MfaScreen({super.key, this.challengeToken, this.organizationSlug});
  final String? challengeToken;
  final String? organizationSlug;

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

  bool _busy = false;
  Future<void> _verify() async {
    if (_code.text.trim().length != 6) {
      setState(() => _error = 'Enter the 6-digit code from your authenticator');
      return;
    }
    if (!_session.isLive || widget.challengeToken == null) {
      Get.offAll<void>(() => const RoleShell());
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _session.verifyMfa(
        challengeToken: widget.challengeToken!,
        code: _code.text,
        organizationSlug: widget.organizationSlug ?? '',
      );
      if (mounted) await enterApp();
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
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
                _session.isLive
                    ? 'Enter the code from your authenticator app.'
                    : 'Demo: any 6 digits continue.',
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
                label: _busy ? 'Verifying…' : 'Verify and enter',
                icon: Icons.verified_user_rounded,
                onPressed: _busy ? null : _verify,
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
  final _clinicName = TextEditingController();
  final _slug = TextEditingController();
  final _ownerName = TextEditingController();
  final _ownerEmail = TextEditingController();
  final _ownerPassword = TextEditingController();
  final _facilityName = TextEditingController();
  bool _busy = false;
  String? _error;

  static const _typeCodes = {
    'Single-doctor chamber': 'single_doctor_chamber',
    'Multi-doctor clinic': 'multi_doctor_clinic',
    'Polyclinic': 'polyclinic',
    'Diagnostic center': 'diagnostic_center',
    'Multi-branch network': 'multi_branch_network',
  };

  Future<void> _create() async {
    if (!_session.isLive) {
      Get.offAll<void>(() => const RoleShell());
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final slug = _slug.text.trim().isNotEmpty
          ? _slug.text.trim()
          : _clinicName.text
              .trim()
              .toLowerCase()
              .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
              .replaceAll(RegExp(r'^-+|-+$'), '');
      await _session.registerOrganization(
        organizationName: _clinicName.text,
        organizationSlug: slug,
        ownerName: _ownerName.text,
        email: _ownerEmail.text,
        password: _ownerPassword.text,
        facilityName: _facilityName.text.trim().isEmpty
            ? _clinicName.text
            : _facilityName.text,
        facilityType: _typeCodes[_facilityType],
      );
      if (mounted) await enterApp();
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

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
      subtitle:
          'Step ${_step + 1} of 3${_session.isLive ? '' : ' · demo wizard'}',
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
          TextField(
            controller: _clinicName,
            decoration: const InputDecoration(
              labelText: 'Clinic name',
              hintText: 'Demo Care Clinic',
              prefixIcon: Icon(Icons.local_hospital_rounded),
            ),
          ),
          const SizedBox(height: Space.lg),
          TextField(
            controller: _slug,
            decoration: const InputDecoration(
              labelText: 'Organization code (login)',
              hintText: 'demo-care-clinic',
              prefixIcon: Icon(Icons.badge_rounded),
            ),
          ),
          const SizedBox(height: Space.lg),
          TextField(
            controller: _ownerName,
            decoration: const InputDecoration(
              labelText: 'Owner name',
              prefixIcon: Icon(Icons.person_rounded),
            ),
          ),
          const SizedBox(height: Space.lg),
          TextField(
            controller: _ownerEmail,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Owner email',
              prefixIcon: Icon(Icons.mail_outline_rounded),
            ),
          ),
          const SizedBox(height: Space.lg),
          TextField(
            controller: _ownerPassword,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Owner password (10+ characters)',
              prefixIcon: Icon(Icons.lock_outline_rounded),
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
          TextField(
            controller: _facilityName,
            decoration: const InputDecoration(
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
        if (_error != null) ...[
          const SizedBox(height: Space.lg),
          Text(_error!, style: const TextStyle(color: ClinicColors.red)),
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
                label: _step == 2
                    ? (_busy
                        ? 'Creating…'
                        : (_session.isLive
                            ? 'Create clinic'
                            : 'Create clinic (demo)'))
                    : 'Continue',
                icon: Icons.arrow_forward_rounded,
                onPressed: _busy
                    ? null
                    : () {
                        if (_step < 2) {
                          setState(() => _step++);
                        } else {
                          _create();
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
