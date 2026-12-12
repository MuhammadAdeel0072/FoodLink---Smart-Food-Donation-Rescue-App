import 'package:flutter/material.dart';

import '../../core/strings/admin_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../models/donor_type_config.dart';
import '../../state/donor_state.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/donor/donor_components.dart';

/// Admin "Donor Types" manager (Phase 3, Admin More > Management):
/// the categories offered at Donor registration / on donor profiles,
/// stored in `appConfig/donorTypes` (see
/// `docs/firebase/app-config.md`).
///
/// Every change saves immediately (config document + append-only
/// `auditLogs` entry in one batch). Rules require an active,
/// email-verified Admin document for the write; this screen also
/// refuses non-Admin sessions. Removal is blocked while any
/// `users` document references the name — deactivate instead, so
/// existing accounts keep their type. "Other" free text is always
/// offered to donors and is not managed here.
class AdminDonorTypesScreen extends StatefulWidget {
  const AdminDonorTypesScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  @override
  State<AdminDonorTypesScreen> createState() => _AdminDonorTypesScreenState();
}

class _AdminDonorTypesScreenState extends State<AdminDonorTypesScreen> {
  DonorTypeConfig? _config;
  bool _busy = false;

  DonorState get _state => widget._state ?? DonorState.instance;

  bool get _isAdmin => _state.currentDonor?.role == 'Admin';

  @override
  void initState() {
    super.initState();
    if (_isAdmin) _load();
  }

  Future<void> _load() async {
    final config = await _state.loadDonorTypeConfig(force: true);
    if (mounted) setState(() => _config = config);
  }

  /// Persists [categories] with an audit entry; on failure reloads
  /// the stored list so the screen never shows an unsaved state.
  Future<void> _save(
    List<DonorTypeCategory> categories, {
    required String action,
    required String details,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final saved = await _state.saveDonorTypeConfig(
        categories,
        action: action,
        details: details,
      );
      if (!mounted) return;
      setState(() => _config = saved);
      showDonorSnack(context, AdminStrings.donorTypesSaved);
    } on ArgumentError catch (e) {
      if (mounted) showDonorSnack(context, '${e.message}', error: true);
    } catch (_) {
      if (mounted) {
        showDonorSnack(context, AdminStrings.donorTypesSaveFailed, error: true);
      }
      await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _nameDialog({
    required String title,
    String initial = '',
    required String confirmLabel,
  }) {
    final controller = TextEditingController(text: initial);
    final formKey = GlobalKey<FormState>();
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Form(
          key: formKey,
          child: TextFormField(
            key: const ValueKey('donor-type-name-field'),
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            maxLength: DonorTypeConfig.maxNameLength,
            decoration: const InputDecoration(
              labelText: AdminStrings.donorTypesNameLabel,
              counterText: '',
            ),
            validator: (value) => DonorTypeConfig.validateName(value),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(dialogContext, controller.text.trim());
              }
            },
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  }

  Future<void> _add() async {
    final config = _config;
    if (config == null) return;
    final name = await _nameDialog(
      title: AdminStrings.donorTypesAddTitle,
      confirmLabel: AdminStrings.donorTypesAdd,
    );
    if (name == null || !mounted) return;
    await _save(
      <DonorTypeCategory>[
        ...config.categories,
        DonorTypeCategory(name: name, sortOrder: config.categories.length),
      ],
      action: 'donorTypeCategoryAdded',
      details: 'Added donor type "$name".',
    );
  }

  Future<void> _rename(DonorTypeCategory category) async {
    final config = _config;
    if (config == null) return;
    final name = await _nameDialog(
      title: AdminStrings.donorTypesEditTitle,
      initial: category.name,
      confirmLabel: 'Save',
    );
    if (name == null || name == category.name || !mounted) return;
    // Renaming does not rewrite accounts carrying the old name:
    // they keep it and see it as "Other" on their profile.
    await _save(
      <DonorTypeCategory>[
        for (final c in config.categories)
          if (c.name == category.name) c.copyWith(name: name) else c,
      ],
      action: 'donorTypeCategoryRenamed',
      details: 'Renamed donor type "${category.name}" to "$name".',
    );
  }

  Future<void> _setActive(DonorTypeCategory category, bool active) async {
    final config = _config;
    if (config == null) return;
    await _save(
      <DonorTypeCategory>[
        for (final c in config.categories)
          if (c.name == category.name) c.copyWith(active: active) else c,
      ],
      action: active
          ? 'donorTypeCategoryActivated'
          : 'donorTypeCategoryDeactivated',
      details:
          '${active ? 'Activated' : 'Deactivated'} donor type '
          '"${category.name}".',
    );
  }

  Future<void> _move(DonorTypeCategory category, int delta) async {
    final config = _config;
    if (config == null) return;
    final list = List<DonorTypeCategory>.of(config.categories);
    final index = list.indexWhere((c) => c.name == category.name);
    final target = index + delta;
    if (index < 0 || target < 0 || target >= list.length) return;
    list.removeAt(index);
    list.insert(target, category);
    await _save(
      list,
      action: 'donorTypeCategoriesReordered',
      details:
          'Reordered donor types: '
          '${list.map((c) => c.name).join(', ')}.',
    );
  }

  Future<void> _remove(DonorTypeCategory category) async {
    final config = _config;
    if (config == null || _busy) return;
    setState(() => _busy = true);
    bool inUse;
    try {
      inUse = await _state.donorTypeConfigRepository.isNameInUse(category.name);
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        showDonorSnack(context, AdminStrings.donorTypesSaveFailed, error: true);
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (inUse) {
      showDonorSnack(
        context,
        AdminStrings.donorTypesInUse(category.name),
        error: true,
      );
      return;
    }
    final confirmed = await showConfirmDialog(
      context,
      title: AdminStrings.donorTypesRemoveTitle,
      message: AdminStrings.donorTypesRemoveBody(category.name),
      confirmLabel: AdminStrings.donorTypesRemove,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await _save(
      <DonorTypeCategory>[
        for (final c in config.categories)
          if (c.name != category.name) c,
      ],
      action: 'donorTypeCategoryRemoved',
      details: 'Removed donor type "${category.name}".',
    );
  }

  @override
  Widget build(BuildContext context) {
    return DonorTheme(
      child: Scaffold(
        appBar: AppBar(title: const Text(AdminStrings.donorTypes)),
        body: DonorBody(child: _body(context)),
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (!_isAdmin) {
      return const Center(
        child: DonorEmptyState(
          icon: Icons.lock_outline_rounded,
          title: AdminStrings.donorTypes,
          message: AdminStrings.donorTypesAdminOnly,
        ),
      );
    }
    final config = _config;
    if (config == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (config.isFallback) {
      // The document could not be read: never offer to seed/save
      // over a list we failed to load.
      return Center(
        child: DonorEmptyState(
          icon: Icons.cloud_off_outlined,
          title: AdminStrings.donorTypes,
          message: AdminStrings.donorTypesLoadFailed,
          actionLabel: AdminStrings.donorTypesRetry,
          onAction: _load,
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        DonorSpace.page,
        DonorSpace.lg,
        DonorSpace.page,
        DonorSpace.xxxl,
      ),
      children: [
        Text(
          AdminStrings.donorTypesIntro,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: DonorColors.muted),
        ),
        const SizedBox(height: DonorSpace.xl),
        if (!config.exists) ...[
          DonorCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  AdminStrings.donorTypesNotSeededTitle,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: DonorSpace.sm),
                Text(
                  AdminStrings.donorTypesNotSeededBody,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: DonorColors.muted),
                ),
                const SizedBox(height: DonorSpace.md),
                for (final category in config.categories)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.storefront_outlined,
                      color: DonorColors.primary,
                    ),
                    title: Text(category.name),
                  ),
                const SizedBox(height: DonorSpace.md),
                FilledButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _save(
                          DonorTypeConfig.defaultCategories,
                          action: 'donorTypesSeeded',
                          details:
                              'Created default donor types: '
                              '${DonorTypeConfig.defaultNames.join(', ')}.',
                        ),
                  icon: const Icon(Icons.playlist_add_rounded),
                  label: const Text(AdminStrings.donorTypesSeed),
                ),
              ],
            ),
          ),
        ] else ...[
          DonorCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < config.categories.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _categoryRow(context, config.categories[i], i, config),
                ],
                if (config.categories.isEmpty)
                  const ListTile(
                    title: Text('No categories configured'),
                    subtitle: Text(
                      'Donors will only see the "Other" free-text choice.',
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: DonorSpace.lg),
          FilledButton.icon(
            onPressed: _busy ? null : _add,
            icon: const Icon(Icons.add_rounded),
            label: const Text(AdminStrings.donorTypesAdd),
          ),
        ],
      ],
    );
  }

  Widget _categoryRow(
    BuildContext context,
    DonorTypeCategory category,
    int index,
    DonorTypeConfig config,
  ) {
    return ListTile(
      leading: Icon(
        Icons.storefront_outlined,
        color: category.active ? DonorColors.primary : DonorColors.subtle,
      ),
      title: Text(category.name),
      subtitle: Text(
        category.active
            ? AdminStrings.donorTypesActive
            : AdminStrings.donorTypesInactive,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Move up',
            icon: const Icon(Icons.arrow_upward_rounded, size: 20),
            onPressed: _busy || index == 0 ? null : () => _move(category, -1),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Move down',
            icon: const Icon(Icons.arrow_downward_rounded, size: 20),
            onPressed: _busy || index == config.categories.length - 1
                ? null
                : () => _move(category, 1),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Rename',
            icon: const Icon(Icons.edit_outlined, size: 20),
            onPressed: _busy ? null : () => _rename(category),
          ),
          Switch(
            value: category.active,
            onChanged: _busy ? null : (value) => _setActive(category, value),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: AdminStrings.donorTypesRemove,
            icon: const Icon(Icons.delete_outline_rounded, size: 20),
            onPressed: _busy ? null : () => _remove(category),
          ),
        ],
      ),
    );
  }
}
