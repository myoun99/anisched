import 'dart:io';

/// [source] with its comments blanked (line, doc and block comments),
/// strings and line numbers kept: what a source ratchet reads, so that
/// writing about a rule is never breaking it.
String withoutComments(String source) {
  final out = StringBuffer();
  var i = 0;
  // The quote that opened the string being read, or null; triple-quoted
  // strings as their three quotes.
  String? quote;
  var raw = false;
  while (i < source.length) {
    final c = source[i];
    if (quote != null) {
      if (!raw && c == r'\' && i + 1 < source.length) {
        out.write(source.substring(i, i + 2));
        i += 2;
      } else if (source.startsWith(quote, i)) {
        out.write(quote);
        i += quote.length;
        quote = null;
      } else {
        out.write(c);
        i++;
      }
    } else if (source.startsWith('//', i)) {
      while (i < source.length && source[i] != '\n') {
        i++;
      }
    } else if (source.startsWith('/*', i)) {
      // Block comments nest in Dart.
      var depth = 0;
      do {
        if (source.startsWith('/*', i)) {
          depth++;
          i += 2;
        } else if (source.startsWith('*/', i)) {
          depth--;
          i += 2;
        } else {
          if (source[i] == '\n') out.write('\n');
          i++;
        }
      } while (depth > 0 && i < source.length);
    } else if (c == '"' || c == "'") {
      raw = i > 0 && source[i - 1] == 'r';
      quote = source.startsWith(c * 3, i) ? c * 3 : c;
      out.write(quote);
      i += quote.length;
    } else {
      out.write(c);
      i++;
    }
  }
  return out.toString();
}

/// Every `.dart` file under [root], comments blanked: its path from
/// [root] (forward slashes) to its code. Generated files are left out.
Map<String, String> dartSources(String root) {
  final files =
      Directory(root)
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart') && !f.path.endsWith('.g.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  return {
    for (final f in files)
      f.path.substring(root.length + 1).replaceAll(r'\', '/'): withoutComments(
        f.readAsStringSync(),
      ),
  };
}

/// How often [pattern] is found in each file of [sources]; files
/// without it are left out, and so are those in [home] — the one place
/// the pattern belongs.
Map<String, int> countIn(
  Map<String, String> sources,
  Pattern pattern, {
  Set<String> home = const {},
}) => {
  for (final MapEntry(key: file, value: code) in sources.entries)
    if (!home.contains(file) && pattern.allMatches(code).isNotEmpty)
      file: pattern.allMatches(code).length,
};
