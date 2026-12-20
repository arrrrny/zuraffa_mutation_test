// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

/// Renders a progress bar as string.
class ProgressBar {
  ProgressBar(
    this.maximum, {
    this.width = 30,
    this.widthIncludesText = true,
    this.showPercent = true,
    this.showTotal = true,
    this.totalSuffix = '',
    this.left = '[',
    this.right = ']',
    this.bar = '=',
    this.blank = ' ',
    this.partial = '>',
  });
  int current = 0;
  int maximum;
  int width;
  bool widthIncludesText;
  String left = '[';
  String bar = '=';
  String blank = ' ';
  String partial = '>';
  String right = ']';
  String totalSuffix = '';
  bool showPercent = true;
  bool showTotal = true;

  void update(int count) {
    current += count;
  }

  double get progress {
    if (maximum <= 0) {
      return current >= maximum ? 1.0 : 0.0;
    }
    return (current.toDouble() / maximum.toDouble()).clamp(0.0, 1.0);
  }

  @override
  String toString() {
    var rv = left;
    final percent = 100 * progress;

    var suffix = right;
    var textLength = rv.length + suffix.length;
    if (showPercent) {
      suffix += '${percent.toStringAsFixed(0)}%'.padLeft(5);
      textLength += 4;
    }
    if (showTotal) {
      final tmp = current != maximum
          ? ' ($current/$maximum$totalSuffix)'
          : ' ($maximum$totalSuffix)';
      textLength += tmp.length;
      suffix += tmp;
    }
    final space = widthIncludesText
        ? width - textLength
        : width - left.length - right.length;
    if (widthIncludesText && space < 3) {
      // The terminal is too narrow to render the text and a useful bar:
      // degrade to the plain text instead of aborting the run. The closing
      // bracket belongs to the bar, so drop it with the bar.
      final text = suffix.startsWith(right)
          ? suffix.substring(right.length)
          : suffix;
      return text.trimLeft();
    }
    var lower = (space * progress).truncate();
    final real = space.toDouble() * progress;
    if (current != maximum) {
      rv += bar * lower;
      if (lower < real && lower + 1 <= space) {
        rv += partial;
        lower += 1;
      } else if (lower == real && lower > 0) {
        rv = rv.substring(0, rv.length - 1) + partial;
      }
    } else {
      rv += bar * lower;
    }
    final rest = space - lower;
    if (rest > 0) {
      rv += blank * rest;
    }
    return rv + suffix;
  }
}
