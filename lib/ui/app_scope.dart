import 'package:flutter/widgets.dart';

import '../data/evidence.dart';
import '../data/log_store.dart';

/// Hands the log and the camera/location source down the tree, and rebuilds
/// the screens when the log changes. One [InheritedNotifier] instead of a
/// state-management package: there is one piece of shared state.
class LogScope extends InheritedNotifier<LogStore> {
  const LogScope({
    required LogStore super.notifier,
    required this.evidence,
    required super.child,
    super.key,
  });

  final EvidenceSource evidence;

  static LogScope _scope(BuildContext context, {required bool listen}) {
    final scope = listen
        ? context.dependOnInheritedWidgetOfExactType<LogScope>()
        : context.getInheritedWidgetOfExactType<LogScope>();
    assert(scope != null, 'No LogScope above this widget');
    return scope!;
  }

  static LogStore of(BuildContext context) =>
      _scope(context, listen: true).notifier!;

  /// For callbacks that act but need not rebuild.
  static LogStore read(BuildContext context) =>
      _scope(context, listen: false).notifier!;

  static EvidenceSource evidenceOf(BuildContext context) =>
      _scope(context, listen: false).evidence;
}
