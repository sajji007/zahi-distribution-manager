import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';
void main(){ test('sqlite', (){ final db=sqlite3.openInMemory(); final r=db.select('select sqlite_version() v'); print(r.first['v']); db.close();});}
