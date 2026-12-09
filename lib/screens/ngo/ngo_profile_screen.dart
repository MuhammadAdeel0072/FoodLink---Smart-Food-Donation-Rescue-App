import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../core/utils/validators.dart';
import '../../models/user_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';
import '../../widgets/ngo/ngo_widgets.dart';
import '../../widgets/status_chip.dart';
import 'ngo_about_screen.dart';
import 'ngo_actions.dart';

/// NGO profile (SRS FR-04 for NGOs): organisation and contact details,
/// a short activity summary, edit, about and logout.
class NgoProfileScreen extends StatelessWidget {
  const NgoProfileScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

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
                        ],
                      ),
                    ],
                  ),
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
                        icon: Icons.email_outlined,
                        label: 'Email',
                        value: ngo.email,
                      ),
                      NgoInfoRow(
                        icon: Icons.phone_outlined,
                        label: 'Phone',
                        value: orDash(ngo.phone),
                      ),
                      NgoInfoRow(
                        icon: Icons.place_outlined,
                        label: 'Working area / city',
                        value: orDash(ngo.workingArea),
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
                        MaterialPageRoute(
                          builder: (_) => NgoEditProfileScreen(state: state),
                        ),
                      );
                      if (saved == true && context.mounted) {
                        showNgoMessage(context, 'NGO profile saved.');
                      }
                    },
                  ),
                ),
                const SizedBox(height: DonorSpace.md),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.health_and_safety_outlined),
                    label: const Text('About & Food Safety'),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const NgoAboutScreen()),
                    ),
                  ),
                ),
                const SizedBox(height: DonorSpace.md),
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

/// Edit NGO profile: name, phone, working area, communities served and
/// description, validated in the form and again in [DonorState].
class NgoEditProfileScreen extends StatefulWidget {
  const NgoEditProfileScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  @override
  State<NgoEditProfileScreen> createState() => _NgoEditProfileScreenState();
}

class _NgoEditProfileScreenState extends State<NgoEditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _area;
  late final TextEditingController _communities;
  late final TextEditingController _description;

  DonorState get _state => widget._state ?? DonorState.instance;

  @override
  void initState() {
    super.initState();
    final ngo = _state.currentDonor;
    _name = TextEditingController(text: ngo?.name ?? '');
    _phone = TextEditingController(text: ngo?.phone ?? '');
    _area = TextEditingController(text: ngo?.workingArea ?? '');
    _communities = TextEditingController(text: ngo?.communitiesServed ?? '');
    _description = TextEditingController(text: ngo?.ngoDescription ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _area.dispose();
    _communities.dispose();
    _description.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    try {
      _state.updateNgoProfile(
        fullName: _name.text,
        phone: _phone.text,
        workingArea: _area.text,
        communitiesServed: _communities.text,
        description: _description.text,
      );
      Navigator.pop(context, true);
    } on StateError catch (e) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return DonorTheme(
      child: Scaffold(
        appBar: AppBar(title: const Text('Edit NGO Profile')),
        body: Form(
          key: _formKey,
          child: NgoPage(
            children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'NGO name'),
                textCapitalization: TextCapitalization.words,
                validator: (v) => Validators.validateRequired(v, 'NGO name'),
              ),
              const SizedBox(height: DonorSpace.lg),
              TextFormField(
                controller: _phone,
                decoration: const InputDecoration(labelText: 'Contact phone'),
                keyboardType: TextInputType.phone,
                validator: Validators.validatePhoneNumber,
              ),
              const SizedBox(height: DonorSpace.lg),
              TextFormField(
                controller: _area,
                decoration: const InputDecoration(
                  labelText: 'Working area / city',
                ),
                textCapitalization: TextCapitalization.words,
                validator: (v) =>
                    Validators.validateRequired(v, 'Working area or city'),
              ),
              const SizedBox(height: DonorSpace.lg),
              TextFormField(
                controller: _communities,
                decoration: const InputDecoration(
                  labelText: 'Communities or people served (optional)',
                ),
                textCapitalization: TextCapitalization.sentences,
              ),
              const SizedBox(height: DonorSpace.lg),
              TextFormField(
                controller: _description,
                decoration: const InputDecoration(
                  labelText: 'Organisation description (optional)',
                  alignLabelWithHint: true,
                ),
                minLines: 3,
                maxLines: 5,
                maxLength: 300,
                textCapitalization: TextCapitalization.sentences,
              ),
              const SizedBox(height: DonorSpace.md),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Save Profile'),
                  onPressed: _save,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
