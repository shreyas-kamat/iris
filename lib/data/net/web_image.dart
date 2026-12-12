/// Fetches an image a reply links to on someone else's host, once the person
/// has tapped for it, so its bytes can be kept for offline.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// The bytes at [url], or null when it is not an image that answered in time
/// and under [maxBytes]. Never throws.
Future<Uint8List?> fetchWebImage(
  String url, {
  Duration timeout = const Duration(seconds: 20),
  int maxBytes = 25 * 1024 * 1024,
}) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) {
    return null;
  }
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.getUrl(uri).timeout(timeout);
    final response = await request.close().timeout(timeout);
    final type = response.headers.contentType?.primaryType;
    if (response.statusCode != HttpStatus.ok ||
        (type != null && type != 'image') ||
        response.contentLength > maxBytes) {
      unawaited(response.drain<void>().catchError((Object _) {}));
      return null;
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(timeout)) {
      bytes.add(chunk);
      if (bytes.length > maxBytes) return null;
    }
    return bytes.takeBytes();
  } on Object {
    return null;
  } finally {
    client.close(force: true);
  }
}
