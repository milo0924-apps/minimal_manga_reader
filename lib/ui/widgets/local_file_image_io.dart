import 'dart:io';

import 'package:flutter/widgets.dart';

Widget buildLocalFileImage(
  String path, {
  BoxFit? fit,
  double? width,
  AlignmentGeometry alignment = Alignment.center,
  ImageErrorWidgetBuilder? errorBuilder,
}) {
  return Image.file(
    File(path),
    fit: fit,
    width: width,
    alignment: alignment,
    errorBuilder: errorBuilder,
  );
}
