/// Test fixtures for DEC-19 attachments: validated [LocalAttachment]s built
/// from real file signatures, and a fake [AttachmentPicker] so widget tests
/// never open a native picker.
library;

import 'package:foodlink/models/local_attachment.dart';
import 'package:foodlink/models/ngo_verification_model.dart';
import 'package:foodlink/services/attachment_picker.dart';

const pdfHeader = [0x25, 0x50, 0x44, 0x46, 0x2D, 0x31, 0x2E, 0x37];
const jpegHeader = [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46];
const pngHeader = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

/// A picked file with the given content signature.
PickedFileData picked(
  String name, {
  List<int> header = jpegHeader,
  int? sizeBytes,
}) => PickedFileData(
  path: '/device/files/$name',
  name: name,
  // Photos stay under the 180 KB compressed cap; documents keep
  // the 200 KB fixture size other tests assert on.
  sizeBytes:
      sizeBytes ??
      (name.toLowerCase().endsWith('.pdf') ? 200 * 1024 : 120 * 1024),
  header: header,
);

/// A validated attachment, as the picker flow produces it.
LocalAttachment attachment(
  String name, {
  AttachmentPurpose purpose = AttachmentPurpose.donationPhoto,
  List<int>? header,
  int? sizeBytes,
}) => validateAttachment(
  purpose: purpose,
  path: '/device/files/$name',
  fileName: name,
  sizeBytes:
      sizeBytes ??
      (purpose == AttachmentPurpose.donationPhoto ? 120 * 1024 : 200 * 1024),
  header:
      header ??
      (name.toLowerCase().endsWith('.pdf')
          ? pdfHeader
          : name.toLowerCase().endsWith('.png')
          ? pngHeader
          : jpegHeader),
  now: DateTime(2026, 12, 1),
);

/// A verification document backed by a validated local file (DEC-19).
VerificationDocument verificationDoc(
  String name, {
  VerificationDocumentType type =
      VerificationDocumentType.registrationCertificate,
}) => VerificationDocument.fromFile(
  attachment(name, purpose: AttachmentPurpose.verificationDocument),
  type,
);

/// Replays scripted picker results; records how it was called.
class FakeAttachmentPicker implements AttachmentPicker {
  FakeAttachmentPicker({
    this.photos = const [],
    this.documents = const [],
    this.error,
  });

  List<PickedFileData> photos;
  List<PickedFileData> documents;

  /// Thrown by the next pick, simulating e.g. a denied permission.
  Object? error;
  final calls = <String>[];

  @override
  Future<List<PickedFileData>> pickPhotos({
    required int limit,
    bool camera = false,
  }) async {
    calls.add(camera ? 'camera' : 'gallery:$limit');
    if (error != null) throw error!;
    return photos.take(limit).toList();
  }

  @override
  Future<List<PickedFileData>> pickDocuments({required int limit}) async {
    calls.add('documents:$limit');
    if (error != null) throw error!;
    return documents.take(limit).toList();
  }
}
