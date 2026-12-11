import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/allocation_provider.dart';

import '../widget/support/qa_harness.dart';

void main() {
  test('coming pays follow a change of split waiting for payday', () {
    final now = qaSplitJson();
    expect(SplitSummary.fromJson(now).comingShare('savings'), 25000);

    final plan = Map<String, dynamic>.from(now['plan'] as Map);
    final changed = SplitSummary.fromJson({
      ...now,
      'pending': {
        ...plan,
        'buckets': [
          for (final raw in plan['buckets'] as List)
            {
              ...raw as Map,
              'percent': raw['key'] == 'savings'
                  ? 30
                  : raw['key'] == 'wants'
                  ? 5
                  : raw['percent'],
            },
        ],
      },
    });

    // What is in the part today does not move; only the coming pays do.
    expect(changed.part('savings')!.amount, 25000);
    expect(changed.comingShare('savings'), 30000);
    expect(changed.comingShare('wants'), 5000);
    expect(changed.comingShare('gone'), 0);
  });
}
