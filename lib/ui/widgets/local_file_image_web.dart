import 'package:flutter/widgets.dart';

Widget buildLocalFileImage(
  String path, {
  BoxFit? fit,
  double? width,
  AlignmentGeometry alignment = Alignment.center,
  ImageErrorWidgetBuilder? errorBuilder,
}) {
  if (errorBuilder != null) {
    return Builder(
      builder: (context) => errorBuilder(
        context,
        UnsupportedError('Local file images are not supported on Web'),
        null,
      ),
    );
  }
  return const SizedBox.shrink();
}
