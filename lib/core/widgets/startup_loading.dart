import 'package:flutter/widgets.dart';

/// Tracks the loading screens shown while the app starts (Firebase, sign-in
/// check, cafe check…). The startup splash stays on top until none is left,
/// so the user sees one splash with a loader instead of a chain of screens.
class StartupLoading {
  StartupLoading._();

  /// Number of startup loading screens currently on screen.
  static final ValueNotifier<int> active = ValueNotifier<int>(0);

  /// True once the first real screen is shown; later loaders don't count.
  static bool done = false;
}

/// Wraps a loading screen so it counts towards [StartupLoading.active]
/// while the app is still starting.
class StartupLoader extends StatefulWidget {
  const StartupLoader({super.key, required this.child});

  final Widget child;

  @override
  State<StartupLoader> createState() => _StartupLoaderState();
}

class _StartupLoaderState extends State<StartupLoader> {
  bool _counted = false;

  @override
  void initState() {
    super.initState();
    if (!StartupLoading.done) {
      _counted = true;
      StartupLoading.active.value++;
    }
  }

  @override
  void dispose() {
    if (_counted) StartupLoading.active.value--;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
