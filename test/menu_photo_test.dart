// Menu photos are kept inside the menu item (no Firebase Storage).
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/features/grow/poster_editor_screen.dart';
import 'package:pos_app/features/menu/menu_photo.dart';

void main() {
  final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2, 3, 0xFF, 0xD9]);

  test('round trip through a data link', () {
    final url = menuPhotoDataUrl(jpeg);
    expect(url, startsWith('data:image/jpeg;base64,'));
    expect(isInlinePhoto(url), isTrue);
    expect(isInlinePhoto('https://example.com/a.jpg'), isFalse);
    expect(inlinePhotoBytes(url), jpeg);
    expect(inlinePhotoBytes('https://example.com/a.jpg'), isNull);
  });

  test('posters read inline photos without downloading', () async {
    PosterPhotos.clear();
    var downloads = 0;
    PosterPhotos.fetch = (_) async {
      downloads++;
      return null;
    };
    expect(await PosterPhotos.of(menuPhotoDataUrl(jpeg)), jpeg);
    expect(downloads, 0);
  });

  testWidgets('inline photo shows as an image; bad data shows the fallback', (t) async {
    await t.pumpWidget(MaterialApp(home: Column(children: [
      SizedBox(width: 40, height: 40, child: menuPhoto(menuPhotoDataUrl(jpeg), fallback: const Text('none'))),
      SizedBox(width: 40, height: 40, child: menuPhoto('data:image/jpeg;base64,@@@', fallback: const Text('fallback'))),
    ])));
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('fallback'), findsOneWidget);
  });
}
