import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'app_brand.dart';

Future<String?> pickProfilePhoto() async {
  final file = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 640,
    maxHeight: 640,
    requestFullMetadata: false,
  );
  if (file == null) return null;
  if (await file.length() > 8 * 1024 * 1024) {
    throw const FormatException('Choose an image smaller than 8 MB.');
  }
  final codec = await ui.instantiateImageCodec(await file.readAsBytes());
  try {
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      const size = 160;
      final side = math.min(image.width, image.height).toDouble();
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawImageRect(
        image,
        Rect.fromCenter(
          center: Offset(image.width / 2, image.height / 2),
          width: side,
          height: side,
        ),
        const Rect.fromLTWH(0, 0, 160, 160),
        Paint()..filterQuality = FilterQuality.medium,
      );
      final picture = recorder.endRecording();
      try {
        final thumbnail = await picture.toImage(size, size);
        try {
          final bytes = await thumbnail.toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (bytes == null) {
            throw const FormatException('Image could not be read.');
          }
          return base64Encode(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          );
        } finally {
          thumbnail.dispose();
        }
      } finally {
        picture.dispose();
      }
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.name,
    this.photo = '',
    this.size = 52,
    this.icon,
    this.borderRadius,
  });

  final String name;
  final String photo;
  final double size;
  final IconData? icon;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    Uint8List? bytes;
    if (photo.isNotEmpty) {
      try {
        bytes = base64Decode(photo);
      } on FormatException {
        // Keep initials available if the image is invalid.
      }
    }
    final fallback = icon != null
        ? Icon(icon, color: brandRed, size: size * .46)
        : Text(
            name
                .trim()
                .split(RegExp(r'\s+'))
                .where((part) => part.isNotEmpty)
                .take(2)
                .map((part) => part.characters.first.toUpperCase())
                .join(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: brandDeepRed,
              fontWeight: FontWeight.w800,
              fontSize: size * .31,
            ),
          );
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: borderRadius ?? BorderRadius.circular(size / 2),
        child: Container(
          width: size,
          height: size,
          color: brandTint,
          alignment: Alignment.center,
          child: bytes == null
              ? fallback
              : Image.memory(
                  bytes,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => fallback,
                ),
        ),
      ),
    );
  }
}
