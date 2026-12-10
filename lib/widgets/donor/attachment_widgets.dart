import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/strings/donor_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../models/local_attachment.dart';
import '../../services/attachment_picker.dart';
import 'donor_components.dart';

/// Shared widgets for local attachments: donation photos (SRS FR-13) and
/// NGO verification documents (FR-21), decision DEC-19. Files stay on the
/// device in this prototype; nothing is uploaded.

/// Shows one local image file. If the file is missing, moved or cannot
/// be decoded, a "Photo unavailable" tile is shown instead of an error.
class LocalPhoto extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return Semantics(
      label: DonorStrings.photoSemantics(attachment.fileName),
      image: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(
          width: size,
          height: size,
          child: FutureBuilder<Uint8List>(
            future: _load(),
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
                errorBuilder: (_, _, _) => _unavailable(),
              );
            },
          ),
        ),
      ),
    );
  }

  Future<Uint8List> _load() async {
    final bytes = await loader(attachment.path);
    if (bytes.isEmpty) throw StateError('Empty image.');
    return bytes;
  }

  Widget _unavailable() => ColoredBox(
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
}

/// Read-only horizontal strip of donation photos.
class DonationPhotoStrip extends StatelessWidget {
  const DonationPhotoStrip({super.key, required this.photos, this.size = 96});

  final List<LocalAttachment> photos;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (photos.isEmpty) {
      return const DonorMetaLine(
        icon: Icons.photo_library_outlined,
        text: DonorStrings.noPhotos,
      );
    }
    return SizedBox(
      height: size,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: photos.length,
        separatorBuilder: (_, _) => const SizedBox(width: DonorSpace.sm),
        itemBuilder: (_, i) => LocalPhoto(attachment: photos[i], size: size),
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
  });

  final List<LocalAttachment> photos;
  final ValueChanged<List<LocalAttachment>> onChanged;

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
      alreadyAttached: widget.photos.length,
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
    final full = widget.photos.length >= _purpose.maxCount;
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
        if (widget.photos.isNotEmpty) ...[
          Wrap(
            spacing: DonorSpace.sm,
            runSpacing: DonorSpace.sm,
            children: [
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
