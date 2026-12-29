import 'package:flutter_test/flutter_test.dart';
import 'package:pulpitflow/data/models/church_model.dart';
import 'package:pulpitflow/data/models/verification_model.dart';

const _church = Church(
  id: 'c',
  name: 'Grace Chapel',
  joinCode: 'ABC234',
  city: 'Lagos',
  createdBy: 'u',
  verified: true,
);

void main() {
  test('a new name or place needs a new check; tidying does not', () {
    bool changed(Church c) => changesIdentity(_church, c);
    expect(changed(_church.copyWith(name: 'Winners Chapel')), isTrue);
    expect(changed(_church.copyWith(city: 'Abuja')), isTrue);
    expect(changed(_church.copyWith(country: 'Nigeria')), isTrue);
    expect(changed(_church.copyWith(name: ' GRACE  chapel')), isFalse);
    // The edit form sends an empty country where none was stored.
    expect(changed(_church.copyWith(country: '')), isFalse);
    expect(changed(_church.copyWith(about: 'New words')), isFalse);
  });

  test('a church is verified only when the database says when', () {
    Map<String, dynamic> row(String? at) => {
      'id': 'c',
      'name': 'Grace Chapel',
      'join_code': 'ABC234',
      'created_by': 'u',
      'verified_at': at,
    };
    expect(Church.fromSupabase(row(null)).verified, isFalse);
    expect(Church.fromSupabase(row('2026-12-29T10:00:00Z')).verified, isTrue);
  });

  test('a tick in a name is refused', () {
    expect(nameHasTick('Grace Chapel ✅'), isTrue);
    expect(nameHasTick('Grace ✓ Chapel'), isTrue);
    expect(nameHasTick('Église Évangélique d’Abidjan'), isFalse);
  });

  test('web addresses are tidied, and anything else is refused', () {
    expect(tidyLink('gracechapel.org'), 'https://gracechapel.org');
    expect(tidyLink(' http://a.org/x '), 'http://a.org/x');
    for (final bad in [
      '',
      'our website',
      'grace',
      'javascript:alert(1)',
      'ftp://a.org',
      'https://real-church.org@other.site',
    ]) {
      expect(tidyLink(bad), isNull, reason: bad);
    }
  });

  test('an unknown status reads as not asked yet', () {
    expect(VerificationStatus.parse('soon'), VerificationStatus.none);
    expect(VerificationStatus.parse('changed'), VerificationStatus.changed);
  });

  test('the review list splits waiting from verified', () {
    ChurchReview read(String? at) => ChurchReview.fromSupabase({
      'church_id': 'c',
      'name': 'Grace',
      'city': 'Lagos',
      'country': null,
      'created_at': '2026-12-01T10:00:00Z',
      'verified_at': at,
      'version': 3,
    });
    expect(read(null).waiting, isTrue);
    expect(read(null).place, 'Lagos');
    expect(read(null).version, 3);
    expect(read('2026-12-29T10:00:00Z').waiting, isFalse);
  });
}
