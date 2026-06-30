class ConditionStatus {
  const ConditionStatus({
    required this.passed,
    required this.hasConfiguredConditions,
    this.xPassed,
    this.yPassed,
    this.zPassed,
    this.lightPassed,
    this.xInvalid = false,
    this.yInvalid = false,
    this.zInvalid = false,
    this.lightInvalid = false,
  });

  final bool passed;
  final bool hasConfiguredConditions;
  final bool? xPassed;
  final bool? yPassed;
  final bool? zPassed;
  final bool? lightPassed;
  final bool xInvalid;
  final bool yInvalid;
  final bool zInvalid;
  final bool lightInvalid;
}

enum CompareMode {
  /// 原始传感器值，阈值可正可负，如 >9、<-0.5
  raw,

  /// 仅当读数为正时判定，如 正值>9
  positive,

  /// 仅当读数为负时判定，如 负值<-9
  negative,

  /// 取绝对值后判定，如 绝对值<0.5、abs<10
  absolute,
}

class ParsedCondition {
  const ParsedCondition({
    required this.operatorPart,
    this.mode = CompareMode.raw,
  });

  final String operatorPart;
  final CompareMode mode;

  bool get useAbsolute => mode == CompareMode.absolute;
}

String normalizeCondition(String condition) {
  var text = condition.trim();
  if (text.isEmpty) return text;

  text = text.replaceAll('\uFEFF', '');
  text = text.replaceFirst(RegExp(r'^[xyzXYZ]\s*'), '');

  const replacements = {
    '＜': '<',
    '＞': '>',
    '＝': '=',
    '≤': '<=',
    '≥': '>=',
    '≦': '<=',
    '≧': '>=',
    '‹': '<',
    '›': '>',
    '〈': '<',
    '〉': '>',
    '−': '-',
    '－': '-',
  };
  for (final entry in replacements.entries) {
    text = text.replaceAll(entry.key, entry.value);
  }
  return text.trim();
}

ParsedCondition splitConditionModifiers(String normalized) {
  var text = normalized;
  if (text.isEmpty) {
    return const ParsedCondition(operatorPart: '');
  }

  final pipeAxis = RegExp(r'^\|\s*[xyzXYZ]?\s*\|\s*(.+)$', caseSensitive: false);
  final pipeAxisMatch = pipeAxis.firstMatch(text);
  if (pipeAxisMatch != null) {
    return ParsedCondition(
      operatorPart: pipeAxisMatch.group(1)!.trim(),
      mode: CompareMode.absolute,
    );
  }

  final absPrefix = RegExp(r'^abs\s*(?:\([xyzXYZ]\))?\s*(.+)$', caseSensitive: false);
  final absMatch = absPrefix.firstMatch(text);
  if (absMatch != null) {
    return ParsedCondition(
      operatorPart: absMatch.group(1)!.trim(),
      mode: CompareMode.absolute,
    );
  }

  final absChinese = RegExp(r'^绝对值\s*(.+)$');
  final absChineseMatch = absChinese.firstMatch(text);
  if (absChineseMatch != null) {
    return ParsedCondition(
      operatorPart: absChineseMatch.group(1)!.trim(),
      mode: CompareMode.absolute,
    );
  }

  if (text.startsWith('|')) {
    return ParsedCondition(
      operatorPart: text.substring(1).trim(),
      mode: CompareMode.absolute,
    );
  }

  final positivePrefix = RegExp(r'^(?:正值|正)\s*(.+)$');
  final positiveMatch = positivePrefix.firstMatch(text);
  if (positiveMatch != null) {
    return ParsedCondition(
      operatorPart: positiveMatch.group(1)!.trim(),
      mode: CompareMode.positive,
    );
  }

  final positiveSign = RegExp(r'^\+\s*(.+)$');
  final positiveSignMatch = positiveSign.firstMatch(text);
  if (positiveSignMatch != null) {
    return ParsedCondition(
      operatorPart: positiveSignMatch.group(1)!.trim(),
      mode: CompareMode.positive,
    );
  }

  final negativePrefix = RegExp(r'^(?:负值|负)\s*(.+)$');
  final negativeMatch = negativePrefix.firstMatch(text);
  if (negativeMatch != null) {
    return ParsedCondition(
      operatorPart: negativeMatch.group(1)!.trim(),
      mode: CompareMode.negative,
    );
  }

  return ParsedCondition(operatorPart: text);
}

bool isOperatorPartParseable(String operatorPart) {
  if (operatorPart.isEmpty) return true;

  const operators = ['>=', '<=', '>', '<', '='];
  for (final op in operators) {
    if (operatorPart.startsWith(op)) {
      return double.tryParse(operatorPart.substring(op.length).trim()) != null;
    }
  }
  return double.tryParse(operatorPart) != null;
}

bool isParseableCondition(String condition) {
  final normalized = normalizeCondition(condition);
  if (normalized.isEmpty) return true;
  final parsed = splitConditionModifiers(normalized);
  return isOperatorPartParseable(parsed.operatorPart);
}

double? resolveCompareValue(double value, CompareMode mode) {
  return switch (mode) {
    CompareMode.raw => value,
    CompareMode.positive => value > 0 ? value : null,
    CompareMode.negative => value < 0 ? value : null,
    CompareMode.absolute => value.abs(),
  };
}

bool isAccelReadingValid(bool available, double value) {
  return available && value != -1;
}

bool evaluateOperatorPart(String operatorPart, double value) {
  if (operatorPart.isEmpty) return true;

  const operators = ['>=', '<=', '>', '<', '='];
  for (final op in operators) {
    if (operatorPart.startsWith(op)) {
      final threshold = double.tryParse(operatorPart.substring(op.length).trim());
      if (threshold == null) return false;
      return switch (op) {
        '>' => value > threshold,
        '>=' => value >= threshold,
        '<' => value < threshold,
        '<=' => value <= threshold,
        '=' => (value - threshold).abs() < 0.01,
        _ => false,
      };
    }
  }

  final threshold = double.tryParse(operatorPart);
  if (threshold != null) {
    return (value - threshold).abs() < 0.01;
  }
  return false;
}

bool evaluateCondition(String condition, double value) {
  final normalized = normalizeCondition(condition);
  if (normalized.isEmpty) return true;

  final parsed = splitConditionModifiers(normalized);
  if (!isOperatorPartParseable(parsed.operatorPart)) return false;

  final compareValue = resolveCompareValue(value, parsed.mode);
  if (compareValue == null) return false;
  return evaluateOperatorPart(parsed.operatorPart, compareValue);
}

ConditionStatus evaluateAllConditionsDetailed({
  required String xCondition,
  required String yCondition,
  required String zCondition,
  required String lightCondition,
  required double x,
  required double y,
  required double z,
  required double lux,
  required bool accelerometerAvailable,
}) {
  bool? xPassed;
  bool? yPassed;
  bool? zPassed;
  bool? lightPassed;
  var xInvalid = false;
  var yInvalid = false;
  var zInvalid = false;
  var lightInvalid = false;

  if (xCondition.isNotEmpty) {
    if (!isParseableCondition(xCondition)) {
      xInvalid = true;
      xPassed = false;
    } else {
      xPassed = isAccelReadingValid(accelerometerAvailable, x) && evaluateCondition(xCondition, x);
    }
  }
  if (yCondition.isNotEmpty) {
    if (!isParseableCondition(yCondition)) {
      yInvalid = true;
      yPassed = false;
    } else {
      yPassed = isAccelReadingValid(accelerometerAvailable, y) && evaluateCondition(yCondition, y);
    }
  }
  if (zCondition.isNotEmpty) {
    if (!isParseableCondition(zCondition)) {
      zInvalid = true;
      zPassed = false;
    } else {
      zPassed = isAccelReadingValid(accelerometerAvailable, z) && evaluateCondition(zCondition, z);
    }
  }
  if (lightCondition.isNotEmpty) {
    if (!isParseableCondition(lightCondition)) {
      lightInvalid = true;
      lightPassed = false;
    } else {
      lightPassed = lux >= 0 && evaluateCondition(lightCondition, lux);
    }
  }

  final passed = (xPassed ?? true) &&
      (yPassed ?? true) &&
      (zPassed ?? true) &&
      (lightPassed ?? true);
  final hasConfiguredConditions = xCondition.isNotEmpty ||
      yCondition.isNotEmpty ||
      zCondition.isNotEmpty ||
      lightCondition.isNotEmpty;

  return ConditionStatus(
    passed: passed,
    hasConfiguredConditions: hasConfiguredConditions,
    xPassed: xPassed,
    yPassed: yPassed,
    zPassed: zPassed,
    lightPassed: lightPassed,
    xInvalid: xInvalid,
    yInvalid: yInvalid,
    zInvalid: zInvalid,
    lightInvalid: lightInvalid,
  );
}

bool evaluateAllConditions({
  required String xCondition,
  required String yCondition,
  required String zCondition,
  required String lightCondition,
  required double x,
  required double y,
  required double z,
  required double lux,
  bool accelerometerAvailable = true,
}) {
  return evaluateAllConditionsDetailed(
    xCondition: xCondition,
    yCondition: yCondition,
    zCondition: zCondition,
    lightCondition: lightCondition,
    x: x,
    y: y,
    z: z,
    lux: lux,
    accelerometerAvailable: accelerometerAvailable,
  ).passed;
}

String _modeLabel(CompareMode mode) {
  return switch (mode) {
    CompareMode.raw => '',
    CompareMode.positive => '正值',
    CompareMode.negative => '负值',
    CompareMode.absolute => '绝对值',
  };
}

String formatConditionForDisplay(String condition) {
  final normalized = normalizeCondition(condition);
  if (normalized.isEmpty) return normalized;

  final parsed = splitConditionModifiers(normalized);
  if (parsed.mode == CompareMode.raw) return normalized;

  final label = _modeLabel(parsed.mode);
  if (parsed.operatorPart.isEmpty) return label;

  return '$label${parsed.operatorPart}';
}
