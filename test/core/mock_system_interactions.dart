// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:convert';

import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';

class MockSystemInteractions extends SystemInteractions {
  MockSystemInteractions() : super(false, false);

  List<String> argPaths = [];
  List<String> argTexts = [];

  @override
  void createPathsAndWriteFile(String path, String text) {
    argPaths.add(path);
    argTexts.add(text);
  }

  List<String> argLine = [];
  List<String> argverboseLine = [];

  @override
  void verboseWriteLine(String text) {
    argverboseLine.add(text);
  }

  @override
  void writeLine(String text) {
    argLine.add(text);
  }

  @override
  void write(String text) {
    argTexts.add(text);
  }

  void clear() {
    argPaths.clear();
    argTexts.clear();
    argLine.clear();
    argverboseLine.clear();
    rvFileContents.clear();
    rvFileBytes.clear();
    rvFiles = [];
    rvDirectoryContents.clear();
    rvDirectories.clear();
    reads = 0;
    writes = 0;
  }

  /// all existing files for readFile and fileExists if useRealFileSystem is false
  Map<String, String> rvFileContents = {};
  bool useRealFileSystem = true;
  int reads = 0;
  int writes = 0;

  /// file contents written by writeFile, in order
  List<String> filePaths = [];
  List<String> fileTexts = [];

  @override
  String readFile(String path) {
    ++reads;
    argPaths.add(path);
    if (useRealFileSystem) {
      return super.readFile(path);
    }
    if (rvFileContents.containsKey(path)) {
      return rvFileContents[path]!;
    }
    return '';
  }

  /// binary file contents for readFileBytes when [useRealFileSystem] is false
  Map<String, List<int>> rvFileBytes = {};

  @override
  List<int> readFileBytes(String path) {
    ++reads;
    argPaths.add(path);
    if (useRealFileSystem) {
      return super.readFileBytes(path);
    }
    if (rvFileBytes.containsKey(path)) {
      return rvFileBytes[path]!;
    }
    if (rvFileContents.containsKey(path)) {
      return utf8.encode(rvFileContents[path]!);
    }
    return const [];
  }

  @override
  void writeFile(String path, String text) {
    ++writes;
    argPaths.add(path);
    argTexts.add(text);
    filePaths.add(path);
    fileTexts.add(text);
    if (useRealFileSystem) {
      super.writeFile(path, text);
    }
  }

  /// the list of files returned from listDirectoryContents if useRealFileSystem is false
  List<String> rvFiles = [];

  /// the files per directory returned from listDirectoryContents if
  /// useRealFileSystem is false. Falls back to [rvFiles].
  Map<String, List<String>> rvDirectoryContents = {};

  /// The directories that exist if [useRealFileSystem] is false.
  /// When empty, the real file system decides (the historic behavior).
  Set<String> rvDirectories = {};

  @override
  List<String> listDirectoryContents(
    String path,
    bool recurse,
    List<RegExp> patterns,
  ) {
    argPaths.add(path);
    if (useRealFileSystem) {
      return super.listDirectoryContents(path, recurse, patterns);
    }
    return rvDirectoryContents[path] ?? rvFiles;
  }

  @override
  bool fileExists(String path) {
    if (useRealFileSystem) {
      return super.fileExists(path);
    }
    return rvFileContents.containsKey(path) || rvFileBytes.containsKey(path);
  }

  @override
  bool directoryExists(String path) {
    if (useRealFileSystem || rvDirectories.isEmpty) {
      return super.directoryExists(path);
    }
    return rvDirectories.contains(path);
  }
}
