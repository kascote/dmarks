import 'package:dmarks/src/db/database.dart';
import 'package:dmarks/src/server/upgrade.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  test('a database migrated past what the server knows stops it, with a 503', () async {
    final db = openMemoryDatabase();
    addTearDown(db.close);
    var stopped = 0;
    final handler = const Pipeline()
        .addMiddleware(stopOnNewerSchema(db, onNewer: () => stopped++))
        .addHandler((_) => Response.ok('fine'));
    Future<int> get(String path) async =>
        (await handler(Request('GET', Uri.parse('http://localhost$path')))).statusCode;

    expect(await get('/api/stats'), 200);
    db.userVersion += 1;
    expect(await get('/'), 200, reason: 'pages do not check');
    expect(stopped, 0);
    expect(await get('/api/stats'), 503);
    expect(stopped, 1);
  });
}
