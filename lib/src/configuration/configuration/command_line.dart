part of '../configuration.dart';

/// Splits the text of a &lt;command&gt; element into process and arguments.
///
/// Single quotes, double quotes and backslash escapes keep whitespace inside
/// one token; all other whitespace separates tokens and collapses.
List<String> _splitCommandLine(String input) {
  final tokens = <String>[];
  final current = StringBuffer();
  var inSingleQuotes = false;
  var inDoubleQuotes = false;
  var hasToken = false;
  for (var i = 0; i < input.length; i++) {
    final char = input[i];
    if (inSingleQuotes) {
      if (char == "'") {
        inSingleQuotes = false;
      } else {
        current.write(char);
      }
      continue;
    }
    if (inDoubleQuotes) {
      if (char == '"') {
        inDoubleQuotes = false;
      } else if (char == '\\' &&
          i + 1 < input.length &&
          _doubleQuoteEscapes.contains(input[i + 1])) {
        i++;
        current.write(input[i]);
      } else {
        current.write(char);
      }
      continue;
    }
    if (char == '\\' &&
        i + 1 < input.length &&
        _isBareEscapable(input[i + 1])) {
      i++;
      current.write(input[i]);
      hasToken = true;
    } else if (char == "'") {
      inSingleQuotes = true;
      hasToken = true;
    } else if (char == '"') {
      inDoubleQuotes = true;
      hasToken = true;
    } else if (char.trim().isEmpty) {
      if (hasToken) {
        tokens.add(current.toString());
        current.clear();
        hasToken = false;
      }
    } else {
      current.write(char);
      hasToken = true;
    }
  }
  if (inSingleQuotes || inDoubleQuotes) {
    throw MutationError('Unterminated quote in <command>');
  }
  if (hasToken) {
    tokens.add(current.toString());
  }
  return tokens;
}

/// The characters a bare backslash escapes outside quotes.
///
/// Only whitespace and quotes need escaping to keep an argument together.
/// Everything else stays literal after the backslash, so a Windows path such
/// as `C:\Users\runner\dart.exe` survives the split unchanged (a POSIX shell
/// would eat those backslashes, and with them the path).
bool _isBareEscapable(String char) =>
    char.trim().isEmpty || char == '"' || char == "'";

/// The characters a backslash escapes inside double quotes, mirroring a
/// POSIX shell: before anything else the backslash stays literal, so a
/// quoted regex such as `"matches \d+"` keeps its backslash.
const _doubleQuoteEscapes = {'"', '\\', r'$', '`', '\n'};
