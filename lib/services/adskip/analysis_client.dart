import 'package:dio/dio.dart';

/// Waits for a private server job without delaying player initialization.
class AdSkipAnalysisClient {
  AdSkipAnalysisClient({
    required this.dio,
    required String server,
    required this.token,
    this.pollInterval = const Duration(seconds: 2),
    this.maxWait = const Duration(minutes: 5),
  }) : server = server.replaceFirst(RegExp(r'/+$'), '');

  final Dio dio;
  final String server;
  final String token;
  final Duration pollInterval;
  final Duration maxWait;

  static bool supports(String server) {
    final uri = Uri.tryParse(server);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host == 'ngby.top' &&
        uri.path.replaceFirst(RegExp(r'/+$'), '') == '/bili-skip';
  }

  Options get _options => Options(
    headers: {'Authorization': 'Bearer $token'},
    followRedirects: false,
    validateStatus: (_) => true,
    sendTimeout: const Duration(seconds: 5),
    receiveTimeout: const Duration(seconds: 5),
  );

  Future<bool> waitForResult({
    required String bvid,
    required int cid,
    required bool Function() isCurrent,
    Future<void> Function()? onRevision,
  }) async {
    if (!isCurrent() || token.length < 32) return false;
    try {
      final response = await dio.post<dynamic>(
        '$server/v1/jobs',
        data: {
          'bvid': bvid,
          'cid': cid.toString(),
          'duration': 0,
          if (onRevision != null) 'watch': true,
        },
        options: _options,
      );
      if (!isCurrent() || response.statusCode != 200) return false;
      var job = response.data;
      if (job is! Map) return false;
      final id = job['id'];
      if (id is! String ||
          (id != 'cached' && !RegExp(r'^[0-9a-f]{32}$').hasMatch(id))) {
        return false;
      }
      final deadline = DateTime.now().add(maxWait);
      var lastRevision = 0;
      while (isCurrent()) {
        final revision = job['resultRevision'];
        if (onRevision != null && revision is int && revision > lastRevision) {
          lastRevision = revision;
          await onRevision();
          if (!isCurrent()) return false;
        }
        if (job['state'] == 'done') return true;
        if (job['state'] != 'queued' && job['state'] != 'leased') return false;
        if (DateTime.now().isAfter(deadline)) return false;
        await Future<void>.delayed(pollInterval);
        if (!isCurrent()) return false;
        final next = await dio.get<dynamic>(
          '$server/v1/jobs/$id',
          queryParameters: onRevision == null ? null : {'watch': 'true'},
          options: _options,
        );
        if (!isCurrent() || next.statusCode != 200 || next.data is! Map) {
          return false;
        }
        job = next.data;
      }
    } catch (_) {
      // Analysis is optional; a network failure must not affect playback.
    }
    return false;
  }
}
