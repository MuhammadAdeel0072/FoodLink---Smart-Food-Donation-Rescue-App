import 'package:flutter/material.dart';

import '../../core/strings/account_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/validators.dart';
import '../../repositories/local_auth_repository.dart';
import '../../state/donor_state.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/donor/donor_components.dart';

/// Edit donor profile (SRS FR-06). Only the name, phone and donor type
/// can change; the sign-in email and account type are shown read-only
/// (FR-04). Everything is validated here for feedback and again in
/// [AccountWorkflow.updateDonorProfile]. Leaving with unsaved changes
/// asks first; a failed save keeps every value.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late String _donorType;
  late final String _initialName;
  late final String _initialPhone;
  late final String _initialType;

  /// A save error from the state, shown beside its field.
  AccountFieldError? _serverError;

  DonorState get _state => widget._state ?? DonorState.instance;

  @override
  void initState() {
    super.initState();
    final donor = _state.currentDonor;
    _initialName = donor?.name ?? '';
    _initialPhone = donor?.phone ?? '';
    _initialType = AccountWorkflow.donorTypes.contains(donor?.donorType)
        ? donor!.donorType
        : AccountWorkflow.donorTypes.first;
    _donorType = _initialType;
    _nameController = TextEditingController(text: _initialName);
    _phoneController = TextEditingController(text: _initialPhone);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  bool get _dirty =>
      _nameController.text.trim() != _initialName ||
      _phoneController.text.trim() != _initialPhone ||
      _donorType != _initialType;

  String? _serverErrorFor(AccountField field) =>
      _serverError?.field == field ? _serverError!.message : null;

  void _clearServerError(AccountField field) {
    if (_serverError?.field == field) setState(() => _serverError = null);
  }

  void _save() {
    FocusScope.of(context).unfocus();
    setState(() => _serverError = null);
    if (!_formKey.currentState!.validate()) return;
    try {
      _state.updateDonorProfile(
        name: _nameController.text,
        phone: _phoneController.text,
        donorType: _donorType,
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } on AccountFieldError catch (e) {
      setState(() => _serverError = e);
    } on ArgumentError catch (e) {
      showDonorSnack(context, '${e.message}', error: true);
    } on StateError catch (e) {
      showDonorSnack(context, e.message, error: true);
    }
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
  Widget build(BuildContext context) {
    final donor = _state.currentDonor;
    if (donor == null || donor.role != 'Donor') {
      return DonorTheme(
        child: Scaffold(
          appBar: AppBar(title: const Text('Edit Profile')),
          body: const Center(
            child: DonorEmptyState(
              icon: Icons.person_off_outlined,
              title: AccountStrings.notSignedInTitle,
              message: AccountStrings.donorOnlyMessage,
            ),
          ),
        ),
      );
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: DonorTheme(
        child: Scaffold(
          appBar: AppBar(title: const Text('Edit Profile')),
          bottomNavigationBar: DonorBottomBar(
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _leave,
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: DonorSpace.md),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: _save,
                    child: const Text('Save Profile'),
                  ),
                ),
              ],
            ),
          ),
          body: Form(
            key: _formKey,
            child: DonorBody(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(
                  DonorSpace.page,
                  DonorSpace.sm,
                  DonorSpace.page,
                  DonorSpace.xxxl,
                ),
                children: [
                  Text(
                    'Keep your details up to date so approved NGOs can reach '
                    'you about pickups.',
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: DonorColors.muted),
                  ),
                  const SizedBox(height: DonorSpace.xl),
                  TextFormField(
                    key: const ValueKey('profile-name-field'),
                    controller: _nameController,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.name],
                    maxLength: Validators.maxNameLength,
                    forceErrorText: _serverErrorFor(AccountField.name),
                    onChanged: (_) => _clearServerError(AccountField.name),
                    decoration: const InputDecoration(
                      labelText: 'Full name or organisation',
                      prefixIcon: Icon(Icons.person_outline_rounded),
                      counterText: '',
                    ),
                    validator: (value) => Validators.validateAccountName(
                      value,
                      label: 'full name',
                    ),
                  ),
                  const SizedBox(height: DonorSpace.lg),
                  TextFormField(
                    key: const ValueKey('profile-phone-field'),
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.telephoneNumber],
                    forceErrorText: _serverErrorFor(AccountField.phone),
                    onChanged: (_) => _clearServerError(AccountField.phone),
                    decoration: const InputDecoration(
                      labelText: 'Phone (optional)',
                      hintText: 'e.g. 0300-1234567',
                      prefixIcon: Icon(Icons.phone_outlined),
                    ),
                    validator: Validators.validateOptionalPhone,
                  ),
                  const SizedBox(height: DonorSpace.lg),
                  Text(
                    'Donor type',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: DonorSpace.sm),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final type in AccountWorkflow.donorTypes)
                        ChoiceChip(
                          label: Text(type),
                          selected: type == _donorType,
                          onSelected: (_) => setState(() => _donorType = type),
                        ),
                    ],
                  ),
                  const SizedBox(height: DonorSpace.xl),
                  // FR-04: protected fields are shown, never editable.
                  TextFormField(
                    initialValue: donor.email,
                    enabled: false,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      helperText: AccountStrings.emailLocked,
                      prefixIcon: Icon(Icons.email_outlined),
                      suffixIcon: Icon(Icons.lock_outline_rounded, size: 18),
                    ),
                  ),
                  const SizedBox(height: DonorSpace.lg),
                  TextFormField(
                    initialValue: donor.role,
                    enabled: false,
                    decoration: const InputDecoration(
                      labelText: 'Account type',
                      helperText: AccountStrings.roleLocked,
                      prefixIcon: Icon(Icons.badge_outlined),
                      suffixIcon: Icon(Icons.lock_outline_rounded, size: 18),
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
