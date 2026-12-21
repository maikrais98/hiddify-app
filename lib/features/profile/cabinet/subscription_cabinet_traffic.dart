import 'package:hiddify/core/localization/translations.dart';
import 'package:humanizer/humanizer.dart';
import 'package:intl/intl.dart';

String formatCabinetTraffic(int bytes, Translations t, {int? zeroUnitFrom}) {
  final size = bytes.bytes();
  final reference = bytes == 0 ? (zeroUnitFrom ?? 0).bytes() : size;
  final unit = reference.getLargestUnit(permissibleUnits: InformationUnits.iecBytes);
  final units = t.pages.profiles.cabinet.trafficUnits;
  final label = switch (unit) {
    InformationUnit.byte => units.bytes,
    InformationUnit.kibibyte => units.kib,
    InformationUnit.mebibyte => units.mib,
    InformationUnit.gibibyte => units.gib,
    InformationUnit.tebibyte => units.tib,
    InformationUnit.pebibyte => units.pib,
    InformationUnit.exbibyte => units.eib,
    _ => unit.patternSpecifier,
  };
  final locale = Intl.verifiedLocale(t.$meta.locale.languageCode, NumberFormat.localeExists, onFailure: (_) => 'en');
  final value = NumberFormat('0.##', locale).format(size.getUnits(unit).toDouble());
  return '$value $label';
}
