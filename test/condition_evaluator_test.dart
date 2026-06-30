import 'package:flutter_test/flutter_test.dart';
import 'package:photosensitive_test/utils/condition_evaluator.dart';

void main() {
  group('evaluateCondition', () {
    test('raw positive and negative thresholds', () {
      expect(evaluateCondition('>9', 10), isTrue);
      expect(evaluateCondition('<-0.5', -0.6), isTrue);
      expect(evaluateCondition('<-0.5', 0.5), isFalse);
    });

    test('absolute value', () {
      expect(evaluateCondition('abs<0.5', -0.3), isTrue);
      expect(evaluateCondition('绝对值<0.5', 0.4), isTrue);
      expect(evaluateCondition('|<10', -8), isTrue);
    });

    test('positive value mode', () {
      expect(evaluateCondition('正值>8', 9), isTrue);
      expect(evaluateCondition('正值>8', -9), isFalse);
      expect(evaluateCondition('+>8', 9), isTrue);
      expect(evaluateCondition('正>8', 9), isTrue);
    });

    test('negative value mode', () {
      expect(evaluateCondition('负值<-8', -9), isTrue);
      expect(evaluateCondition('负值<-8', 9), isFalse);
      expect(evaluateCondition('负<-8', -9), isTrue);
    });

    test('parseable and display', () {
      expect(isParseableCondition('正值>9'), isTrue);
      expect(isParseableCondition('负值<-8'), isTrue);
      expect(formatConditionForDisplay('正值>8'), '正值>8');
      expect(formatConditionForDisplay('abs<10'), '绝对值<10');
    });
  });
}
