// share_service.dart. Writes a text file and opens the Android share sheet.

import 'dart:io';

import 'package:share_plus/share_plus.dart';

import '../../core/interfaces.dart';

class AndroidShareService implements ShareService {
  const AndroidShareService({required this.cacheFolder});

  final String cacheFolder;

  @override
  Future<void> shareTextFile({
    required String fileName,
    required String text,
    String mimeType = 'text/plain',
  }) async {
    final folder = Directory('$cacheFolder/Shared');
    await folder.create(recursive: true);
    final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-');
    final file = File('${folder.path}/$safeName');
    await file.writeAsString(text, flush: true);
    await SharePlus.instance.share(
      ShareParams(files: <XFile>[XFile(file.path, mimeType: mimeType)]),
    );
  }
}
