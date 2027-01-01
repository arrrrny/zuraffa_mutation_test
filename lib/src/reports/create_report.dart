import 'package:zuraffa_mutation_test/src/configuration/coverage.dart';
import 'package:zuraffa_mutation_test/src/core/shard.dart';
import 'package:zuraffa_mutation_test/src/reports/command_line_report.dart';
import 'package:zuraffa_mutation_test/src/reports/html_report.dart';
import 'package:zuraffa_mutation_test/src/reports/json_report.dart';
import 'package:zuraffa_mutation_test/src/reports/markdown_report.dart';
import 'package:zuraffa_mutation_test/src/reports/report_data.dart';
import 'package:zuraffa_mutation_test/src/reports/report_formats.dart';
import 'package:zuraffa_mutation_test/src/reports/xml_report.dart';
import 'package:zuraffa_mutation_test/src/reports/xunit_report.dart';

/// Creates the test report in directory [outputPath]
/// in the specified [format] using the [results].
/// If the [coverage] is provided, then html reports will show the instrumented and
/// executed lines in the report.
///
/// [shard] carries the shard metadata of this run; [planTotal] is the number
/// of mutants in the whole plan (the JSON report's `totalInScope`).
void createReport(
  ReportData results,
  String outputPath,
  ReportFormat format, {
  ProjectLineCoverage? coverage,
  Shard? shard,
  bool deterministic = false,
  int? planTotal,
  List<String> scopedFiles = const [],
}) {
  writeCommandLineReport(results, results.system);
  results.sort();
  switch (format) {
    case ReportFormat.NONE:
      return;
    case ReportFormat.XML:
      writeXMLReport(outputPath, results, results.system);
      break;
    case ReportFormat.MARKDOWN:
      writeMarkdownReport(
        outputPath,
        results,
        results.system,
        deterministic: deterministic,
      );
      break;
    case ReportFormat.HTML:
      writeHTMLReport(outputPath, results, results.system, coverage);
      break;
    case ReportFormat.XUNIT:
      writeXUnitReport(
        outputPath,
        results,
        results.system,
        deterministic: deterministic,
      );
      break;
    case ReportFormat.JUNIT:
      writeJUnitReport(
        outputPath,
        results,
        results.system,
        deterministic: deterministic,
      );
      break;
    case ReportFormat.JSON:
      writeJsonReport(
        outputPath,
        results,
        results.system,
        shard: shard,
        deterministic: deterministic,
        planTotal: planTotal,
        scopedFiles: scopedFiles,
      );
      break;
    case ReportFormat.ALL:
      writeXMLReport(outputPath, results, results.system);
      writeMarkdownReport(
        outputPath,
        results,
        results.system,
        deterministic: deterministic,
      );
      writeHTMLReport(outputPath, results, results.system, coverage);
      writeXUnitReport(
        outputPath,
        results,
        results.system,
        deterministic: deterministic,
      );
      writeJUnitReport(
        outputPath,
        results,
        results.system,
        deterministic: deterministic,
      );
      writeJsonReport(
        outputPath,
        results,
        results.system,
        shard: shard,
        deterministic: deterministic,
        planTotal: planTotal,
        scopedFiles: scopedFiles,
      );
      break;
  }
  results.system.writeLine('Output has been written to $outputPath');
}
