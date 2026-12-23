import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the native OS share sheet for [file] with a valid iPad/iOS popover anchor.
Future<ShareResult> shareFileWithOrigin(
  BuildContext context, {
  required File file,
  String? mimeType,
  String? subject,
  String? text,
}) async {
  Rect shareOrigin = const Rect.fromLTWH(0, 0, 1, 1);
  final renderObject = context.findRenderObject();
  if (renderObject is RenderBox && renderObject.hasSize) {
    final size = renderObject.size;
    if (size.width > 0 && size.height > 0) {
      shareOrigin = renderObject.localToGlobal(Offset.zero) & size;
    }
  }

  return SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: mimeType)],
      subject: subject,
      text: text,
      sharePositionOrigin: shareOrigin,
    ),
  );
}
