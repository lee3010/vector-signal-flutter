import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_signal_flutter/vector_signal_flutter.dart';

class _NullTransport implements VectorSignalTransport {
  @override
  Future<VectorSignalSendResult> send(List<Map<String, dynamic>> batch) async =>
      const VectorSignalSendResult(VectorSignalSendStatus.success);
}

/// Records replay uploads and answers with [statusCode].
class _ReplayServer implements HttpClientAdapter {
  int statusCode;
  final List<Map<String, dynamic>> bodies = [];
  _ReplayServer(this.statusCode);

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    bodies.add(options.data as Map<String, dynamic>);
    return ResponseBody.fromString('{}', statusCode, headers: {
      Headers.contentTypeHeader: ['application/json']
    });
  }

  @override
  void close({bool force = false}) {}
}

class _ChartPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawRect(Offset.zero & size, Paint()..color = Colors.blue);

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

const _pngSignature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

void main() {
  group('ReplayMasker', () {
    Future<List<Rect>> masksFor(WidgetTester tester, Widget body,
        {ReplayMasking masking = ReplayMasking.strict}) async {
      final key = GlobalKey();
      await tester.pumpWidget(MaterialApp(
        home: RepaintBoundary(key: key, child: Scaffold(body: body)),
      ));
      return ReplayMasker.collect(key.currentContext!.findRenderObject()!,
          masking: masking);
    }

    Rect rectOf(WidgetTester tester, Finder f) => tester.getRect(f);

    bool covers(List<Rect> masks, Rect target) =>
        masks.any((m) => m.overlaps(target.deflate(1)));

    testWidgets('masks text, fields and VSMask; keeps icons and VSUnmask',
        (tester) async {
      final masks = await masksFor(
        tester,
        Column(children: [
          const Text('Balance 8,900,268.66'),
          const SizedBox(width: 200, child: TextField()),
          const Icon(Icons.home),
          const VSUnmask(child: Text('Payout')),
          VSMask(child: Container(width: 50, height: 50, color: Colors.red)),
        ]),
      );

      expect(covers(masks, rectOf(tester, find.text('Balance 8,900,268.66'))),
          isTrue);
      expect(covers(masks, rectOf(tester, find.byType(TextField))), isTrue);
      expect(covers(masks, rectOf(tester, find.byType(VSMask))), isTrue);
      expect(covers(masks, rectOf(tester, find.byIcon(Icons.home))), isFalse);
      expect(covers(masks, rectOf(tester, find.text('Payout'))), isFalse);
    });

    testWidgets('text fields stay masked even at Relaxed', (tester) async {
      final masks = await masksFor(
        tester,
        const Column(children: [
          Text('Label'),
          SizedBox(width: 200, child: TextField()),
        ]),
        masking: ReplayMasking.relaxed,
      );
      expect(covers(masks, rectOf(tester, find.text('Label'))), isFalse);
      expect(covers(masks, rectOf(tester, find.byType(TextField))), isTrue);
    });

    Widget levelsScreen() => Column(children: [
          const Text('Payout'),
          const Text('Balance 8,900,268.66'),
          const Text('บัญชี ๑๒๓๔'), // Thai digits
          const Text('Somchai'),
          const SizedBox(width: 200, child: TextField()),
          VSMask(child: Container(width: 50, height: 50, color: Colors.red)),
          CustomPaint(size: const Size(80, 40), painter: _ChartPainter()),
        ]);

    testWidgets('Balanced hides text with digits, charts and fields',
        (tester) async {
      final masks = await masksFor(tester, levelsScreen(),
          masking: ReplayMasking.balanced);
      expect(covers(masks, rectOf(tester, find.text('Payout'))), isFalse);
      expect(covers(masks, rectOf(tester, find.text('Somchai'))), isFalse);
      expect(covers(masks, rectOf(tester, find.text('Balance 8,900,268.66'))),
          isTrue);
      expect(covers(masks, rectOf(tester, find.text('บัญชี ๑๒๓๔'))), isTrue);
      expect(covers(masks, rectOf(tester, find.byType(TextField))), isTrue);
      expect(covers(masks, rectOf(tester, find.byType(VSMask))), isTrue);
      expect(
          covers(
              masks,
              rectOf(
                  tester,
                  find.byWidgetPredicate(
                      (w) => w is CustomPaint && w.painter is _ChartPainter))),
          isTrue);
    });

    testWidgets('Relaxed shows text and charts; fields and VSMask stay hidden',
        (tester) async {
      final masks = await masksFor(tester, levelsScreen(),
          masking: ReplayMasking.relaxed);
      expect(covers(masks, rectOf(tester, find.text('Balance 8,900,268.66'))),
          isFalse);
      expect(
          covers(
              masks,
              rectOf(
                  tester,
                  find.byWidgetPredicate(
                      (w) => w is CustomPaint && w.painter is _ChartPainter))),
          isFalse);
      expect(covers(masks, rectOf(tester, find.byType(TextField))), isTrue);
      expect(covers(masks, rectOf(tester, find.byType(VSMask))), isTrue);
    });

    testWidgets('Strict hides every text and chart', (tester) async {
      final masks = await masksFor(tester, levelsScreen());
      for (final text in ['Payout', 'Somchai', 'Balance 8,900,268.66']) {
        expect(covers(masks, rectOf(tester, find.text(text))), isTrue,
            reason: text);
      }
      expect(
          covers(
              masks,
              rectOf(
                  tester,
                  find.byWidgetPredicate(
                      (w) => w is CustomPaint && w.painter is _ChartPainter))),
          isTrue);
    });

    testWidgets('hidden content (offstage, other tabs) adds no masks',
        (tester) async {
      final masks = await masksFor(
        tester,
        const Column(children: [
          Offstage(child: Text('hidden')),
          IndexedStack(index: 0, children: [Text('tab one'), Text('tab two')]),
        ]),
      );
      // Only "tab one" is painted.
      expect(masks, hasLength(1));
    });
  });

  group('masking level', () {
    test('the app floor and the old maskAllText switch win', () {
      const plain = ReplayConfig();
      expect(plain.effectiveMasking(), ReplayMasking.strict);
      expect(
          plain.effectiveMasking(ReplayMasking.relaxed), ReplayMasking.relaxed);

      const floor = ReplayConfig(minMasking: ReplayMasking.balanced);
      expect(floor.effectiveMasking(ReplayMasking.relaxed),
          ReplayMasking.balanced);
      expect(
          floor.effectiveMasking(ReplayMasking.strict), ReplayMasking.strict);

      // ignore: deprecated_member_use
      const legacyOn = ReplayConfig(maskAllText: true);
      expect(legacyOn.effectiveMasking(ReplayMasking.relaxed),
          ReplayMasking.strict);
      // ignore: deprecated_member_use
      const legacyOff = ReplayConfig(maskAllText: false);
      expect(legacyOff.effectiveMasking(), ReplayMasking.relaxed);
      expect(
          legacyOff
              .withRates(sampleRate: 1, onStruggleSampleRate: 0)
              .effectiveMasking(),
          ReplayMasking.relaxed);
    });

    test('settings without a level, or an unknown one, mean Strict', () {
      expect(
          ReplaySettings.fromJson(
                  {'enabled': true, 'sampleRate': 1, 'onStruggleSampleRate': 0})
              .masking,
          ReplayMasking.strict);
      expect(
          ReplaySettings.fromJson({'enabled': true, 'masking': 'off'}).masking,
          ReplayMasking.strict);
      final balanced =
          ReplaySettings.fromJson({'enabled': true, 'masking': 'balanced'});
      expect(balanced.masking, ReplayMasking.balanced);
      expect(ReplaySettings.fromJson(balanced.toJson()).masking,
          ReplayMasking.balanced);
    });
  });

  testWidgets('recorder captures a masked PNG once per visible change',
      (tester) async {
    final server = _ReplayServer(200);
    await tester.runAsync(() => VectorSignal.init(
          writeKey: 'test',
          host: 'http://localhost',
          transport: _NullTransport(),
          storage: MemoryVectorSignalStorage(),
          captureErrors: false,
          captureNativeApi: false,
        ));
    final uploader = ReplayUploader(
        writeKey: 'test',
        host: 'http://localhost',
        dio: Dio()..httpClientAdapter = server);
    final recorder = ReplayRecorder(
      config: const ReplayConfig(sampleRate: 1),
      client: VectorSignal.client!,
      uploader: uploader,
      boundaryKey: VectorSignal.replayBoundaryKey,
    );

    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => VectorSignalTapCapture(child: child!),
      home: const Scaffold(body: Center(child: Text('Wallet 1,000.00'))),
    ));

    // Make sure there is a session, as there is once any event was recorded.
    VectorSignal.track('screen_ready');
    recorder.start();
    await tester.runAsync(recorder.captureNow);
    expect(uploader.queueLength, 1);

    // Nothing changed on screen: the identical frame is skipped.
    await tester.pump();
    await tester.runAsync(recorder.captureNow);
    expect(uploader.queueLength, 1);

    await tester.runAsync(uploader.flush);
    final frame = (server.bodies.single['frames'] as List).single as Map;
    final png = base64Decode(frame['image'] as String);
    expect(png.take(8).toList(), _pngSignature);
    expect(frame['width'], 800);
    expect(frame['sessionId'], VectorSignal.client!.sessionId);
    expect(frame['masking'], 'strict');

    recorder.stop();
    uploader.dispose();
    VectorSignal.shutdown();
  });

  testWidgets('recording pauses after 2 minutes untouched; a touch resumes it',
      (tester) async {
    await tester.runAsync(() => VectorSignal.init(
          writeKey: 'test',
          host: 'http://localhost',
          transport: _NullTransport(),
          storage: MemoryVectorSignalStorage(),
          captureErrors: false,
          captureNativeApi: false,
        ));
    final uploader = ReplayUploader(
        writeKey: 'test',
        host: 'http://localhost',
        dio: Dio()..httpClientAdapter = _ReplayServer(200));
    var now = DateTime(2026, 11, 25, 8);
    final recorder = ReplayRecorder(
      config: const ReplayConfig(sampleRate: 1),
      client: VectorSignal.client!,
      uploader: uploader,
      boundaryKey: VectorSignal.replayBoundaryKey,
      clock: () => now,
    );
    // An endless animation, like an animated mascot on a home screen.
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => VectorSignalTapCapture(child: child!),
      home: const Scaffold(body: Center(child: CircularProgressIndicator())),
    ));

    recorder.start(); // counts as an interaction
    expect(recorder.isIdle, isFalse);
    expect(recorder.hasPendingCapture, isTrue);
    recorder.cancelPendingCapture();

    // While active, an animation frame schedules a capture.
    await tester.pump(const Duration(milliseconds: 16));
    expect(recorder.hasPendingCapture, isTrue);
    recorder.cancelPendingCapture();

    // Nobody touched the phone for 3 minutes: animation frames are ignored.
    now = now.add(const Duration(minutes: 3));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(recorder.isIdle, isTrue);
    expect(recorder.hasPendingCapture, isFalse);

    recorder.notifyInteraction(); // a tap
    expect(recorder.isIdle, isFalse);
    expect(recorder.hasPendingCapture, isTrue);

    recorder.stop();
    uploader.dispose();
    VectorSignal.shutdown();
  });

  testWidgets('recorder stops at maxFramesPerSession', (tester) async {
    await tester.runAsync(() => VectorSignal.init(
          writeKey: 'test',
          host: 'http://localhost',
          transport: _NullTransport(),
          storage: MemoryVectorSignalStorage(),
          captureErrors: false,
          captureNativeApi: false,
        ));
    final uploader = ReplayUploader(
        writeKey: 'test',
        host: 'http://localhost',
        dio: Dio()..httpClientAdapter = _ReplayServer(200));
    final recorder = ReplayRecorder(
      config: const ReplayConfig(sampleRate: 1, maxFramesPerSession: 1),
      client: VectorSignal.client!,
      uploader: uploader,
      boundaryKey: VectorSignal.replayBoundaryKey,
    );

    var label = 'one';
    late StateSetter setLabel;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => VectorSignalTapCapture(child: child!),
      home: Scaffold(
        body: StatefulBuilder(builder: (context, setState) {
          setLabel = setState;
          return Container(
              color: label == 'one' ? Colors.white : Colors.blue,
              child: Text(label));
        }),
      ),
    ));

    VectorSignal.track('screen_ready');
    recorder.start();
    await tester.runAsync(recorder.captureNow);
    expect(recorder.framesThisSession, 1);

    setLabel(() => label = 'two'); // the screen really changes
    await tester.pump();
    await tester.runAsync(recorder.captureNow);
    expect(recorder.framesThisSession, 1);
    expect(uploader.queueLength, 1);

    recorder.stop();
    uploader.dispose();
    VectorSignal.shutdown();
  });

  testWidgets(
      'buffered session keeps frames on the device until a struggle, then sends them',
      (tester) async {
    await tester.runAsync(() => VectorSignal.init(
          writeKey: 'test',
          host: 'http://localhost',
          transport: _NullTransport(),
          storage: MemoryVectorSignalStorage(),
          captureErrors: false,
          captureNativeApi: false,
        ));
    final uploader = ReplayUploader(
        writeKey: 'test',
        host: 'http://localhost',
        dio: Dio()..httpClientAdapter = _ReplayServer(200));
    var now = DateTime(2026, 11, 28, 8);
    final recorder = ReplayRecorder(
      // Not sampled in full; every other session is buffered.
      config: const ReplayConfig(sampleRate: 0, onStruggleSampleRate: 1),
      client: VectorSignal.client!,
      uploader: uploader,
      boundaryKey: VectorSignal.replayBoundaryKey,
      clock: () => now,
    );

    var label = 0;
    late StateSetter setLabel;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => VectorSignalTapCapture(child: child!),
      home: Scaffold(
        body: StatefulBuilder(builder: (context, setState) {
          setLabel = setState;
          return Container(
              color: Color(0xFF000000 + label * 0x111111),
              child: Text('$label'));
        }),
      ),
    ));

    VectorSignal.track('screen_ready');
    recorder.start();
    expect(recorder.mode, ReplayMode.buffer);

    // Three different screens, 40 s apart: kept on the device, nothing sent.
    for (var i = 1; i <= 3; i++) {
      setLabel(() => label = i);
      await tester.pump();
      await tester.runAsync(recorder.captureNow);
      now = now.add(const Duration(seconds: 40));
    }
    expect(uploader.queueLength, 0);
    expect(recorder.bufferedFrames, 3);

    // Struggle 120 s after the first frame: that frame is older than the 60 s
    // window and isn't what was on screen when the window started, so only
    // the last two frames are sent.
    await tester.runAsync(() async {
      recorder.onStruggle(); // also starts sending
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    expect(recorder.mode, ReplayMode.full);
    expect(recorder.bufferedFrames, 0);
    expect(recorder.framesThisSession, 2);
    recorder.cancelPendingCapture();

    // After the struggle, new frames go straight to the uploader.
    setLabel(() => label = 4);
    await tester.pump();
    await tester.runAsync(recorder.captureNow);
    expect(recorder.framesThisSession, 3);

    recorder.stop();
    uploader.dispose();
    VectorSignal.shutdown();
  });

  test('uploader sends a large queue in batches the server accepts', () async {
    final server = _ReplayServer(200);
    final uploader = ReplayUploader(
        writeKey: 'test',
        host: 'http://localhost',
        dio: Dio()..httpClientAdapter = server);
    for (var i = 0; i < 60; i++) {
      uploader.add({'image': 'AAAA', 'i': i});
    }
    // Let the chained flushes finish.
    for (var i = 0; i < 100 && uploader.queueLength > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await uploader.flush();
    }
    expect(uploader.queueLength, 0);
    expect(
        server.bodies.every((b) => (b['frames'] as List).length <= 25), isTrue);
    expect(
        server.bodies.fold<int>(0, (n, b) => n + (b['frames'] as List).length),
        60);
    uploader.dispose();
  });

  test('uploader stops for good when the server has replay off (503)',
      () async {
    final server = _ReplayServer(503);
    final uploader = ReplayUploader(
        writeKey: 'test',
        host: 'http://localhost',
        dio: Dio()..httpClientAdapter = server);
    uploader.add({'image': 'AAAA'});
    await uploader.flush();
    expect(uploader.isDisabled, isTrue);
    uploader.add({'image': 'AAAA'});
    expect(uploader.queueLength, 0);
    uploader.dispose();
  });

  test('uploader keeps frames when offline and caps the buffer', () async {
    final uploader = ReplayUploader(
        writeKey: 'test',
        host: 'http://localhost',
        dio: Dio()..httpClientAdapter = _ReplayServer(500));
    for (var i = 0; i < ReplayUploader.maxQueuedFrames + 10; i++) {
      uploader.add({'image': 'AAAA', 'i': i});
    }
    await uploader.flush();
    expect(uploader.isDisabled, isFalse);
    expect(uploader.queueLength, ReplayUploader.maxQueuedFrames);
    uploader.dispose();
  });

  test('RenderVSMask is a plain proxy', () {
    expect(RenderVSMask(mask: true), isA<RenderProxyBox>());
  });
}
