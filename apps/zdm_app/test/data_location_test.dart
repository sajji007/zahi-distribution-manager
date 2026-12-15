import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zdm_app/data_location.dart';

void main() {
  test('data goes on the install drive, except C:', () {
    expect(DataLocation.driveFolder(r'D:\Program Files\Zahi Tech\Zahi Distribution Manager\zdm_app.exe'), r'D:\ZDM Data');
    expect(DataLocation.driveFolder(r'e:\ZDM\zdm_app.exe'), r'E:\ZDM Data');
    expect(DataLocation.driveFolder(r'C:\Program Files\Zahi Tech\zdm_app.exe'), isNull);
    expect(DataLocation.driveFolder('/usr/bin/zdm'), isNull);
  });

  test('an existing company is copied once to the new place', () async {
    final root = Directory.systemTemp.createTempSync('zdmloc');
    final from = Directory('${root.path}/old')..createSync();
    final to = Directory('${root.path}/new')..createSync();
    File('${from.path}/zdm_company.db').writeAsStringSync('old company');
    File('${from.path}/cloud.json').writeAsStringSync('{}');
    expect(await DataLocation.copyCompanyIfNew(from: from.path, to: to.path), isTrue);
    expect(File('${to.path}/zdm_company.db').readAsStringSync(), 'old company');
    expect(File('${from.path}/zdm_company.db').existsSync(), isTrue);
    File('${to.path}/zdm_company.db').writeAsStringSync('new company');
    expect(await DataLocation.copyCompanyIfNew(from: from.path, to: to.path), isFalse);
    expect(File('${to.path}/zdm_company.db').readAsStringSync(), 'new company');
    root.deleteSync(recursive: true);
  });
}
