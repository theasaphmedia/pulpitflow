import 'package:flutter_test/flutter_test.dart';
import 'package:pulpitflow/data/services/safety_service.dart';

void main() {
  test('reports about one post become one item to review', () {
    final posts = ReportedPost.group([
      {
        'kind': 'message',
        'content_id': 'a',
        'church_id': 'c',
        'reported_name': ' Sam ',
        'excerpt': 'hello',
        'reason': 'scam',
        'note': 'asked for money',
        'created_at': '2026-12-22T10:00:00Z',
      },
      {
        'kind': 'clip',
        'content_id': 'b',
        'church_id': 'c',
        'reported_name': null,
        'reason': 'other',
        'created_at': '2026-12-22T09:00:00Z',
      },
      {
        'kind': 'message',
        'content_id': 'a',
        'church_id': 'c',
        'reported_name': 'Sam',
        'reason': 'abuse',
        'note': '  ',
        'created_at': '2026-12-22T08:00:00Z',
      },
    ]);

    expect(posts, hasLength(2));
    expect(posts.first.count, 2);
    expect(posts.first.authorName, 'Sam');
    expect(posts.first.reasons, {ReportReason.scam, ReportReason.abuse});
    expect(posts.first.notes, ['asked for money']);
    expect(posts.last.kind, ReportKind.clip);
    expect(posts.last.authorName, 'A member');
  });
}
