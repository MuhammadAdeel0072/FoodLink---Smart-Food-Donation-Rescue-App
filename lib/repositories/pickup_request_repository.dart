import '../models/pickup_request_model.dart';

/// Abstract contract for pickup-request storage.
///
/// Phase 2 replaces [InMemoryPickupRequestRepository] with a Firestore
/// repository (for example a `requests` subcollection under each
/// donation) implementing this same contract.
abstract class PickupRequestRepository {
  List<PickupRequestModel> getAll();
  List<PickupRequestModel> getByDonation(String donationId);
  List<PickupRequestModel> getByDonorDonations(List<String> donationIds);
  List<PickupRequestModel> getByNgo(String ngoId);
  PickupRequestModel? getById(String id);
  PickupRequestModel create(PickupRequestModel request);
  PickupRequestModel update(PickupRequestModel request);
}

/// In-memory prototype implementation. Data lives only for the
/// lifetime of the app run — it does NOT persist after restart.
class InMemoryPickupRequestRepository implements PickupRequestRepository {
  InMemoryPickupRequestRepository({List<PickupRequestModel>? seed})
    : _requests = List<PickupRequestModel>.from(
        seed ?? const <PickupRequestModel>[],
      );

  final List<PickupRequestModel> _requests;

  @override
  List<PickupRequestModel> getAll() =>
      List<PickupRequestModel>.unmodifiable(_requests);

  @override
  List<PickupRequestModel> getByDonation(String donationId) {
    return _requests.where((r) => r.donationId == donationId).toList();
  }

  @override
  List<PickupRequestModel> getByDonorDonations(List<String> donationIds) {
    return _requests.where((r) => donationIds.contains(r.donationId)).toList();
  }

  @override
  List<PickupRequestModel> getByNgo(String ngoId) {
    return _requests.where((r) => r.ngoId == ngoId).toList();
  }

  @override
  PickupRequestModel? getById(String id) {
    final matches = _requests.where((r) => r.id == id);
    return matches.isEmpty ? null : matches.first;
  }

  @override
  PickupRequestModel create(PickupRequestModel request) {
    _requests.add(request);
    return request;
  }

  @override
  PickupRequestModel update(PickupRequestModel request) {
    final index = _requests.indexWhere((r) => r.id == request.id);
    if (index < 0) {
      throw StateError('Pickup request not found.');
    }
    _requests[index] = request;
    return request;
  }
}
