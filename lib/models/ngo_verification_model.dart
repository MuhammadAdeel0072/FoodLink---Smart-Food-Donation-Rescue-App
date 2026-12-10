/// NGO verification submission (SRS FR-21 – FR-25).
///
/// Phase 1 prototype: documents are *selected* (name and type only) and
/// are never uploaded anywhere. In the Firebase phase each document
/// becomes a file in a private Storage path, readable only by the NGO
/// and administrators (NFR-03, §13.3), and allowed types and sizes come
/// from DEC-19. Nothing in this record may appear in notification text
/// (FR-59).
library;

/// Kinds of supporting document an NGO can attach.
enum VerificationDocumentType {
  registrationCertificate,
  taxExemption,
  representativeId,
  other,
}

extension VerificationDocumentTypeLabel on VerificationDocumentType {
  String get label {
    switch (this) {
      case VerificationDocumentType.registrationCertificate:
        return 'Registration certificate';
      case VerificationDocumentType.taxExemption:
        return 'Tax exemption certificate';
      case VerificationDocumentType.representativeId:
        return 'Representative ID';
      case VerificationDocumentType.other:
        return 'Other supporting document';
    }
  }
}

/// A selected (not uploaded) supporting document.
class VerificationDocument {
  const VerificationDocument({
    required this.fileName,
    required this.type,
    required this.selectedAt,
  });

  final String fileName;
  final VerificationDocumentType type;
  final DateTime selectedAt;

  /// Always false in the prototype: there is no file storage yet.
  bool get uploaded => false;
}

/// The NGO's current verification information and the latest decision.
/// The status itself lives on the user record
/// (`UserModel.verificationStatus`) so there is a single source of truth.
class NgoVerificationRecord {
  const NgoVerificationRecord({
    required this.ngoId,
    this.registrationNumber = '',
    this.registeringAuthority = '',
    this.yearEstablished = '',
    this.notes = '',
    this.documents = const <VerificationDocument>[],
    this.submittedAt,
    this.submissionCount = 0,
    this.reviewedAt,
    this.reviewerName = '',
    this.decisionReason = '',
  });

  final String ngoId;
  final String registrationNumber;
  final String registeringAuthority;
  final String yearEstablished;
  final String notes;
  final List<VerificationDocument> documents;
  final DateTime? submittedAt;
  final int submissionCount;
  final DateTime? reviewedAt;
  final String reviewerName;
  final String decisionReason;

  NgoVerificationRecord copyWith({
    String? registrationNumber,
    String? registeringAuthority,
    String? yearEstablished,
    String? notes,
    List<VerificationDocument>? documents,
    DateTime? submittedAt,
    int? submissionCount,
    DateTime? reviewedAt,
    String? reviewerName,
    String? decisionReason,
  }) {
    return NgoVerificationRecord(
      ngoId: ngoId,
      registrationNumber: registrationNumber ?? this.registrationNumber,
      registeringAuthority: registeringAuthority ?? this.registeringAuthority,
      yearEstablished: yearEstablished ?? this.yearEstablished,
      notes: notes ?? this.notes,
      documents: documents ?? this.documents,
      submittedAt: submittedAt ?? this.submittedAt,
      submissionCount: submissionCount ?? this.submissionCount,
      reviewedAt: reviewedAt ?? this.reviewedAt,
      reviewerName: reviewerName ?? this.reviewerName,
      decisionReason: decisionReason ?? this.decisionReason,
    );
  }
}
