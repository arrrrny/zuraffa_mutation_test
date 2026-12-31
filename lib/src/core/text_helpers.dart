// Copyright 2026, arrrrny.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:math';

// Pure string/line helpers that have no dependency on the reports layer.
// Kept here so core/ code can use them without importing into reports/
// (MT-21 layer inversion).

/// Finds the line number at [position] in a multiline [text].
/// Indexing starts at 1.
int findLineFromPosition(String text, int position) {
  var rv = 0;
  for (var i = 0; i < min(text.length, position); i++) {
    if (text[i] == '\n') {
      rv += 1;
    }
  }
  return rv + 1;
}

/// Finds the start position of the line at [position] in a multiline [text].
int findBeginOfLineFromPosition(String text, int position) {
  final rv = findFirstTokenBeforePosition(text, position, '\n');
  return rv >= 0 ? rv + 1 : 0;
}

/// Finds the start position of the first [token] before [position] in [text].
int findFirstTokenBeforePosition(String text, int position, String token) {
  if (position < 0) {
    return -1;
  }
  if (position >= text.length) {
    position = text.length;
  }
  return text.lastIndexOf(token, position);
}

/// Finds the start position of the first [token] after [position] in [text].
int findFirstTokenAfterPosition(String text, int position, String token) {
  if (position < 0) {
    position = 0;
  }
  if (position >= text.length) {
    return -1;
  }
  return text.indexOf(token, position);
}

/// Finds the end position of the line at [position] in a multiline [text].
int findEndOfLineFromPosition(String text, int position) {
  final rv = findFirstTokenAfterPosition(text, position, '\n');
  return rv >= 0 ? rv : text.length;
}

/// Converts the inputs to a percentage string "[fraction]/[total]%"
String asPercentString(int fraction, int total) {
  var percent = 0.0;
  if (total > 0) {
    percent = 100.0 * fraction / total;
  }
  return '${percent.toStringAsFixed(2)}%';
}

/// Gets the directory from the given path [path].
String getDirectory(String path) {
  var end = -1;
  if (path.contains('/')) {
    end = path.lastIndexOf('/') + 1;
  }
  if (path.contains('\\')) {
    final end2 = path.lastIndexOf('\\') + 1;
    if (end2 > end) {
      end = end2;
    }
  }
  if (end <= -1 || end > path.length) {
    return '';
  }
  return path.substring(0, end);
}

/// Escapes characters for markdown
String convertToMarkdown(String input) {
  return input.replaceAll('*', '\\*');
}

/// Formats duration [dur] in the range 0 - 100h.
/// If the value is outside of the range, 100+h is displayed.
String formatDuration(Duration dur) {
  final hrs = dur.inHours;
  final mins = dur.inMinutes.remainder(60);
  final secs = dur.inSeconds.remainder(60);
  var rv = '';
  if (hrs > 100) {
    return '100+h';
  } else if (hrs > 0) {
    rv += '${hrs}h ';
  }
  if (mins > 0 || hrs > 0) {
    rv += '${mins}m ';
  }
  rv += '${secs}s';
  return rv;
}

/// Escapes &, < and > in [input] with its Html tokens.
String escapeCharsForHtml(String input) {
  return input
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}
