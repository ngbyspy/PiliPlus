import 'dart:typed_data';

import 'package:PiliPlus/services/adskip/analysis_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);
  final String Function(RequestOptions) respond;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      respond(options),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const jobId = '0123456789abcdef0123456789abcdef';
  const token = 'test-token-0123456789abcdef0123456789abcdef';
  AdSkipAnalysisClient client(_Adapter adapter) => AdSkipAnalysisClient(
    dio: Dio()..httpClientAdapter = adapter,
    server: 'https://ngby.top/bili-skip/',
    token: token,
    pollInterval: Duration.zero,
  );

  test(
    'queued analysis completes and all requests carry private authorization',
    () async {
      var polls = 0;
      final adapter = _Adapter((r) {
        if (r.method == 'POST') return '{"id":"$jobId","state":"queued"}';
        polls++;
        return '{"id":"$jobId","state":"${polls == 1 ? 'leased' : 'done'}"}';
      });
      expect(
        await client(adapter).waitForResult(
          bvid: 'BV14741127BN',
          cid: 11,
          isCurrent: () => true,
        ),
        isTrue,
      );
      expect(polls, 2);
      expect(adapter.requests.first.data, {
        'bvid': 'BV14741127BN',
        'cid': '11',
        'duration': 0,
      });
      for (final request in adapter.requests) {
        expect(request.headers['Authorization'], 'Bearer $token');
        expect(request.followRedirects, isFalse);
      }
    },
  );

  test('changing video prevents status requests for the old page', () async {
    var active = true;
    final adapter = _Adapter((_) {
      active = false;
      return '{"id":"$jobId","state":"queued"}';
    });
    expect(
      await client(adapter).waitForResult(
        bvid: 'BV14741127BN',
        cid: 11,
        isCurrent: () => active,
      ),
      isFalse,
    );
    expect(adapter.requests.length, 1);
  });

  test('failed jobs stop and cached jobs need no poll', () async {
    for (final state in ['failed', 'done']) {
      final adapter = _Adapter((_) => '{"id":"cached","state":"$state"}');
      expect(
        await client(adapter).waitForResult(
          bvid: 'BV14741127BN',
          cid: 11,
          isCurrent: () => true,
        ),
        state == 'done',
      );
      expect(adapter.requests.length, 1);
    }
  });

  test('malformed job identifiers are never used in URLs', () async {
    final adapter = _Adapter((_) => '{"id":"../../other","state":"queued"}');
    expect(
      await client(adapter).waitForResult(
        bvid: 'BV14741127BN',
        cid: 11,
        isCurrent: () => true,
      ),
      isFalse,
    );
    expect(adapter.requests.length, 1);
  });

  test('analysis is enabled only for the configured personal endpoint', () {
    expect(
      AdSkipAnalysisClient.supports('https://ngby.top/bili-skip/'),
      isTrue,
    );
    expect(AdSkipAnalysisClient.supports('https://www.bsbsb.top'), isFalse);
    expect(
      AdSkipAnalysisClient.supports('https://other.example/bili-skip'),
      isFalse,
    );
    expect(AdSkipAnalysisClient.supports('http://ngby.top/bili-skip'), isFalse);
  });

  test(
    'partial revisions arrive before completion and duplicates do not refresh',
    () async {
      var poll = 0;
      final seen = <int>[];
      final adapter = _Adapter((request) {
        if (request.method == 'POST') {
          expect((request.data as Map)['watch'], isTrue);
          return '{"id":"$jobId","state":"leased","resultRevision":1}';
        }
        poll++;
        expect(request.queryParameters['watch'], 'true');
        return poll == 1
            ? '{"id":"$jobId","state":"leased","resultRevision":1}'
            : '{"id":"$jobId","state":"done","resultRevision":2}';
      });
      expect(
        await client(adapter).waitForResult(
          bvid: 'BV14741127BN',
          cid: 11,
          isCurrent: () => true,
          onRevision: () async {
            seen.add(poll);
          },
        ),
        isTrue,
      );
      expect(seen, [0, 2]);
    },
  );

  test(
    'changing video while fetching a partial result prevents further polling',
    () async {
      var active = true;
      final adapter = _Adapter(
        (_) => '{"id":"$jobId","state":"leased","resultRevision":1}',
      );
      expect(
        await client(adapter).waitForResult(
          bvid: 'BV14741127BN',
          cid: 11,
          isCurrent: () => active,
          onRevision: () async {
            active = false;
          },
        ),
        isFalse,
      );
      expect(adapter.requests.length, 1);
    },
  );
}
