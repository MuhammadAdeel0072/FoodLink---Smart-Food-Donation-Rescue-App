import 'package:flutter/material.dart';

import '../../core/strings/account_strings.dart';
import '../../core/strings/ngo_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/validators.dart';
import '../../models/user_model.dart';
import '../../repositories/local_auth_repository.dart';
import '../../state/donor_state.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/donor/donor_components.dart';
import '../../widgets/ngo/ngo_widgets.dart';
import '../../widgets/status_chip.dart';
import 'ngo_about_screen.dart';
import 'ngo_actions.dart';
import 'ngo_history_screen.dart';
import 'ngo_issue_report_screen.dart';
import 'ngo_verification_screen.dart';

/// NGO organisation profile (SRS FR-20): organisation and contact
/// details with a completion meter, verification status (FR-22, FR-25),
/// activity summary, and links to history, issue reports, about and
/// logout.
class NgoProfileScreen extends StatelessWidget {
  const NgoProfileScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  void _open(BuildContext context, Widget screen) =>
      Navigator.push(context, DonorPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final state = _state ?? DonorState.instance;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final ngo = state.currentDonor;
          if (ngo == null) {
            return Scaffold(
              appBar: AppBar(title: const Text('NGO Profile')),
              body: const Center(child: Text('You are signed out.')),
            );
          }
          String orDash(String v) => v.trim().isEmpty ? 'Not provided' : v;
          final theme = Theme.of(context).textTheme;
          final completion = state.ngoProfileCompletion(ngo);
          final missing = state
              .ngoProfileChecklist(ngo)
              .where((i) => !i.$2)
              .map((i) => i.$1)
              .toList();
          return Scaffold(
            appBar: AppBar(title: const Text('NGO Profile')),
            body: NgoPage(
              children: [
                DonorCard(
                  padding: const EdgeInsets.all(DonorSpace.xl),
                  child: Column(
                    children: [
                      InitialsAvatar(name: ngo.name, size: 72),
                      const SizedBox(height: DonorSpace.md),
                      Text(
                        ngo.name,
                        textAlign: TextAlign.center,
                        style: theme.headlineSmall?.copyWith(fontSize: 22),
                      ),
                      const SizedBox(height: DonorSpace.sm),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          StatusChip(
                            label: ngo.role,
                            color: DonorColors.primary,
                          ),
                          StatusChip(
                            label: ngo.status.label,
                            color: ngo.status == AccountStatus.active
                                ? DonorColors.primary
                                : DonorColors.danger,
                          ),
                          if (ngo.isSampleAccount)
                            const StatusChip(
                              label: AccountStrings.sampleAccountLabel,
                              color: DonorColors.warning,
                            ),
                        ],
                      ),
                      const SizedBox(height: DonorSpace.lg),
                      Semantics(
                        label:
                            'Profile ${(completion * 100).round()} percent complete',
                        excludeSemantics: true,
                        child: Column(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(
                                DonorRadius.pill,
                              ),
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(end: completion),
                                duration: DonorMotion.duration(
                                  context,
                                  DonorMotion.progress,
                                ),
                                builder: (_, v, _) => LinearProgressIndicator(
                                  value: v,
                                  minHeight: 8,
                                  color: DonorColors.primary,
                                  backgroundColor: DonorColors.surfaceAlt,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              completion >= 1
                                  ? 'Organisation profile complete'
                                  : 'Profile ${(completion * 100).round()}% complete · '
                                        'missing: ${missing.join(', ')}',
                              textAlign: TextAlign.center,
                              style: theme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: DonorSpace.lg),
                NgoVerificationStatusCard(
                  user: ngo,
                  record: state.myVerification,
                  onTap: () =>
                      _open(context, NgoVerificationScreen(state: state)),
                ),
                const SizedBox(height: DonorSpace.lg),
                Row(
                  children: [
                    Expanded(
                      child: NgoStatTile(
                        label: 'Total requests',
                        value: state.myNgoRequests.length,
                        icon: Icons.assignment_outlined,
                      ),
                    ),
                    const SizedBox(width: DonorSpace.md),
                    Expanded(
                      child: NgoStatTile(
                        label: 'Delivered',
                        value: state.ngoDeliveredCount,
                        icon: Icons.task_alt,
                        color: DonorColors.teal,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: DonorSpace.xxl),
                const DonorSectionHeader(title: 'Organisation & contact'),
                DonorCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: DonorSpace.lg,
                    vertical: DonorSpace.xs,
                  ),
                  child: Column(
                    children: [
                      NgoInfoRow(
                        icon: Icons.person_outline,
                        label: 'Contact person',
                        value: orDash(ngo.contactPerson),
                      ),
                      NgoInfoRow(
                        icon: Icons.email_outlined,
                        label: 'Email',
                        value: ngo.email,
                      ),
                      NgoInfoRow(
                        icon: Icons.alternate_email,
                        label: 'Official email',
                        value: orDash(ngo.officialEmail),
                      ),
                      NgoInfoRow(
                        icon: Icons.phone_outlined,
                        label: 'Phone',
                        value: orDash(ngo.phone),
                      ),
                      NgoInfoRow(
                        icon: Icons.home_work_outlined,
                        label: 'Organisation address',
                        value: orDash(ngo.organizationAddress),
                      ),
                      NgoInfoRow(
                        icon: Icons.place_outlined,
                        label: 'General area',
                        value: orDash(ngo.workingArea),
                      ),
                      NgoInfoRow(
                        icon: Icons.map_outlined,
                        label: 'Service area',
                        value: orDash(ngo.serviceArea),
                      ),
                      NgoInfoRow(
                        icon: Icons.groups_outlined,
                        label: 'Communities served',
                        value: orDash(ngo.communitiesServed),
                      ),
                      NgoInfoRow(
                        icon: Icons.info_outline,
                        label: 'About the organisation',
                        value: orDash(ngo.ngoDescription),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: DonorSpace.xxl),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit Profile'),
                    onPressed: () async {
                      final saved = await Navigator.push<bool>(
                        context,
                        DonorPageRoute(
                          builder: (_) => NgoEditProfileScreen(state: state),
                        ),
                      );
                      if (saved == true && context.mounted) {
                        showNgoMessage(context, 'NGO profile saved.');
                      }
                    },
                  ),
                ),
                const SizedBox(height: DonorSpace.lg),
                DonorCard(
                  padding: EdgeInsets.zero,
                  shadow: false,
                  child: Column(
                    children: [
                      _LinkTile(
                        icon: Icons.history_rounded,
                        title: NgoStrings.historyTitle,
                        onTap: () =>
                            _open(context, NgoHistoryScreen(state: state)),
                      ),
                      const Divider(height: 1),
                      _LinkTile(
                        icon: Icons.flag_outlined,
                        title: NgoStrings.myReports,
                        onTap: () =>
                            _open(context, NgoIssueReportsScreen(state: state)),
                      ),
                      const Divider(height: 1),
                      _LinkTile(
                        icon: Icons.health_and_safety_outlined,
                        title: 'About & Food Safety',
                        onTap: () => _open(context, const NgoAboutScreen()),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: DonorSpace.lg),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: DonorColors.danger,
                    ),
                    icon: const Icon(Icons.logout),
                    label: const Text('Log Out'),
                    onPressed: () => confirmNgoLogout(context, state),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _LinkTile extends StatelessWidget {
  const _LinkTile({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      minTileHeight: 56,
      leading: Icon(icon, color: DonorColors.primary),
      title: Text(title),
      trailing: const Icon(
        Icons.chevron_right_rounded,
        color: DonorColors.subtle,
      ),
      onTap: onTap,
    );
  }
}

/// Edit the organisation profile (SRS FR-20): every field is required,
/// validated in the form and again in [DonorState].
class NgoEditProfileScreen extends StatefulWidget {
  const NgoEditProfileScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  @override
  State<NgoEditProfileScreen> createState() => _NgoEditProfileScreenState();
}

class _NgoEditProfileScreenState extends State<NgoEditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _person;
  late final TextEditingController _officialEmail;
  late final TextEditingController _phone;
  late final TextEditingController _address;
  late final TextEditingController _area;
  late final TextEditingController _serviceArea;
  late final TextEditingController _communities;
  late final TextEditingController _description;

  DonorState get _state => widget._state ?? DonorState.instance;

  /// Field values when the screen opened, to detect unsaved changes.
  late final List<String> _initial;

  List<TextEditingController> get _controllers => [
    _name,
    _person,
    _officialEmail,
    _phone,
    _address,
    _area,
    _serviceArea,
    _communities,
    _description,
  ];

  bool get _dirty {
    final now = _controllers.map((c) => c.text.trim()).toList();
    for (var i = 0; i < now.length; i++) {
      if (now[i] != _initial[i]) return true;
    }
    return false;
  }

  Future<void> _leave() async {
    if (!_dirty) {
      Navigator.pop(context, false);
      return;
    }
    final discard = await showConfirmDialog(
      context,
      title: AccountStrings.discardTitle,
      message: AccountStrings.discardMessage,
      confirmLabel: AccountStrings.discard,
      cancelLabel: AccountStrings.keepEditing,
      destructive: true,
    );
    if (discard && mounted) Navigator.pop(context, false);
  }

  @override
  void initState() {
    super.initState();
    final ngo = _state.currentDonor;
    _name = TextEditingController(text: ngo?.name ?? '');
    _person = TextEditingController(text: ngo?.contactPerson ?? '');
    // Default the official email to the sign-in email.
    _officialEmail = TextEditingController(
      text: (ngo?.officialEmail.isNotEmpty ?? false)
          ? ngo!.officialEmail
          : ngo?.email ?? '',
    );
    _phone = TextEditingController(text: ngo?.phone ?? '');
    _address = TextEditingController(text: ngo?.organizationAddress ?? '');
    _area = TextEditingController(text: ngo?.workingArea ?? '');
    _serviceArea = TextEditingController(text: ngo?.serviceArea ?? '');
    _communities = TextEditingController(text: ngo?.communitiesServed ?? '');
    _description = TextEditingController(text: ngo?.ngoDescription ?? '');
    _initial = _controllers.map((c) => c.text.trim()).toList();
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    try {
      _state.updateNgoOrganizationProfile(
        name: _name.text,
        contactPerson: _person.text,
        officialEmail: _officialEmail.text,
        phone: _phone.text,
        address: _address.text,
        generalArea: _area.text,
        serviceArea: _serviceArea.text,
        description: _description.text,
        communitiesServed: _communities.text,
      );
      Navigator.pop(context, true);
    } catch (e) {
      // The form keeps every value so the NGO can correct it.
      showNgoMessage(context, ngoErrorText(e));
    }
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? Function(String?)? validator,
    TextInputType? keyboard,
    int maxLines = 1,
    int? maxLength,
    String? hint,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: DonorSpace.lg),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboard,
        minLines: maxLines > 1 ? 3 : 1,
        maxLines: maxLines,
        maxLength: maxLength,
        textCapitalization: keyboard == null
            ? TextCapitalization.sentences
            : TextCapitalization.none,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          alignLabelWithHint: maxLines > 1,
        ),
        validator: validator,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    String? required(String? v, String label) =>
        Validators.validateRequired(v, label);
    final ngo = _state.currentDonor;
    if (ngo == null || ngo.role != 'NGO') {
      return DonorTheme(
        child: Scaffold(
          appBar: AppBar(title: const Text('Edit NGO Profile')),
          body: const Center(
            child: DonorEmptyState(
              icon: Icons.person_off_outlined,
              title: AccountStrings.notSignedInTitle,
              message:
                  'Sign in with an NGO account to edit an organisation '
                  'profile.',
            ),
          ),
        ),
      );
    }
    final status = ngo.verificationStatus;
    final reviewed =
        status == NgoVerificationStatus.verified ||
        status == NgoVerificationStatus.pending;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: DonorTheme(
        child: Scaffold(
          appBar: AppBar(title: const Text('Edit NGO Profile')),
          body: Form(
            key: _formKey,
            child: NgoPage(
              children: [
                // FR-04 / FR-22: protected fields are shown, never editable,
                // and saving cannot change the verification status.
                DonorCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NgoInfoRow(
                        icon: Icons.email_outlined,
                        label: 'Sign-in email (cannot be changed)',
                        value: ngo.email,
                      ),
                      NgoInfoRow(
                        icon: Icons.verified_user_outlined,
                        label: 'Verification status',
                        value: ngo.verificationIsDemo
                            ? '${status.label} (demo)'
                            : status.label,
                      ),
                      const SizedBox(height: DonorSpace.sm),
                      Text(
                        reviewed
                            ? '${AccountStrings.ngoVerificationKept} '
                                  '${AccountStrings.ngoIdentityChangeNote}'
                            : AccountStrings.ngoVerificationKept,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: DonorSpace.lg),
                _field(
                  _name,
                  'NGO name',
                  validator: (v) => required(v, 'NGO name'),
                ),
                _field(
                  _person,
                  'Contact person',
                  validator: (v) => required(v, 'Contact person'),
                ),
                _field(
                  _officialEmail,
                  'Official email',
                  keyboard: TextInputType.emailAddress,
                  validator: (v) {
                    final base = required(v, 'Official email');
                    if (base != null) return base;
                    return InMemoryLocalAuthRepository.isValidEmail(v!)
                        ? null
                        : 'Enter a valid email address.';
                  },
                ),
                _field(
                  _phone,
                  'Contact phone',
                  keyboard: TextInputType.phone,
                  validator: Validators.validatePhoneNumber,
                ),
                _field(
                  _address,
                  'Organisation address',
                  hint: 'Office address (not shown on public cards)',
                  validator: (v) => required(v, 'Organisation address'),
                ),
                _field(
                  _area,
                  'Working area / city',
                  validator: (v) => required(v, 'Working area or city'),
                ),
                _field(
                  _serviceArea,
                  'Service area',
                  hint: 'Where you distribute food',
                  validator: (v) => required(v, 'Service area'),
                ),
                _field(_communities, 'Communities or people served (optional)'),
                _field(
                  _description,
                  'Organisation description',
                  maxLines: 5,
                  maxLength: 300,
                  validator: (v) => required(v, 'Organisation description'),
                ),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _leave,
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: DonorSpace.md),
                    Expanded(
                      child: FilledButton.icon(
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('Save Profile'),
                        onPressed: _save,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
