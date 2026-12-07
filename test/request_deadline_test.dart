import 'package:bloodline/blood_requests.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the selected Pakistan day ends at 18:59:59 UTC', () {
    final deadline = pakistanRequestDeadline(DateTime(2026, 12, 6));

    expect(deadline, DateTime.utc(2026, 12, 6, 18, 59, 59));
    expect(
      pakistanRequestDate(deadline),
      DateTime.utc(2026, 12, 6, 23, 59, 59),
    );
  });

  test('the picker uses the next day after midnight in Pakistan', () {
    expect(
      pakistanRequestDate(DateTime.utc(2026, 12, 31, 19)),
      DateTime.utc(2027),
    );
  });
}
