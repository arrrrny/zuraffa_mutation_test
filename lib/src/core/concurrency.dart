// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

/// Parses the value of the `-j`/`--concurrency` option.
///
/// Accepts a positive integer or `auto` (the number of processors on this
/// machine). Returns null when [value] is not a valid concurrency.
int? parseConcurrency(String? value) {
  if (value == null) {
    return 1;
  }
  final trimmed = value.trim();
  if (trimmed == 'auto') {
    return Platform.numberOfProcessors;
  }
  final parsed = int.tryParse(trimmed);
  if (parsed == null || parsed < 1) {
    return null;
  }
  return parsed;
}
