/// Files attached on the device: donation photographs (SRS FR-13) and NGO
/// verification documents (FR-21). Decision DEC-19 (2026-12-10):
///
/// * photos — JPEG or PNG, at most 180 KB each after the picker's
///   compression (Spark plan: base64 in Firestore, at most 5 per
///   donation; see donation_image_store.dart for the slot caps);
/// * documents — PDF, JPEG or PNG, at most 10 MB each, at most 5 per
///   verification submission.
///
/// The file type is decided from the file's content (its first bytes),
/// never from the name alone (§13.3 "don't trust extensions"); the
/// extension must also agree with the content. The file stays on
/// the device at [LocalAttachment.path] until upload.
library;

/// Content types FoodLink accepts.
enum AttachmentType { jpeg, png, pdf }

extension AttachmentTypeX on AttachmentType {
  String get label {
    switch (this) {
      case AttachmentType.jpeg:
        return 'JPEG image';
      case AttachmentType.png:
        return 'PNG image';
      case AttachmentType.pdf:
        return 'PDF document';
    }
  }

  String get mimeType {
    switch (this) {
      case AttachmentType.jpeg:
        return 'image/jpeg';
      case AttachmentType.png:
        return 'image/png';
      case AttachmentType.pdf:
        return 'application/pdf';
    }
  }

  bool get isImage => this != AttachmentType.pdf;

  Set<String> get extensions {
    switch (this) {
      case AttachmentType.jpeg:
        return const {'jpg', 'jpeg'};
      case AttachmentType.png:
        return const {'png'};
      case AttachmentType.pdf:
        return const {'pdf'};
    }
  }
}

/// What the file is for; each purpose has its own DEC-19 limits.
enum AttachmentPurpose { donationPhoto, verificationDocument }

extension AttachmentPurposeRules on AttachmentPurpose {
  Set<AttachmentType> get allowedTypes =>
      this == AttachmentPurpose.donationPhoto
      ? const {AttachmentType.jpeg, AttachmentType.png}
      : const {AttachmentType.pdf, AttachmentType.jpeg, AttachmentType.png};

  int get maxBytes =>
      this == AttachmentPurpose.donationPhoto ? 180000 : 10 * 1024 * 1024;

  int get maxCount => 5;

  String get allowedText => this == AttachmentPurpose.donationPhoto
      ? 'JPEG or PNG'
      : 'PDF, JPEG or PNG';

  String get maxSizeText =>
      this == AttachmentPurpose.donationPhoto ? '180 KB' : '10 MB';

  String get noun =>
      this == AttachmentPurpose.donationPhoto ? 'photo' : 'document';
}

/// A validated file on the device.
class LocalAttachment {
  const LocalAttachment({
    required this.path,
    required this.fileName,
    required this.sizeBytes,
    required this.type,
    required this.addedAt,
  });

  /// Device path returned by the picker. Private: never copied into
  /// notifications, history text or public maps (BR-15, FR-59).
  final String path;
  final String fileName;
  final int sizeBytes;
  final AttachmentType type;
  final DateTime addedAt;

  String get sizeText {
    if (sizeBytes >= 1024 * 1024) {
      return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (sizeBytes >= 1024) return '${(sizeBytes / 1024).round()} KB';
    return '$sizeBytes B';
  }

  /// Metadata only (no path): what a server record would hold.
  Map<String, dynamic> toMap() => {
    'fileName': fileName,
    'sizeBytes': sizeBytes,
    'type': type.name,
    'addedAt': addedAt.millisecondsSinceEpoch,
  };
}

/// Detects the content type from the first bytes of a file, or null when
/// it is not one FoodLink accepts.
AttachmentType? sniffAttachmentType(List<int> header) {
  bool starts(List<int> magic) {
    if (header.length < magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (header[i] != magic[i]) return false;
    }
    return true;
  }

  if (starts(const [0xFF, 0xD8, 0xFF])) return AttachmentType.jpeg;
  if (starts(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
    return AttachmentType.png;
  }
  if (starts(const [0x25, 0x50, 0x44, 0x46, 0x2D])) return AttachmentType.pdf;
  return null;
}

/// Validates one picked file against the DEC-19 rules for [purpose].
/// Throws [ArgumentError] with a user-readable message.
LocalAttachment validateAttachment({
  required AttachmentPurpose purpose,
  required String path,
  required String fileName,
  required int sizeBytes,
  required List<int> header,
  DateTime? now,
}) {
  final name = fileName.trim().isEmpty ? 'This file' : fileName.trim();
  if (path.trim().isEmpty) {
    throw ArgumentError('$name could not be read.');
  }
  if (sizeBytes <= 0) {
    throw ArgumentError('$name is empty.');
  }
  if (sizeBytes > purpose.maxBytes) {
    throw ArgumentError(
      purpose == AttachmentPurpose.donationPhoto
          ? '$name is too large after compression '
                '(over ${purpose.maxSizeText}). Choose a smaller photo.'
          : '$name is larger than ${purpose.maxSizeText}. '
                'Choose a smaller file.',
    );
  }
  final type = sniffAttachmentType(header);
  if (type == null || !purpose.allowedTypes.contains(type)) {
    throw ArgumentError(
      '$name is not a ${purpose.allowedText} file. Only '
      '${purpose.allowedText} files are accepted.',
    );
  }
  final dot = name.lastIndexOf('.');
  final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  if (ext.isNotEmpty && !type.extensions.contains(ext)) {
    throw ArgumentError(
      '$name is named .$ext but its content is a ${type.label}. Rename or '
      'choose another file.',
    );
  }
  return LocalAttachment(
    path: path,
    fileName: name,
    sizeBytes: sizeBytes,
    type: type,
    addedAt: now ?? DateTime.now(),
  );
}

/// Checks the number of files for [purpose] (DEC-19).
void validateAttachmentCount(AttachmentPurpose purpose, int count) {
  if (count > purpose.maxCount) {
    throw ArgumentError(
      'You can attach at most ${purpose.maxCount} ${purpose.noun}s.',
    );
  }
}
