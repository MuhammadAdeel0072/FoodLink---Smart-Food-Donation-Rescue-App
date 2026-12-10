/// NGO verification submission (SRS FR-21 – FR-25).
///
/// Documents are real files chosen with the device file picker and
/// validated by content type and size (decision DEC-19: PDF, JPEG or PNG,
/// at most 10 MB each, at most 5 per submission). Prototype: the files
/// stay on the device; they are not uploaded anywhere. In the Firebase
/// phase each document becomes a file in a private Storage path, readable
/// only by the NGO and administrators (NFR-03, §13.3). Nothing in this
/// record may appear in notification text (FR-59).
library;

import 'local_attachment.dart';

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

/// A supporting document: a validated file on the device plus its kind.
class VerificationDocument {
  const VerificationDocument({
    required this.fileName,
    required this.type,
    required this.selectedAt,
    this.file,
  });

  /// Builds a document from a validated file.
  factory VerificationDocument.fromFile(
    LocalAttachment file,
    VerificationDocumentType type,
  ) => VerificationDocument(
    fileName: file.fileName,
    type: type,
    selectedAt: file.addedAt,
    file: file,
  );

  final String fileName;
  final VerificationDocumentType type;
  final DateTime selectedAt;

  /// The validated file. Null only for a name with no file (older
  /// prototype data), which cannot be submitted.
  final LocalAttachment? file;

  /// A real, validated file is attached. A file name alone never counts.
  bool get hasFile => file != null;

  /// Always false: the prototype keeps files on the device only.
  bool get uploaded => false;

  VerificationDocument withType(VerificationDocumentType newType) =>
      VerificationDocument(
        fileName: fileName,
        type: newType,
        selectedAt: selectedAt,
        file: file,
      );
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
