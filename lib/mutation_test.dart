/// Compatibility shim: the primary library is now
/// `package:zuraffa_mutation_test/zuraffa_mutation_test.dart` (matching the
/// package name, as pub.dev expects). This file re-exports it so existing
/// `package:zuraffa_mutation_test/mutation_test.dart` imports keep working.
library;

export 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';
