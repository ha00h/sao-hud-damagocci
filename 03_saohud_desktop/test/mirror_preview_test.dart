import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saohud_desktop/widgets/mirror_preview.dart';

void main() {
  testWidgets('mirror preview shows frames requested from backend', (tester) async {
    HttpOverrides.global = null;
    final jpeg = File('test/fixtures/sample.jpg').readAsBytesSync();
    var requests = 0;
    late HttpServer server;

    await tester.runAsync(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        socket.add(jsonEncode({'type': 'event', 'event': 'yawn'}));
        socket.listen((message) {
          if (jsonDecode(message as String)['type'] == 'get_frame') {
            requests++;
            socket.add(jsonEncode({'type': 'frame', 'format': 'jpeg', 'data': base64Encode(jpeg)}));
          }
        });
      });
    });

    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox(
          width: 320,
          child: MirrorPreview(url: 'ws://127.0.0.1:${server.port}'),
        ),
      ),
    ));
    expect(find.byType(Image), findsNothing);

    for (var i = 0; i < 20 && requests < 2; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.byType(Image), findsOneWidget);
    expect(requests, greaterThan(1));

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
    await tester.runAsync(() => server.close(force: true));
  });

  testWidgets('mirror preview reports unreachable backend', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Center(child: SizedBox(width: 320, child: MirrorPreview(url: 'ws://127.0.0.1:1'))),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();

    expect(find.text('백엔드에 연결할 수 없습니다'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
