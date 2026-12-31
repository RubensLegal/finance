import 'package:flutter/widgets.dart';

/// The app's logomark. Use this everywhere the logomark is shown.
class SureLogo extends StatelessWidget {
  const SureLogo({super.key, this.size = 36});

  /// Square edge length in logical pixels.
  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/images/logomark.png',
      width: size,
      height: size,
    );
  }
}
