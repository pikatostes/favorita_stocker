import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:share_plus/share_plus.dart';

/// Comparte [bytes] como archivo. [origin] ancla el menú en iPad.
Future<void> exportFile(
  Uint8List bytes, {
  required String name,
  required String mimeType,
  Rect? origin,
}) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(bytes, mimeType: mimeType, name: name)],
      fileNameOverrides: [name],
      sharePositionOrigin: origin,
    ),
  );
}
