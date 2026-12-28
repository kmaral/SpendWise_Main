import 'package:flutter/material.dart';

/// For pages that save or delete something.
mixin SaveOnce<T extends StatefulWidget> on State<T> {
  bool _busy = false;

  /// Runs [save], ignoring taps until it's done: a second tap while the first
  /// is still saving would add the same thing twice. Says so if it fails.
  Future<void> saveOnce(Future<void> Function() save) async {
    if (_busy) return;
    _busy = true;
    try {
      await save();
    } catch (e) {
      debugPrint('Saving failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text("Couldn't save. Please try again.")),
        );
    } finally {
      // A page that has closed can still be tapped while it slides away.
      _busy = mounted && ModalRoute.of(context)?.isActive == false;
    }
  }
}
