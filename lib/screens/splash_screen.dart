import 'package:flutter/material.dart';

import '../widgets/common/blocks.dart';

/// The app's name for a moment while it opens. On the web the page shows the
/// same mark in the same place before the app has loaded (web/index.html), so
/// the two read as one. Calls [onDone] so the shell can cross-fade in.
class SplashScreen extends StatefulWidget {
  final VoidCallback onDone;

  const SplashScreen({super.key, required this.onDone});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(
    backgroundColor: Colors.transparent,
    body: Center(child: LekhaTitle(size: 72)),
  );
}
