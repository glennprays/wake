/// File I/O seams for JSON export / import of sequences.
///
/// Function providers (like `clockProvider`) so widget tests inject capturing
/// fakes instead of opening the system file picker.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'config_transfer_provider.g.dart';

/// Saves [bytes] as [fileName] through the system save dialog; false when the
/// user cancels.
typedef SaveConfigFile = Future<bool> Function(
  String fileName,
  Uint8List bytes,
);

@riverpod
SaveConfigFile saveConfigFile(Ref ref) => (fileName, bytes) async {
      final uri = await FilePicker.saveFile(
        fileName: fileName,
        bytes: bytes,
        mimeType: 'application/json',
      );
      return uri != null;
    };

/// Lets the user pick a JSON file and returns its text; null when cancelled.
typedef PickConfigFile = Future<String?> Function();

@riverpod
PickConfigFile pickConfigFile(Ref ref) => () async {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (file == null) return null;
      return utf8.decode(await file.readAsBytes());
    };
