import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';

class BackupFileService {
  static const int schemaVersion = 1;

  const BackupFileService();

  /// The backup file's bytes, in the exact `{schemaVersion, payload}` shape
  /// [readBackupPayload] expects. Web shares these directly (no filesystem).
  Uint8List backupBytes(Map<String, dynamic> payload) {
    return utf8.encode(
      jsonEncode({'schemaVersion': schemaVersion, 'payload': payload}),
    );
  }

  String backupFileName() =>
      'lekha_backup_${DateTime.now().millisecondsSinceEpoch}.json';

  /// Write a backup snapshot to a shareable `.json` file and return its path.
  /// The caller shares it so the user can keep it off-device. Not for web.
  Future<String> writeBackupFile(Map<String, dynamic> payload) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/${backupFileName()}');
    await file.writeAsBytes(backupBytes(payload));
    return file.path;
  }

  Future<XFile?> pickBackupFile() => openFile(
    acceptedTypeGroups: [
      const XTypeGroup(
        label: 'Backup',
        extensions: ['json'],
        mimeTypes: ['application/json'],
        uniformTypeIdentifiers: ['public.json'],
      ),
    ],
  );

  /// Read through the picked file itself, not its path: in a browser there is
  /// no path to open, which is why importing never worked on the web app.
  Future<Map<String, dynamic>> readBackupPayload(XFile file) async {
    final decoded = jsonDecode(utf8.decode(await file.readAsBytes()));
    if (decoded is! Map) {
      throw const FormatException('Backup file is not a JSON object');
    }
    final map = Map<String, dynamic>.from(decoded);
    final version = map['schemaVersion'];
    if (version is! int || version != schemaVersion) {
      throw FormatException('Unsupported backup schemaVersion: $version');
    }
    final payload = map['payload'];
    if (payload is! Map) {
      throw const FormatException('Backup file payload is missing');
    }
    return Map<String, dynamic>.from(payload);
  }
}
