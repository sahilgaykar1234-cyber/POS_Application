// The reel plan (what is on screen when) and its motion curves.
import 'package:flutter_test/flutter_test.dart';

import 'package:pos_app/features/grow/poster_models.dart';
import 'package:pos_app/features/grow/reel/reel_script.dart';

void main() {
  test('style per template; texts from the recipe; CTA in the customers\' language', () {
    final r = PosterRecipe.start(PosterTemplate.combo, lang: PosterLang.gu).copyWith(title: 'Pizza + Coke', offer: 'ફક્ત ₹249');
    final s = ReelScript.fromRecipe(r, shopName: ' Flamy Wood ', phone: '98250 12345', photoCount: 5, hasLogo: true);
    expect(s.style, ReelStyle.combo);
    expect(s.hook, 'કોમ્બો ઓફર');
    expect(s.title, 'Pizza + Coke');
    expect(s.badge, 'ફક્ત ₹249');
    expect(s.cta, 'હમણાં ઓર્ડર કરો');
    expect(s.shopName, 'Flamy Wood');
    expect(s.photoCount, 2);
    expect(ReelScript.fromRecipe(r.copyWith(usePhoto: false), shopName: 'X', photoCount: 1).photoCount, 0);
    expect(ReelScript.styleOf(PosterTemplate.festival), ReelStyle.festival);
    expect(ReelScript.styleOf(PosterTemplate.reviewUs), ReelStyle.review);
    expect(ReelScript.fromRecipe(PosterRecipe.start(PosterTemplate.reviewUs), shopName: 'X').cta, 'Review us on Google');
  });

  test('four scenes in order', () {
    expect([0.0, 2.0, 2.4, 6.5, 6.7, 8.4, 8.6, 9.9].map(ReelScript.sceneAt), [0, 0, 1, 1, 2, 2, 3, 3]);
  });

  test('motion curves start at 0, end at 1; pop overshoots', () {
    for (final f in [easeOutCubic, easeInCubic, easeInOutCubic, easeOutBack, easeOutElastic]) {
      expect(f(0), closeTo(0, 1e-9));
      expect(f(1), closeTo(1, 1e-9));
    }
    expect(List.generate(20, (i) => easeOutBack(i / 20)).any((v) => v > 1), isTrue);
    expect(seg(1.5, 1, 2), 0.5);
    expect(seg(0, 1, 2), 0);
    expect(seg(3, 1, 2), 1);
    expect(typewriter('નમસ્તે', 0.5).runes.length, 3);
    expect(rnd(3, 1), rnd(3, 1));
    expect(rnd(3, 1), inInclusiveRange(0, 1));
  });
}
