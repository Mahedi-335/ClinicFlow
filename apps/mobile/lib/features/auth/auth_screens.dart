import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

/// Explore demo from the login screen, in any build: runtime demo
/// session, demo data only, no live API calls or tokens. Refused
/// (stays on login) if a live session is somehow signed in.
Future<void> enterDemoApp() async {
  if (!await _session.enterDemo()) return;
  await enterApp();
}

/// The one exit-demo place is More > Settings; this returns to the
/// login screen with demo state cleared. Live login works after.
Future<void> exitDemoApp() async {
  await Get.find<ClinicData>().clearSessionState();
  _session.exitDemo();
  Get.find<ShellController>().tabIndex.value = 0;
  Get.offAll<void>(() => const LoginScreen());
}

/// Live sign-out, same one place (More > Settings).
Future<void> signOutApp() async {
  await Get.find<ClinicData>().clearSessionState();
  await _session.logout();
  Get.find<ShellController>().tabIndex.value = 0;
  Get.offAll<void>(() => const LoginScreen());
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
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints:
                        BoxConstraints(minHeight: constraints.maxHeight),
                    child: Padding(
                      padding: const EdgeInsets.all(Space.xxl),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // Halo rings behind the mark: the brand moment.
                          TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0.82, end: 1),
                            duration: const Duration(milliseconds: 700),
                            curve: Curves.easeOutBack,
                            builder: (context, scale, child) =>
                                Transform.scale(scale: scale, child: child),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Container(
                                  width: 168,
                                  height: 168,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: ClinicColors.mint
                                          .withValues(alpha: 0.16),
                                      width: 1.4,
                                    ),
                                  ),
                                ),
                                Container(
                                  width: 138,
                                  height: 138,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: ClinicColors.mint
                                        .withValues(alpha: 0.08),
                                    border: Border.all(
                                      color:
                                          Colors.white.withValues(alpha: 0.14),
                                    ),
                                  ),
                                ),
                                const BrandMark(size: 104),
                                Positioned(
                                  right: 22,
                                  top: 22,
                                  child: Container(
                                    width: 12,
                                    height: 12,
                                    decoration: BoxDecoration(
                                      color: ClinicColors.gold,
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: ClinicColors.gold
                                              .withValues(alpha: 0.55),
                                          blurRadius: 12,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: Space.xl),
                          Text(
                            'app_name'.tr,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 38,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.8,
                              height: 1.05,
                            ),
                          ),
                          const SizedBox(height: Space.sm),
                          Text(
                            'tagline'.tr,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.86),
                              fontSize: 15.5,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: Space.xxl),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Space.lg,
                              vertical: Space.md,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(Radii.pill),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.20),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.lock_rounded,
                                  size: 15,
                                  color: Colors.white.withValues(alpha: 0.85),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    'trust_line'.tr,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.88),
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: Space.xl),
                          SizedBox(
                            width: 140,
                            child: LinearProgressIndicator(
                              color: ClinicColors.mint,
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(Radii.pill),
                            ),
                          ),
                        ],
                      ),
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

  InputDecoration _field({
    required String label,
    required IconData icon,
    String? hint,
    Widget? suffix,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: ClinicColors.cardBorder),
    );
    return InputDecoration(
      labelText: label,
      // Label sits above the field, never floats over the text.
      floatingLabelBehavior: FloatingLabelBehavior.always,
      labelStyle: const TextStyle(
        color: ClinicColors.slate,
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
      ),
      hintText: hint,
      hintStyle: const TextStyle(color: ClinicColors.slate, fontSize: 15),
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: border,
      enabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: ClinicColors.teal, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: ClinicColors.red),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: ClinicColors.red, width: 1.6),
      ),
      prefixIcon: Icon(icon, size: 21, color: ClinicColors.slate),
      suffixIcon: suffix,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Simple and clean: logo, title, form, two actions. Nothing else.
    return Scaffold(
      backgroundColor: const Color(0xFFFAFBF9),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
          children: [
            const SizedBox(height: 40),
            Row(
              children: [
                const BrandMark(size: 44, onDark: false),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'app_name'.tr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: ClinicColors.ink,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 44),
            Text(
              'welcome_back'.tr,
              style: const TextStyle(
                color: ClinicColors.ink,
                fontSize: 30,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.6,
                height: 1.1,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'sign_in_live_sub'.tr,
              style: const TextStyle(
                color: ClinicColors.slate,
                fontSize: 15,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 32),
            Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: _org,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.organizationName],
                    decoration: _field(
                      label: 'organization'.tr,
                      hint: 'demo-clinic',
                      icon: Icons.apartment_rounded,
                    ),
                    validator: (value) =>
                        (value == null || value.trim().length < 3)
                            ? 'Enter your organization code'
                            : null,
                  ),
                  const SizedBox(height: 18),
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.email],
                    decoration: _field(
                      label: 'email'.tr,
                      hint: 'doctor@clinic.example',
                      icon: Icons.mail_outline_rounded,
                    ),
                    validator: (value) {
                      final text = value?.trim() ?? '';
                      if (!text.contains('@') || !text.contains('.')) {
                        return 'Enter a valid email address';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 18),
                  TextFormField(
                    controller: _password,
                    obscureText: _obscure,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.password],
                    onFieldSubmitted: (_) => _submit(),
                    decoration: _field(
                      label: 'password'.tr,
                      icon: Icons.lock_outline_rounded,
                      suffix: IconButton(
                        tooltip: _obscure ? 'Show password' : 'Hide password',
                        onPressed: () => setState(() => _obscure = !_obscure),
                        icon: Icon(
                          _obscure
                              ? Icons.visibility_rounded
                              : Icons.visibility_off_rounded,
                          color: ClinicColors.slate,
                        ),
                      ),
                    ),
                    validator: (value) => (value == null || value.length < 8)
                        ? 'Password must be at least 8 characters'
                        : null,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: ClinicColors.redSoft,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: ClinicColors.red.withValues(alpha: 0.30),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.error_rounded,
                            color: ClinicColors.red,
                          ),
                          const SizedBox(width: 10),
                          Expanded(child: Text(_error!)),
                        ],
                      ),
                    ),
                  ],
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 10,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => showClinicSnack(
                        _session.isLive
                            ? 'Ask your clinic administrator to reset your password, or use the reset email link.'
                            : 'Password reset email arrives with the live API.',
                      ),
                      child: Text(
                        'forgot_password'.tr,
                        style: const TextStyle(
                          color: ClinicColors.tealDark,
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Semantics(
                    button: true,
                    enabled: !_busy,
                    label: 'login'.tr,
                    child: Material(
                      color:
                          _busy ? ClinicColors.cardBorder : ClinicColors.teal,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: _busy ? null : _submit,
                        child: Container(
                          height: 56,
                          alignment: Alignment.center,
                          child: Text(
                            _busy ? 'checking'.tr : 'login'.tr,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Explore demo is always offered on login, in any
                  // build: runtime demo session, demo data only.
                  const SizedBox(height: 12),
                  Semantics(
                    button: true,
                    label: 'explore_demo'.tr,
                    child: Material(
                      color: ClinicColors.amberSoft,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: _busy ? null : enterDemoApp,
                        child: Container(
                          height: 52,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: ClinicColors.gold.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.play_arrow_rounded,
                                size: 20,
                                color: ClinicColors.amber,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'explore_demo'.tr,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: ClinicColors.ink,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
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
            const SizedBox(height: 28),
            Center(
              child: TextButton(
                onPressed: () => Get.to<void>(() => const SetupWizardScreen()),
                child: Text(
                  'new_clinic_setup'.tr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ClinicColors.tealDark,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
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

class MfaScreen extends StatefulWidget {
  const MfaScreen({super.key, this.challengeToken, this.organizationSlug});
  final String? challengeToken;
  final String? organizationSlug;

  @override
  State<MfaScreen> createState() => _MfaScreenState();
}

class _MfaScreenState extends State<MfaScreen> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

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
    final digits = _code.text;
    return ClinicPage(
      title: 'two_step'.tr,
      subtitle: 'two_step_sub'.tr,
      children: [
        AnimatedEntrance(
          child: PremiumCard(
            padding: const EdgeInsets.all(Space.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: ClinicColors.tealSoft.withValues(alpha: 0.5),
                        ),
                      ),
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          gradient: heroGradient,
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: [
                            BoxShadow(
                              color: ClinicColors.navy.withValues(alpha: 0.28),
                              blurRadius: 18,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.shield_rounded,
                          color: ClinicColors.mint,
                          size: 36,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.lg),
                Text(
                  'enter_code'.tr,
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: Space.sm),
                Text(
                  _session.isLive ? 'enter_code_live'.tr : 'enter_code_demo'.tr,
                  style: Theme.of(context).textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: Space.xl),
                // Six polished digit boxes over one real text field, so
                // paste, autofill and the keyboard behave normally.
                Semantics(
                  textField: true,
                  label: 'enter_code'.tr,
                  child: Stack(
                    children: [
                      Row(
                        children: [
                          for (var i = 0; i < 6; i++) ...[
                            Expanded(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                height: 64,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: i < digits.length
                                      ? ClinicColors.tealSoft
                                      : const Color(0xFFFBFDFE),
                                  borderRadius:
                                      BorderRadius.circular(Radii.inner),
                                  border: Border.all(
                                    color: _error != null
                                        ? ClinicColors.red
                                        : i == digits.length
                                            ? ClinicColors.teal
                                            : ClinicColors.cardBorder,
                                    width: i == digits.length ? 1.8 : 1,
                                  ),
                                ),
                                child: Text(
                                  i < digits.length ? digits[i] : '·',
                                  style: TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w800,
                                    color: i < digits.length
                                        ? ClinicColors.ink
                                        : ClinicColors.slate
                                            .withValues(alpha: 0.5),
                                  ),
                                ),
                              ),
                            ),
                            if (i < 5) const SizedBox(width: Space.sm),
                          ],
                        ],
                      ),
                      Positioned.fill(
                        child: Opacity(
                          opacity: 0,
                          child: TextField(
                            controller: _code,
                            focusNode: _focus,
                            keyboardType: TextInputType.number,
                            maxLength: 6,
                            textAlign: TextAlign.center,
                            autofillHints: const [AutofillHints.oneTimeCode],
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            onChanged: (_) => setState(() => _error = null),
                            onSubmitted: (_) => _verify(),
                            decoration: const InputDecoration(
                              counterText: '',
                              border: InputBorder.none,
                              filled: false,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: Space.md),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.error_rounded,
                        size: 16,
                        color: ClinicColors.red,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: ClinicColors.red,
                            fontWeight: FontWeight.w600,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: Space.xl),
                PrimaryButton(
                  label: _busy ? 'verifying'.tr : 'verify_enter'.tr,
                  icon: Icons.verified_user_rounded,
                  onPressed: _busy ? null : _verify,
                ),
              ],
            ),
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

  @override
  void dispose() {
    _clinicName.dispose();
    _slug.dispose();
    _ownerName.dispose();
    _ownerEmail.dispose();
    _ownerPassword.dispose();
    _facilityName.dispose();
    super.dispose();
  }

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
    ('Single-doctor chamber', Icons.person_rounded),
    ('Multi-doctor clinic', Icons.groups_rounded),
    ('Polyclinic', Icons.local_hospital_rounded),
    ('Diagnostic center', Icons.biotech_rounded),
    ('Multi-branch network', Icons.hub_rounded),
  ];
  static const _allModules = [
    ('Appointments', Icons.calendar_month_rounded),
    ('Queue', Icons.tv_rounded),
    ('Prescriptions', Icons.medication_rounded),
    ('Diagnostics', Icons.biotech_rounded),
    ('Billing', Icons.receipt_long_rounded),
    ('Reports', Icons.bar_chart_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return ClinicPage(
      title: 'setup_title'.tr,
      subtitle:
          '${'step_of'.tr} ${_step + 1} / 3${_session.isLive ? '' : ' · demo'}',
      children: [
        _WizardStepper(step: _step),
        const SizedBox(height: Space.xl),
        AnimatedEntrance(
          key: ValueKey(_step),
          child: PremiumCard(
            padding: const EdgeInsets.all(Space.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_step == 0) ...[
                  SectionHeader(
                    title: 'organization_step'.tr,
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
                  if (largeText) ...[
                    const TextField(
                      decoration: InputDecoration(
                        labelText: 'Timezone',
                        hintText: 'Asia/Dhaka',
                      ),
                    ),
                    const SizedBox(height: Space.lg),
                    const TextField(
                      decoration: InputDecoration(
                        labelText: 'Currency',
                        hintText: 'BDT ৳',
                      ),
                    ),
                  ] else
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
                  SectionHeader(
                    title: 'facility_step'.tr,
                    subtitle: 'Chamber or branch patients visit',
                  ),
                  const SizedBox(height: Space.lg),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final tileWidth = largeText
                          ? constraints.maxWidth
                          : (constraints.maxWidth - Space.md) / 2;
                      return Wrap(
                        spacing: Space.md,
                        runSpacing: Space.md,
                        children: [
                          for (final (type, icon) in _types)
                            SizedBox(
                              width: tileWidth,
                              child: _SelectTile(
                                icon: icon,
                                label: type,
                                selected: _facilityType == type,
                                onTap: () =>
                                    setState(() => _facilityType = type),
                              ),
                            ),
                        ],
                      );
                    },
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
                  SectionHeader(
                    title: 'modules_step'.tr,
                    subtitle: 'Turn on only what this clinic uses',
                  ),
                  const SizedBox(height: Space.lg),
                  for (var i = 0; i < _allModules.length; i++) ...[
                    _ModuleRow(
                      icon: _allModules[i].$2,
                      label: _allModules[i].$1,
                      value: _modules.contains(_allModules[i].$1),
                      onChanged: (on) => setState(() {
                        if (on) {
                          _modules.add(_allModules[i].$1);
                        } else {
                          _modules.remove(_allModules[i].$1);
                        }
                      }),
                    ),
                    if (i < _allModules.length - 1)
                      const SizedBox(height: Space.sm),
                  ],
                ],
              ],
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: Space.lg),
          Container(
            padding: const EdgeInsets.all(Space.lg),
            decoration: BoxDecoration(
              color: ClinicColors.redSoft,
              borderRadius: BorderRadius.circular(Radii.inner),
              border: Border.all(
                color: ClinicColors.red.withValues(alpha: 0.30),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.error_rounded, color: ClinicColors.red),
                const SizedBox(width: Space.sm),
                Expanded(child: Text(_error!)),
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
                  child: Text(
                    'back'.tr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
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
                            ? 'create_clinic'.tr
                            : '${'create_clinic'.tr} (demo)'))
                    : 'continue'.tr,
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

class _WizardStepper extends StatelessWidget {
  const _WizardStepper({required this.step});

  final int step;

  @override
  Widget build(BuildContext context) {
    final labels = [
      'organization_step'.tr,
      'facility_step'.tr,
      'modules_step'.tr,
    ];
    return Semantics(
      label: '${'step_of'.tr} ${step + 1} / 3: ${labels[step]}',
      child: PremiumCard(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.lg,
          vertical: Space.lg,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < 3; i++) ...[
              Expanded(
                child: Column(
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 240),
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: i < step
                            ? tealGradient
                            : i == step
                                ? heroGradient
                                : null,
                        color: i > step ? ClinicColors.surface : null,
                        border: Border.all(
                          color: i == step
                              ? ClinicColors.gold
                              : i > step
                                  ? ClinicColors.cardBorder
                                  : Colors.transparent,
                          width: i == step ? 2 : 1,
                        ),
                        boxShadow: i == step
                            ? [
                                BoxShadow(
                                  color:
                                      ClinicColors.navy.withValues(alpha: 0.28),
                                  blurRadius: 14,
                                  offset: const Offset(0, 6),
                                ),
                              ]
                            : null,
                      ),
                      child: i < step
                          ? const Icon(
                              Icons.check_rounded,
                              color: Colors.white,
                              size: 20,
                            )
                          : Text(
                              '${i + 1}',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                                color: i == step
                                    ? Colors.white
                                    : ClinicColors.slate,
                              ),
                            ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      labels[i],
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight:
                            i == step ? FontWeight.w800 : FontWeight.w600,
                        color:
                            i == step ? ClinicColors.ink : ClinicColors.slate,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
              if (i < 2)
                Container(
                  width: 22,
                  height: 3,
                  margin: const EdgeInsets.only(top: 19),
                  decoration: BoxDecoration(
                    gradient: i < step ? tealGradient : null,
                    color: i < step ? null : ClinicColors.cardBorder,
                    borderRadius: BorderRadius.circular(Radii.pill),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SelectTile extends StatelessWidget {
  const _SelectTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(Radii.inner),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.all(Space.md),
            decoration: BoxDecoration(
              gradient: selected ? heroGradient : null,
              color: selected ? null : const Color(0xFFFBFDFE),
              borderRadius: BorderRadius.circular(Radii.inner),
              border: Border.all(
                color: selected ? Colors.transparent : ClinicColors.cardBorder,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 22,
                  color: selected ? ClinicColors.mint : ClinicColors.tealDark,
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      height: 1.25,
                      color: selected ? Colors.white : ClinicColors.ink,
                    ),
                  ),
                ),
                if (selected)
                  const Icon(
                    Icons.check_circle_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModuleRow extends StatelessWidget {
  const _ModuleRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.symmetric(
        horizontal: Space.md,
        vertical: Space.sm,
      ),
      decoration: BoxDecoration(
        color: value ? ClinicColors.tealSoft.withValues(alpha: 0.55) : null,
        borderRadius: BorderRadius.circular(Radii.inner),
        border: Border.all(
          color: value
              ? ClinicColors.teal.withValues(alpha: 0.35)
              : ClinicColors.cardBorder,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              gradient: value ? heroGradient : null,
              color: value ? null : ClinicColors.surface,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              icon,
              size: 20,
              color: value ? ClinicColors.mint : ClinicColors.slate,
            ),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          Switch(
            value: value,
            activeThumbColor: ClinicColors.teal,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}
