import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../models/local_attachment.dart';

/// Device pickers for donation photos (SRS FR-13) and verification
/// documents (FR-21), decision DEC-19. Screens talk to [instance], so
/// tests replace it with a fake and never open a native picker.
///
/// Every picked file is validated by [validateAttachment] (content type
/// sniffed from the first bytes, size, extension). Cancelling a picker
/// returns an empty result, never an error.
abstract class AttachmentPicker {
  static AttachmentPicker instance = DeviceAttachmentPicker();

  /// Lets the user choose up to [limit] photos from the gallery, or take
  /// one with the camera when [camera] is true.
  Future<List<PickedFileData>> pickPhotos({
    required int limit,
    bool camera = false,
  });

  /// Lets the user choose PDF/JPEG/PNG documents.
  Future<List<PickedFileData>> pickDocuments({required int limit});
}

/// A file as returned by a picker, before validation.
class PickedFileData {
  const PickedFileData({
    required this.path,
    required this.name,
    required this.sizeBytes,
    required this.header,
  });

  final String path;
  final String name;
  final int sizeBytes;

  /// The first bytes of the file, used to detect its real type.
  final List<int> header;

  static Future<PickedFileData> fromXFile(XFile file, {String? name}) async {
    final size = await file.length();
    final header = <int>[];
    await for (final chunk in file.openRead(0, size < 16 ? size : 16)) {
      header.addAll(chunk);
    }
    return PickedFileData(
      path: file.path,
      name: name ?? file.name,
      sizeBytes: size,
      header: header,
    );
  }
}

/// Outcome of picking: accepted files plus one message per refused file.
class AttachmentPickResult {
  const AttachmentPickResult({
    this.accepted = const [],
    this.errors = const [],
  });

  final List<LocalAttachment> accepted;
  final List<String> errors;

  bool get cancelled => accepted.isEmpty && errors.isEmpty;
}

/// Picks and validates files for [purpose]. [alreadyAttached] counts
/// toward the DEC-19 maximum. Picker failures (permission denied, no
/// camera) become an error message instead of an exception.
Future<AttachmentPickResult> pickAttachments({
  required AttachmentPurpose purpose,
  required int alreadyAttached,
  bool camera = false,
  AttachmentPicker? picker,
}) async {
  final room = purpose.maxCount - alreadyAttached;
  if (room <= 0) {
    return AttachmentPickResult(
      errors: [
        'You can attach at most ${purpose.maxCount} ${purpose.noun}s. '
            'Remove one to add another.',
      ],
    );
  }
  final source = picker ?? AttachmentPicker.instance;
  List<PickedFileData> picked;
  try {
    picked = purpose == AttachmentPurpose.donationPhoto
        ? await source.pickPhotos(limit: room, camera: camera)
        : await source.pickDocuments(limit: room);
  } catch (e) {
    debugPrint('Attachment picker failed: $e');
    return const AttachmentPickResult(
      errors: [
        'The file could not be opened. Check the app has permission to '
            'access your files and try again.',
      ],
    );
  }
  final accepted = <LocalAttachment>[];
  final errors = <String>[];
  for (final file in picked) {
    if (accepted.length >= room) {
      errors.add(
        '${file.name} was not added: at most ${purpose.maxCount} '
        '${purpose.noun}s are allowed.',
      );
      continue;
    }
    try {
      accepted.add(
        validateAttachment(
          purpose: purpose,
          path: file.path,
          fileName: file.name,
          sizeBytes: file.sizeBytes,
          header: file.header,
        ),
      );
    } on ArgumentError catch (e) {
      errors.add('${e.message}');
    }
  }
  return AttachmentPickResult(accepted: accepted, errors: errors);
}

/// The real pickers: `image_picker` for photos, `file_picker` for
/// documents.
///
/// Donation photos are compressed by the picker itself (Spark
/// plan: photos are base64 in Firestore, capped at 180 KB each —
/// see donation_image_store.dart): resized to at most
/// [photoMaxDimension]×[photoMaxDimension] and re-encoded at
/// [photoQuality]. A photo still over the cap after compression
/// is refused by validation with a clear message, never
/// truncated. Verification documents are not compressed.
class DeviceAttachmentPicker implements AttachmentPicker {
  /// Longest edge of a picked donation photo, in pixels.
  static const double photoMaxDimension = 1280;

  /// JPEG quality for picked donation photos (0–100).
  static const int photoQuality = 70;

  DeviceAttachmentPicker({ImagePicker? imagePicker})
    : _images = imagePicker ?? ImagePicker();

  final ImagePicker _images;

  @override
  Future<List<PickedFileData>> pickPhotos({
    required int limit,
    bool camera = false,
  }) async {
    final List<XFile> files;
    if (camera) {
      final shot = await _images.pickImage(
        source: ImageSource.camera,
        maxWidth: photoMaxDimension,
        maxHeight: photoMaxDimension,
        imageQuality: photoQuality,
      );
      files = shot == null ? const [] : [shot];
    } else if (limit == 1) {
      final one = await _images.pickImage(
        source: ImageSource.gallery,
        maxWidth: photoMaxDimension,
        maxHeight: photoMaxDimension,
        imageQuality: photoQuality,
      );
      files = one == null ? const [] : [one];
    } else {
      files = await _images.pickMultiImage(
        limit: limit,
        maxWidth: photoMaxDimension,
        maxHeight: photoMaxDimension,
        imageQuality: photoQuality,
      );
    }
    return Future.wait(files.map(PickedFileData.fromXFile));
  }

  @override
  Future<List<PickedFileData>> pickDocuments({required int limit}) async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Choose verification documents',
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
    );
    return Future.wait(
      files.map((f) => PickedFileData.fromXFile(f.xFile, name: f.name)),
    );
  }
}
