import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const cosov =
      'https://upos-sz-mirrorcosov.bilivideo.com/upgcxcode/01/video.m4s'
      '?os=cosovbv&upsig=cosov-signature';
  const akamai =
      'https://upos-hz-mirrorakam.akamaized.net/upgcxcode/01/video.m4s'
      '?os=akam&upsig=akamai-signature&hdnts=exp%3D123~hmac%3Dabc&x=one%2btwo';
  const mcdn = 'https://example.mcdn.bilivideo.cn:4483/v1/resource/video.m4s';
  const edge =
      'https://a.edge.mountaintoys.cn:4483/upgcxcode/01/video.m4s'
      '?os=mcdn&upsig=example&x=one%2btwo%3d';
  const resource =
      'https://b.edge.mountaintoys.cn:8082/v1/resource/upgcxcode/01/audio.m4s'
      '?sign=example&x=one%2btwo%3d';

  setUp(() {
    VideoUtils.cdnService = CDNService.akamai;
    VideoUtils.disableAudioCDN = false;
  });

  test('Akamai selects its signed backup without changing any bytes', () {
    expect(VideoUtils.getCdnUrl([cosov, akamai]), akamai);
  });

  test('Akamai keeps a signed primary URL', () {
    expect(VideoUtils.getCdnUrl([akamai, cosov]), akamai);
  });

  test('Akamai finds its backup after a relay URL', () {
    expect(VideoUtils.getCdnUrl([mcdn, cosov, akamai]), akamai);
  });

  test('missing Akamai backup preserves the original primary URL', () {
    expect(VideoUtils.getCdnUrl([cosov]), cosov);
    expect(VideoUtils.getCdnUrl([mcdn, cosov]), mcdn);
  });

  test('Akamai selects the signed audio backup too', () {
    expect(VideoUtils.getCdnUrl([cosov, akamai], isAudio: true), akamai);
  });

  test('disabled audio CDN still keeps the original audio mirror', () {
    VideoUtils.disableAudioCDN = true;
    expect(VideoUtils.getCdnUrl([cosov, akamai], isAudio: true), cosov);
    expect(VideoUtils.getCdnUrl([cosov, akamai]), akamai);
  });

  test('base and backup selection retain their existing behavior', () {
    expect(
      VideoUtils.getCdnUrl([
        mcdn,
        cosov,
        akamai,
      ], defaultCDNService: CDNService.baseUrl),
      mcdn,
    );
    expect(
      VideoUtils.getCdnUrl([
        mcdn,
        cosov,
        akamai,
      ], defaultCDNService: CDNService.backupUrl),
      cosov,
    );
  });

  test('other configured mirrors retain their existing behavior', () {
    expect(
      VideoUtils.getCdnUrl([cosov, akamai], defaultCDNService: CDNService.ali),
      Uri.parse(cosov).replace(host: CDNService.ali.host).toString(),
    );
  });

  test('backup and custom mirrors drop the edge port on both tracks', () {
    for (final audio in [false, true]) {
      for (final cdn in [CDNService.backupUrl, CDNService.hw]) {
        final source = audio ? edge.replaceFirst('video', 'audio') : edge;
        final result = VideoUtils.getCdnUrl(
          [mcdn, source, resource],
          defaultCDNService: cdn,
          isAudio: audio,
        );
        expect(
          result,
          source.replaceFirst(
            'a.edge.mountaintoys.cn:4483',
            cdn.host ?? CDNService.ali.host!,
          ),
        );
        expect(Uri.parse(result).port, 443);
      }
    }
  });

  test('a signed resource stays intact without a usable mirror', () {
    for (final cdn in [CDNService.backupUrl, CDNService.cos]) {
      expect(
        VideoUtils.getCdnUrl([resource], defaultCDNService: cdn),
        resource,
      );
      expect(
        VideoUtils.getCdnUrl([resource, mcdn], defaultCDNService: cdn),
        resource,
      );
      expect(
        VideoUtils.getCdnUrl([resource, cosov], defaultCDNService: cdn),
        cdn == CDNService.backupUrl
            ? cosov
            : cosov.replaceFirst('mirrorcosov', 'mirrorcos'),
      );
    }
  });

  test(
    'base URL keeps the edge port and a legacy relay still uses its proxy',
    () {
      expect(
        VideoUtils.getCdnUrl([
          edge,
          cosov,
        ], defaultCDNService: CDNService.baseUrl),
        edge,
      );
      final relay = Uri.parse(
        VideoUtils.getCdnUrl([mcdn], defaultCDNService: CDNService.backupUrl),
      );
      expect(relay.host, 'proxy-tf-all-ws.bilivideo.com');
      expect(relay.queryParameters['url'], mcdn);
    },
  );

  test('mirror selection uses HTTPS and preserves encoded URL bytes', () {
    const signed = '$cosov&x=a%2bb%3d';
    final source = signed.replaceFirst('https:', 'http:');
    expect(
      VideoUtils.getCdnUrl([source], defaultCDNService: CDNService.hw),
      signed.replaceFirst('mirrorcosov', 'mirrorhw'),
    );
  });

  test('Akamai hostname must match exactly', () {
    const lookalike =
        'https://upos-hz-mirrorakam.akamaized.net.example.com/video.m4s';
    expect(VideoUtils.getCdnUrl([cosov, lookalike, akamai]), akamai);
    expect(VideoUtils.getCdnUrl([cosov, lookalike]), cosov);
  });
}
