import 'package:mutation_test/src/configuration/coverage.dart';
import 'package:mutation_test/src/core/shard.dart';
import 'package:mutation_test/src/reports/command_line_report.dart';
import 'package:mutation_test/src/reports/html_report.dart';
import 'package:mutation_test/src/reports/json_report.dart';
import 'package:mutation_test/src/reports/markdown_report.dart';
import 'package:mutation_test/src/reports/report_data.dart';
import 'package:mutation_test/src/reports/report_formats.dart';
import 'package:mutation_test/src/reports/xml_report.dart';
import 'package:mutation_test/src/reports/xunit_report.dart';

/// Creates the test report in directory [outputPath]
/// in the specified [format] using the [results].
/// If the [coverage] is provided, then html reports will show the instrumented and
/// executed lines in the report.
///
/// [scopedFiles] lists every file in mutation scope (used by the JSON report
/// to list 0-mutant files). [shard] carries the shard metadata of this run.
void createReport(ReportData results, String outputPath, ReportFormat format,
    [ProjectLineCoverage? coverage,
    List<String> scopedFiles = const [],
    Shard? shard,
    bool deterministic = false]) {
  writeCommandLineReport(results, results.system);
  results.sort();
  switch (format) {
    case ReportFormat.NONE:
      return;
    case ReportFormat.XML:
      writeXMLReport(outputPath, results, results.system);
      break;
    case ReportFormat.MARKDOWN:
      writeMarkdownReport(outputPath, results, results.system);
      break;
    case ReportFormat.HTML:
      writeHTMLReport(outputPath, results, results.system, coverage);
      break;
    case ReportFormat.XUNIT:
      writeXUnitReport(outputPath, results, results.system,
          deterministic: deterministic);
      break;
    case ReportFormat.JUNIT:
      writeJUnitReport(outputPath, results, results.system,
          deterministic: deterministic);
      break;
    case ReportFormat.json:
      writeJsonReport(outputPath, results, results.system,
          scopedFiles: scopedFiles, shard: shard, deterministic: deterministic);
      break;
    case ReportFormat.ALL:
      writeXMLReport(outputPath, results, results.system);
      writeMarkdownReport(outputPath, results, results.system);
      writeHTMLReport(outputPath, results, results.system, coverage);
      writeXUnitReport(outputPath, results, results.system,
          deterministic: deterministic);
      writeJUnitReport(outputPath, results, results.system,
          deterministic: deterministic);
      writeJsonReport(outputPath, results, results.system,
          scopedFiles: scopedFiles, shard: shard, deterministic: deterministic);
      break;
  }
  results.system.writeLine('Output has been written to $outputPath');
}
