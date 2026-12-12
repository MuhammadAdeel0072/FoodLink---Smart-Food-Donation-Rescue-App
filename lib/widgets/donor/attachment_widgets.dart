import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/strings/donor_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../models/local_attachment.dart';
import '../../repositories/donation_image_store.dart';
import '../../services/attachment_picker.dart';
import '../../state/donor_state.dart';
import 'donor_components.dart';

/// Shared widgets for attachments: donation photos (SRS FR-13) and
/// NGO verification documents (FR-21), decision DEC-19. Donation
/// photos upload as base64 slots in Firestore (Spark plan);
/// verification documents stay device-local.

/// Decode size for a square thumbnail of [size] logical pixels:
/// the image is decoded at display resolution instead of full
/// camera resolution (Phase 4 performance — a 1280px upload shown
/// at 48–96px otherwise decodes and holds the full bitmap).
int _thumbnailDecodeSize(BuildContext context, double size) =>
    (size * MediaQuery.devicePixelRatioOf(context)).ceil();

/// Shows one local image file. If the file is missing, moved or cannot
/// be decoded, a "Photo unavailable" tile is shown instead of an error.
class LocalPhoto extends StatefulWidget {
  const LocalPhoto({
    super.key,
    required this.attachment,
    this.size = 88,
    this.radius = DonorRadius.inner,
  });

  final LocalAttachment attachment;
  final double size;
  final double radius;

  /// Reads the bytes of a local file. Replaced in tests, so widget tests
  /// never touch the file system.
  static Future<Uint8List> Function(String path) loader = (path) =>
      XFile(path).readAsBytes();

  @override
  State<LocalPhoto> createState() => _LocalPhotoState();
}

class _LocalPhotoState extends State<LocalPhoto> {
  // Held in state, not created in build: a rebuild must not
  // re-read the file (Phase 4 performance).
  late Future<Uint8List> _bytes;

  @override
  void initState() {
    super.initState();
    _bytes = _load();
  }

  @override
  void didUpdateWidget(LocalPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attachment.path != widget.attachment.path) {
      _bytes = _load();
    }
  }

  Future<Uint8List> _load() async {
    final bytes = await LocalPhoto.loader(widget.attachment.path);
    if (bytes.isEmpty) throw StateError('Empty image.');
    return bytes;
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final decodeSize = _thumbnailDecodeSize(context, size);
    return Semantics(
      label: DonorStrings.photoSemantics(widget.attachment.fileName),
      image: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: SizedBox(
          width: size,
          height: size,
          child: FutureBuilder<Uint8List>(
            future: _bytes,
            builder: (context, snapshot) {
              if (snapshot.hasError) return _unavailable();
              final bytes = snapshot.data;
              if (bytes == null) {
                return const ColoredBox(color: DonorColors.surfaceAlt);
              }
              return Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                cacheWidth: decodeSize,
                cacheHeight: decodeSize,
                errorBuilder: (_, _, _) => _unavailable(),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _unavailable() => _photoUnavailable(widget.size);
}

/// One uploaded donation photo, resolved from its slot reference
/// through the image store under the viewer's own auth (Firestore
/// rules apply at display time). A missing/forbidden photo shows
/// the same "Photo unavailable" tile as a missing local file.
class StoredPhoto extends StatefulWidget {
  const StoredPhoto({
    super.key,
    required this.imageRef,
    this.size = 88,
    this.radius = DonorRadius.inner,
    this.store,
  });

  final String imageRef;
  final double size;
  final double radius;

  /// Defaults to the production state's image store; tests inject
  /// the in-memory fake.
  final DonationImageStore? store;

  @override
  State<StoredPhoto> createState() => _StoredPhotoState();
}

class _StoredPhotoState extends State<StoredPhoto> {
  // Held in state, not created in build (Phase 4 performance):
  // previously every rebuild started a fresh downloadBytes —
  // a Firestore document read plus base64 decode per rebuild.
  // The store also caches per reference, so remounts and other
  // widgets showing the same ref share one fetch.
  Future<Uint8List>? _bytes;

  DonationImageStore? get _store =>
      widget.store ?? DonorState.instance.imageStore;

  @override
  void initState() {
    super.initState();
    _bytes = _store?.downloadBytes(widget.imageRef);
  }

  @override
  void didUpdateWidget(StoredPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageRef != widget.imageRef ||
        !identical(oldWidget.store, widget.store)) {
      _bytes = _store?.downloadBytes(widget.imageRef);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final decodeSize = _thumbnailDecodeSize(context, size);
    final bytes = _bytes;
    return Semantics(
      label: DonorStrings.photoSemantics(widget.imageRef.split('/').last),
      image: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: SizedBox(
          width: size,
          height: size,
          child: bytes == null
              ? _photoUnavailable(size)
              : FutureBuilder<Uint8List>(
                  future: bytes,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) return _photoUnavailable(size);
                    final data = snapshot.data;
                    if (data == null) {
                      return const ColoredBox(color: DonorColors.surfaceAlt);
                    }
                    return Image.memory(
                      data,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      cacheWidth: decodeSize,
                      cacheHeight: decodeSize,
                      errorBuilder: (_, _, _) => _photoUnavailable(size),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

/// The shared "Photo unavailable" tile for a [size] thumbnail.
Widget _photoUnavailable(double size) => ColoredBox(
  color: DonorColors.neutralSoft,
  child: Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Icon(
        Icons.image_not_supported_outlined,
        color: DonorColors.neutral,
        size: size * 0.3,
      ),
      if (size >= 72)
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text(
            DonorStrings.photoUnavailable,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: DonorColors.neutral),
          ),
        ),
    ],
  ),
);

/// Read-only horizontal strip of donation photos: uploaded photos
/// ([imageRefs]) first, then any not-yet-uploaded local picks.
class DonationPhotoStrip extends StatelessWidget {
  const DonationPhotoStrip({
    super.key,
    required this.photos,
    this.imageRefs = const [],
    this.size = 96,
    this.store,
  });

  final List<LocalAttachment> photos;
  final List<String> imageRefs;
  final double size;
  final DonationImageStore? store;

  @override
  Widget build(BuildContext context) {
    if (photos.isEmpty && imageRefs.isEmpty) {
      return const DonorMetaLine(
        icon: Icons.photo_library_outlined,
        text: DonorStrings.noPhotos,
      );
    }
    final count = imageRefs.length + photos.length;
    return SizedBox(
      height: size,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: count,
        separatorBuilder: (_, _) => const SizedBox(width: DonorSpace.sm),
        itemBuilder: (_, i) => i < imageRefs.length
            ? StoredPhoto(imageRef: imageRefs[i], size: size, store: store)
            : LocalPhoto(attachment: photos[i - imageRefs.length], size: size),
      ),
    );
  }
}

/// Editable list of donation photos for the donation form: add from the
/// gallery or camera (permissions are requested by the OS picker just in
/// time), remove, and see every refused file with its reason. At most
/// [AttachmentPurpose.maxCount] photos (DEC-19).
class DonationPhotosField extends StatefulWidget {
  const DonationPhotosField({
    super.key,
    required this.photos,
    required this.onChanged,
    this.existingRefs = const [],
    this.onExistingRefsChanged,
    this.store,
  });

  /// Newly picked local photos (not yet uploaded).
  final List<LocalAttachment> photos;
  final ValueChanged<List<LocalAttachment>> onChanged;

  /// Already-uploaded photos kept on the donation (Phase 7).
  /// Removing one here deletes its stored slot on save.
  final List<String> existingRefs;
  final ValueChanged<List<String>>? onExistingRefsChanged;
  final DonationImageStore? store;

  int get totalCount => photos.length + existingRefs.length;

  @override
  State<DonationPhotosField> createState() => _DonationPhotosFieldState();
}

class _DonationPhotosFieldState extends State<DonationPhotosField> {
  static const _purpose = AttachmentPurpose.donationPhoto;
  bool _picking = false;
  List<String> _errors = const [];

  Future<void> _add() async {
    final camera = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text(DonorStrings.photoFromGallery),
              onTap: () => Navigator.pop(sheet, false),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text(DonorStrings.photoFromCamera),
              onTap: () => Navigator.pop(sheet, true),
            ),
          ],
        ),
      ),
    );
    if (camera == null || !mounted) return;
    setState(() => _picking = true);
    final result = await pickAttachments(
      purpose: _purpose,
      alreadyAttached: widget.totalCount,
      camera: camera,
    );
    if (!mounted) return;
    setState(() {
      _picking = false;
      _errors = result.errors;
    });
    if (result.accepted.isNotEmpty) {
      widget.onChanged([...widget.photos, ...result.accepted]);
    }
  }

  void _remove(LocalAttachment photo) {
    setState(() => _errors = const []);
    widget.onChanged(widget.photos.where((p) => p != photo).toList());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final full = widget.totalCount >= _purpose.maxCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          DonorStrings.photosRules(
            _purpose.allowedText,
            _purpose.maxSizeText,
            _purpose.maxCount,
          ),
          style: theme.bodySmall,
        ),
        const SizedBox(height: DonorSpace.md),
        if (widget.photos.isNotEmpty || widget.existingRefs.isNotEmpty) ...[
          Wrap(
            spacing: DonorSpace.sm,
            runSpacing: DonorSpace.sm,
            children: [
              for (final ref in widget.existingRefs)
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    StoredPhoto(imageRef: ref, store: widget.store),
                    Positioned(
                      top: -6,
                      right: -6,
                      child: Material(
                        color: DonorColors.danger,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: DonorStrings.removePhoto(
                            ref.split('/').last,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          iconSize: 18,
                          color: Colors.white,
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            setState(() => _errors = const []);
                            widget.onExistingRefsChanged?.call(
                              widget.existingRefs
                                  .where((r) => r != ref)
                                  .toList(),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              for (final photo in widget.photos)
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    LocalPhoto(attachment: photo),
                    Positioned(
                      top: -6,
                      right: -6,
                      child: Material(
                        color: DonorColors.danger,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: DonorStrings.removePhoto(photo.fileName),
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          iconSize: 18,
                          color: Colors.white,
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => _remove(photo),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: DonorSpace.md),
        ],
        for (final error in _errors) ...[
          DonorNotice(
            tone: DonorTone.danger,
            icon: Icons.error_outline,
            message: error,
          ),
          const SizedBox(height: DonorSpace.sm),
        ],
        OutlinedButton.icon(
          icon: _picking
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.add_a_photo_outlined),
          label: Text(
            full
                ? DonorStrings.photosFull(_purpose.maxCount)
                : DonorStrings.addPhotos(
                    widget.photos.length,
                    _purpose.maxCount,
                  ),
          ),
          onPressed: _picking || full ? null : _add,
        ),
      ],
    );
  }
}
