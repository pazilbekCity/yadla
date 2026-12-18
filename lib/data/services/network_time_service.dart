import 'dart:io';

/// Signature for fetching current UTC time from a network header.
typedef NetworkTimeFetcher = Future<DateTime?> Function();

/// Fetches UTC wall-clock time from an HTTP `Date` response header.
///
/// Returns `null` when offline, timed out, or unparseable so offline app usage
/// is never blocked by network failures.
Future<DateTime?> fetchNetworkTimeUtc({
  Duration timeout = const Duration(seconds: 3),
}) async {
  const endpoints = [
    'https://www.google.com/generate_204',
    'https://www.cloudflare.com',
  ];

  final client = HttpClient()..connectionTimeout = timeout;
  try {
    for (final rawUrl in endpoints) {
      try {
        final request = await client.headUrl(Uri.parse(rawUrl)).timeout(timeout);
        final response = await request.close().timeout(timeout);
        await response.drain<void>();
        final dateHeader = response.headers.value(HttpHeaders.dateHeader);
        if (dateHeader != null && dateHeader.trim().isNotEmpty) {
          return HttpDate.parse(dateHeader).toUtc();
        }
      } catch (_) {
        // Try next fallback endpoint silently.
      }
    }
    return null;
  } finally {
    client.close(force: true);
  }
}
