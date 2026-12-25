// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/configuration/coverage.dart';
import 'package:zuraffa_mutation_test/src/core/mutated_line.dart';
import 'package:zuraffa_mutation_test/src/reports/file_mutation_results.dart';
import 'package:zuraffa_mutation_test/src/reports/report_data.dart';
import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';
import 'package:zuraffa_mutation_test/src/version.dart';
import 'package:zuraffa_mutation_test/src/reports/string_helpers.dart';
part 'html_report_styles.dart';

/// Writes the results of the tests to a html file in directory [outPath].
/// The report will be named "mutation-test-report.html".
/// [data] holds the results of the test run that will be formatted to html
/// documents.
///
/// [system] is used to make the file system interactions testable.
/// If the [coverage] is provided, then the report will show the instrumented and
/// executed lines in the report.
void writeHTMLReport(
  String outPath,
  ReportData data,
  SystemInteractions system, [
  ProjectLineCoverage? coverage,
]) {
  final indexContent = createTopLevelHtmlFile(data);
  final indexName = createReportFileName(defaultReportName(), outPath, 'html');
  system.createPathsAndWriteFile(indexName, indexContent);
  data.testedFiles.forEach((key, value) {
    final contents = createSourceHtmlFile(
      data,
      value,
      basename(indexName),
      coverage,
    );
    final name = createReportFileName(
      key,
      outPath,
      'html',
      appendReport: false,
      removeInputExt: false,
      removePathsFromInput: false,
    );
    system.createPathsAndWriteFile(name, contents);
  });
}

/// Creates the contents of the top level navigation file.
/// [reporter] holds the results of the test run that will be formatted to html
/// documents.
String createTopLevelHtmlFile(ReportData reporter) {
  final rv = StringBuffer(
    createHtmlFileHeader(
      reporter,
      'top level',
      reporter.totalMutations,
      reporter.foundMutations,
      reporter.totalBlocked,
      true,
      '',
    ),
  );
  rv.write('''
<center>
<table width ="80%" cellspacing="1" border="0">
     <tbody>
     <tr><td width="60%"></td><td width="10%"></td><td width="10%"></td><td width="10%"></td><td width="10%"></td></tr>
     <tr><td class="ItemHead" width="60%">Path</td><td class="ItemHead" width="30%" colspan="3">Detection rate</td><td class="ItemHead" width="10%">Blocked</td></tr>
''');
  reporter.testedFiles.forEach((key, value) {
    rv.write(
      createFileReportLine(
        key,
        value.mutationCount,
        value.detectedCount,
        value.blockedCount,
      ),
    );
  });

  rv.write('''
    </tbody>
</table>
</center>


''');
  rv.write(createHtmlFooter());
  return rv.toString();
}

String removeNewline(String s) {
  if (s.endsWith('\n') || s.endsWith('\r')) {
    return s.substring(0, s.length - 1);
  } else if (s.endsWith('\r\n')) {
    return s.substring(0, s.length - 2);
  }
  return s;
}

String _createMutationReportList(
  int line,
  List<MutatedLine> mutations,
  String title,
) {
  final rv = StringBuffer(
    '<b>$title</b>\n<table class="mutationTable" width="100%">\n',
  );
  int i = 1;
  for (final mut in mutations) {
    if (line == mut.line) {
      if (i > 1) rv.write('<tr><td colspan="3"><hr class="ruler"/></td></tr>');

      rv.write('<tr><td class="mutationLabel" width="5%">$i :</td>');

      rv.write(
        '<td class="mutationText" width="87%">'
        '${mut.formatMutatedCodeToHTML()}</td>',
      );

      rv.write('<td class="match">${mut.mutation.pattern}');
      if (mut.mutation.id != null) {
        rv.write('<span class="tooltip">Id: ${mut.mutation.id}</span>');
      }
      if (mut.killingTest != null) {
        rv.write(
          '<span class="tooltip">Killed by: '
          '${escapeCharsForHtml(mut.killingTest!)}</span>',
        );
      }
      rv.write('</td></tr>');

      ++i;
    }
  }
  rv.write('</table>\n');
  return rv.toString();
}

String createMutationList(int line, FileMutationResults file) {
  final rv = StringBuffer('');
  if (file.lineHasUndetectedMutation(line)) {
    rv.write(
      _createMutationReportList(
        line,
        file.undetectedMutations,
        'Undetected mutations:',
      ),
    );
  }
  if (file.lineHasDetectedMutation(line)) {
    rv.write(
      _createMutationReportList(
        line,
        file.detectedMutations,
        'Detected mutations:',
      ),
    );
  }
  if (file.lineHasTimeoutMutation(line)) {
    rv.write(
      _createMutationReportList(
        line,
        file.timeoutMutations,
        'Mutations that caused a time out:',
      ),
    );
  }
  if (file.lineHasMutationNotCovered(line)) {
    rv.write(
      _createMutationReportList(
        line,
        file.notCoveredByTests,
        'Mutations not covered by tests:',
      ),
    );
  }
  return rv.toString();
}

String _getLineNumberFragment(
  int i,
  FileMutationResults file, [
  ProjectLineCoverage? coverage,
]) {
  var innerStart = '';
  var innerEnd = '';
  if (coverage != null && coverage.lineIsInstrumented(file.path, i)) {
    final covered = coverage.lineIsCovered(file.path, i);
    innerStart = covered
        ? '<span class="covered">'
        : '<span class="instrumented">';
    innerEnd = '</span>';
  }
  return '<span class="lineNumber">$innerStart${i.toString().padLeft(8)} $innerEnd</span>';
}

/// Creates the contents of the top level navigation file.
/// [reporter] holds the results of the test run that will be formatted to html
/// documents.
/// [file] holds the data of the current file.
/// [topLevelFileName] is used to create a link back to the top level file.
String createSourceHtmlFile(
  ReportData reporter,
  FileMutationResults file,
  String topLevelFileName, [
  ProjectLineCoverage? coverage,
]) {
  final rv = StringBuffer(
    createHtmlFileHeader(
      reporter,
      file.path,
      file.mutationCount,
      file.detectedCount,
      file.blockedCount,
      false,
      topLevelFileName,
    ),
  );
  rv.write(
    '<pre class="fileHeader">          Source code</pre>\n<pre class="fileContents">\n',
  );
  var i = 1;
  for (final src in file.contents.split('\n')) {
    final line = escapeCharsForHtml(removeNewline(src));
    final number = _getLineNumberFragment(i, file, coverage);
    if (file.lineHasMutation(i)) {
      final colorClass = file.lineHasProblem(i) ? 'problem' : 'hit';
      rv.write(
        '''<a name="$i"><button class="collapsible $colorClass"><pre class="fileContents">$number$line</pre></button>
<div class="content">
${createMutationList(i, file)}
</div></a>''',
      );
    } else {
      rv.write('<a name="$i">$number$line</a>\n');
    }
    ++i;
  }
  rv.write('</pre>\n');
  rv.write('''
<script>
var coll = document.getElementsByClassName("collapsible");
var i;

for (i = 0; i < coll.length; i++) {
  coll[i].addEventListener("click", function() {
    this.classList.toggle("active");
    var content = this.nextElementSibling;
    if (content.style.maxHeight){
      content.style.maxHeight = null;
    } else {
      content.style.maxHeight = content.scrollHeight + "px";
    }
	for (k = 0; k < coll.length; k++) {
      var content2 = coll[k].nextElementSibling;
      if (content2.style.maxHeight && content.parentElement == content2){
      content2.style.maxHeight = content2.scrollHeight + content.scrollHeight + "px";
    }
      
    }
    
  });
}
</script>''');
  rv.write(createHtmlFooter());
  return rv.toString();
}

String createHtmlFileHeader(
  ReportData reporter,
  String current,
  int total,
  int detected,
  int blocked,
  bool isTopLevel,
  String topLevelFileName,
) {
  final detectedFraction = total > 0 ? 100.0 * detected / total : 100.0;
  final blockedFraction = total > 0 ? 100.0 * blocked / total : 0.0;
  var locationText = current;
  if (!isTopLevel) {
    locationText +=
        ' - <a href="${createParentLinkPrefix(current)}$topLevelFileName">back to top</a>';
  }
  final rv = StringBuffer('''
<!DOCTYPE html>
<html lang="en">
<head>
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>
''');
  rv.write(getCSSFileContents());
  rv.write('</style>\n</head>\n<body>\n');
  rv.write('''
<table width ="100%" cellspacing="0" border="0">
    <tr><td class="title">Mutation test report</td></tr>
     <tr><td><hr class="ruler"/></td></tr>

     <tr>
     <td width="100%">
     <table width="100%" cellpadding="1" border="0">
     <tbody><tr>
     <td class="ItemLabel" width="10%">Current display:</td>
     <td class="ItemText" width="35%">$locationText</td>
     <td width="10%"></td>
     <td class="MiddleHeader" width="15%">Detected</td>
     <td class="MiddleHeader" width="15%">Total</td>
     <td class="MiddleHeader" width="15%">Percentage</td>
     </tr>

     <tr>
     <td class="ItemLabel" width="10%">Date:</td>
     <td class="ItemText" width="35%">${DateTime.now()}</td>
     <td class="ItemLabel" width="10%">Mutations:</td>
     <td class="ItemReport" width="15%">$detected</td>
     <td class="ItemReport" width="15%">$total</td>
     <td class="${selectColor(detectedFraction)}" width="15%">${detectedFraction.toStringAsFixed(1)} %</td>
     </tr>
     
     <tr>
     <td class="ItemLabel" width="10%">Builtin rules:</td>
     <td class="ItemText" width="35%">${reporter.builtinRulesAdded}</td>
     <td class="ItemLabel" width="10%">Blocked:</td>
     <td class="ItemReport" width="15%">$blocked</td>
     <td class="ItemReport" width="15%">$total</td>
     <td class="${selectColor(100.0 - blockedFraction)}" width="15%">${blockedFraction.toStringAsFixed(1)} %</td>
     </tr>
''');
  if (isTopLevel) {
    rv.write('''
     <tr>
     <td class="ItemLabel" width="10%">Quality rating:</td>
     <td class="ItemText" width="35%">${reporter.rating}</td>
     <td class="ItemLabel" width="10%">Success:</td>
     <td class="ItemText" width="15%">${reporter.success}</td>
     <td class="ItemText" width="15%"></td>
     <td class="ItemText" width="15%"></td>
     </tr>
  ''');
  }

  rv.write('''
     </tbody>
     </table>
     </td>
     </tr>
     

     
     <tr><td><hr class="ruler"/></td></tr>
</table>

''');

  return rv.toString();
}

String createFileReportLine(
  String path,
  int mutations,
  int detected,
  int blocked,
) {
  final percentage = mutations > 0 ? 100.0 * detected / mutations : 100.0;
  final timeoutPercentage = mutations > 0 ? 100.0 * blocked / mutations : 0.0;
  return '''
<tr><td class="FileLink" width="60%"><a href="$path.html">$path</a></td>
  <td class="ItemReport" width="10%">
  <table width="100%" cellpadding="0" border="1"><tr>
    <td class="${selectBarColor(percentage)}" width="$percentage%" height="10"></td>
    <td class="barBg" width="${100.0 - percentage}%" height="10"></td>
  </tr></table>
  </td>
  <td class="${selectColor(percentage)}" width="10%">${percentage.toStringAsFixed(1)} %</td>
  <td class="${selectColor(percentage)}" width="10%">$detected / $mutations</td>
  <td class="${selectColor(100.0 - timeoutPercentage)}" width="10%">$blocked / $mutations</td>
</tr>
''';
}
