import 'package:flutter_test/flutter_test.dart';
import 'package:libreglide/core/contact.dart';

void main() {
  Contact c(String name) => Contact(id: 1, lookupKey: 'k', name: name);

  test('titles are skipped in the short name and the initials', () {
    expect(c('Dott. Mario Rossi').shortName, 'Mario');
    expect(c('Dott. Mario Rossi').initials, 'MR');
    expect(c('Dott Mancini').shortName, 'Mancini');
    expect(c('Dott.ssa Giulia Bianchi').shortName, 'Giulia');
    expect(c('Avv. Ing. Luca Verdi').initials, 'LV');
    expect(c('Dr. Who').shortName, 'Who');
  });

  test('ordinary names are unchanged', () {
    expect(c('Marco Lunardi').shortName, 'Marco');
    expect(c('Marco Lunardi').initials, 'ML');
    expect(c('Francesca').initials, 'F');
    // "Don" is a name too.
    expect(c('Don Draper').shortName, 'Don');
  });

  test('a name made only of a title stays as it is', () {
    expect(c('Dott.').shortName, 'Dott.');
    expect(c('Dott.').initials, 'D');
    expect(c('  Prof  ').shortName, 'Prof');
  });
}
