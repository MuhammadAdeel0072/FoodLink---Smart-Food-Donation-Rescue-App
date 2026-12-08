import '../models/donation_model.dart';

/// Abstract contract for donation storage.
///
/// Phase 2 replaces [InMemoryDonationRepository] with a Firestore
/// repository implementing this same contract.
abstract class DonationRepository {
  List<DonationModel> getAll();
  List<DonationModel> getByDonor(String donorId);
  DonationModel? getById(String id);
  DonationModel create(DonationModel donation);
  DonationModel update(DonationModel donation);
  void replace(DonationModel donation);
}

/// In-memory prototype implementation. Data lives only for the
/// lifetime of the app run — it does NOT persist after restart.
class InMemoryDonationRepository implements DonationRepository {
  InMemoryDonationRepository({List<DonationModel>? seed})
    : _donations = List<DonationModel>.from(seed ?? const <DonationModel>[]);

  final List<DonationModel> _donations;

  @override
  List<DonationModel> getAll() => List<DonationModel>.unmodifiable(_donations);

  @override
  List<DonationModel> getByDonor(String donorId) {
    return _donations.where((d) => d.donorId == donorId).toList();
  }

  @override
  DonationModel? getById(String id) {
    final matches = _donations.where((d) => d.id == id);
    return matches.isEmpty ? null : matches.first;
  }

  @override
  DonationModel create(DonationModel donation) {
    _donations.add(donation);
    return donation;
  }

  @override
  DonationModel update(DonationModel donation) {
    final index = _donations.indexWhere((d) => d.id == donation.id);
    if (index < 0) {
      throw StateError('Donation not found.');
    }
    _donations[index] = donation;
    return donation;
  }

  @override
  void replace(DonationModel donation) => update(donation);
}
