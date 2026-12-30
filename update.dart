/// 국내 주식과 ETF의 하루 종가표를 만들어 public 폴더에 둡니다.
///
/// 공공데이터포털(금융위원회)의 자료를 하루 한 번 받습니다. 인증키는 환경 변수
/// DATA_GO_KR_KEY로만 읽고, 파일이나 화면에 적지 않습니다.
///
/// public/latest.json          가장 새로운 종가표와, 받아 둔 거래일 목록
/// public/days/2026-01-05.json 그날의 종가표
/// closed.json                 자료가 없던 평일(공휴일). 다시 묻지 않으려고 적어 둡니다.
library;

import 'dart:convert';
import 'dart:io';

const source = '금융위원회 주식시세정보, 증권상품시세정보 (공공데이터포털, 공공누리 제1유형)';

const _host = 'https://apis.data.go.kr/1160100';
const _stocks = 'GetStockSecuritiesInfoService_V3/getStockPriceInfo_V3';
const _etfs = 'GetSecuritiesProductInfoService_V3/getETFPriceInfo_V3';
const _rows = 5000;

/// 이보다 적으면 자료가 덜 올라온 것으로 보고 쓰지 않습니다.
const _fewestStocks = 1500, _fewestEtfs = 300;

/// 처음 켤 때 받아 둘 지난 자료. 그 뒤로는 날마다 하나씩 쌓입니다.
///
/// 앱은 금액을 적은 날의 종가와 견주므로, 켜기 얼마 전에 적은 금액까지만 있으면 됩니다.
const _history = Duration(days: 30);

/// 한 번에 이만큼만 받고 저장합니다. 남은 지난날은 다음에 이어서 받습니다.
const _budget = Duration(minutes: 20);

typedef Get = Future<String> Function(Uri url);
typedef Items = Map<String, List<Object>>;

class UpdateException implements Exception {
  const UpdateException(this.message);
  final String message;
  @override
  String toString() => message;
}

Future<void> main(List<String> args) async {
  final key = cleanKey(Platform.environment['DATA_GO_KR_KEY'] ?? '');
  if (key.isEmpty) return _fail('비밀 값 DATA_GO_KR_KEY가 없습니다.');
  // 한국 날짜.
  final now = DateTime.now().toUtc().add(const Duration(hours: 9));
  final today = DateTime.utc(now.year, now.month, now.day);
  final from = args.isEmpty
      ? today.subtract(_history)
      : DateTime.parse('${args.first}T00:00:00Z');
  try {
    await update(
      root: Directory.current,
      key: key,
      today: today,
      from: from,
      get: download,
    );
  } on UpdateException catch (e) {
    _fail(e.message);
  }
}

/// GitHub의 실행 결과 화면에 까닭이 바로 보이게 적고 실패로 끝냅니다.
void _fail(String message) {
  stdout.writeln('::error::$message');
  exitCode = 1;
}

/// 붙여 넣다 섞인 빈칸을 빼고, 글자를 바꿔 적은 키(%2B 등)는 원래대로 돌립니다.
String cleanKey(String text) {
  final key = text.replaceAll(RegExp(r'\s'), '');
  if (!key.contains('%')) return key;
  try {
    return Uri.decodeComponent(key);
  } on ArgumentError {
    return key;
  }
}

String dateKey(DateTime d) => d.toIso8601String().substring(0, 10);

/// 아직 없는 날의 종가표를 새 날부터 받아 두고 latest.json을 고칩니다.
Future<void> update({
  required Directory root,
  required String key,
  required DateTime today,
  required DateTime from,
  required Get get,
  Duration budget = _budget,
}) async {
  final watch = Stopwatch()..start();
  final days = Directory('${root.path}/public/days');
  await days.create(recursive: true);
  final closedFile = File('${root.path}/closed.json');
  final closed = <String>{
    if (await closedFile.exists())
      ...(jsonDecode(await closedFile.readAsString()) as List).cast<String>(),
  };
  final have = <String>{
    await for (final f in days.list())
      if (f.path.endsWith('.json'))
        f.uri.pathSegments.last.replaceAll('.json', ''),
  };

  var added = 0;
  try {
    for (
      var d = today;
      !d.isBefore(from);
      d = d.subtract(const Duration(days: 1))
    ) {
      final name = dateKey(d);
      if (d.weekday > DateTime.friday ||
          have.contains(name) ||
          closed.contains(name)) {
        continue;
      }
      if (added > 0 && watch.elapsed >= budget) {
        stdout.writeln('$name부터 그 앞은 다음에 이어서 받습니다.');
        break;
      }
      final stocks = await _day(_stocks, key, d, get);
      if (stocks.isEmpty) {
        // 최근 며칠은 아직 올라오지 않은 것일 수 있어 다음에 다시 묻습니다.
        if (today.difference(d).inDays > 14) closed.add(name);
        continue;
      }
      final etfs = await _day(_etfs, key, d, get);
      if (stocks.length < _fewestStocks || etfs.length < _fewestEtfs) {
        stdout.writeln('$name: 자료가 덜 올라와 다음에 다시 받습니다.');
        continue;
      }
      await _write(File('${days.path}/$name.json'), {
        'date': name,
        'source': source,
        'items': {...stocks, ...etfs},
      });
      have.add(name);
      added++;
      stdout.writeln('$name: ${stocks.length + etfs.length}개');
    }
  } finally {
    // 도중에 멈춰도 받은 것까지는 남깁니다.
    await _write(closedFile, closed.toList()..sort());
    if (have.isNotEmpty) await _latest(root, have.toList()..sort());
  }

  stdout.writeln('새로 만든 날: $added일, 모두 ${have.length}일');
  if (have.isEmpty) throw const UpdateException('받은 자료가 하나도 없습니다.');
  final last = DateTime.parse('${(have.toList()..sort()).last}T00:00:00Z');
  if (today.difference(last).inDays > 14) {
    // 실패로 끝나야 GitHub가 메일로 알려 줍니다.
    throw UpdateException('${dateKey(last)} 뒤로 새 자료가 없습니다.');
  }
}

Future<void> _latest(Directory root, List<String> days) async {
  final newest = jsonDecode(
    await File('${root.path}/public/days/${days.last}.json').readAsString(),
  ) as Map<String, dynamic>;
  await _write(File('${root.path}/public/latest.json'), {
    ...newest,
    'days': days,
  });
}

Future<void> _write(File file, Object json) async {
  // 쓰다가 멈춰도 반쪽 파일이 남지 않게 다른 이름으로 쓴 뒤 바꿉니다.
  final temp = File('${file.path}.tmp');
  await temp.writeAsString(jsonEncode(json), flush: true);
  await temp.rename(file.path);
}

/// [day]의 자료 전부. 쉬는 날이면 비어 있습니다.
Future<Items> _day(String path, String key, DateTime day, Get get) async {
  final out = <String, List<Object>>{};
  var read = 0;
  for (var page = 1; page <= 20; page++) {
    final url = Uri.parse(
      '$_host/$path?serviceKey=${Uri.encodeQueryComponent(key)}'
      '&resultType=json&numOfRows=$_rows&pageNo=$page'
      '&basDt=${dateKey(day).replaceAll('-', '')}',
    );
    final (total, count, items) = await _page(url, get);
    read += count;
    out.addAll(items);
    if (read >= total) return out;
    if (count == 0) break;
  }
  throw UpdateException('${dateKey(day)} 자료를 끝까지 받지 못했습니다.');
}

Future<(int, int, Items)> _page(Uri url, Get get) async {
  for (var attempt = 1; ; attempt++) {
    try {
      return parse(await get(url));
    } on UpdateException {
      rethrow;
    } catch (e) {
      // 주소에 인증키가 들어 있으므로 오류 내용은 적지 않습니다.
      if (attempt == 4) {
        throw UpdateException('자료를 받지 못했습니다 (${e.runtimeType}).');
      }
      await Future<void>.delayed(Duration(seconds: 3 * attempt));
    }
  }
}

/// 받은 글에서 전체 개수, 이번에 온 개수, 종목코드별 이름과 종가를 읽습니다.
///
/// 키가 잘못된 것처럼 다시 물어도 소용없는 오류만 [UpdateException]으로 알립니다.
(int, int, Items) parse(String body) {
  for (final (code, why) in const [
    ('SERVICE_KEY_IS_NOT_REGISTERED', '등록되지 않은 인증키입니다.'),
    ('SERVICE_ACCESS_DENIED', '두 가지 시세를 모두 활용신청했는지 확인해 주세요.'),
    ('DEADLINE_HAS_EXPIRED', '인증키 사용 기간이 끝났습니다.'),
    ('LIMITED_NUMBER', '오늘 물을 수 있는 횟수를 다 썼습니다.'),
  ]) {
    if (body.contains(code)) throw UpdateException(why);
  }
  final response = (jsonDecode(body) as Map)['response'] as Map;
  if (int.tryParse('${(response['header'] as Map)['resultCode']}') != 0) {
    throw const FormatException('자료 오류');
  }
  final result = response['body'] as Map;
  final items = result['items'];
  final found = items is Map ? items['item'] : null;
  final rows = found is List
      ? found
      : found is Map
      ? [found]
      : const [];
  return (
    int.parse('${result['totalCount']}'),
    rows.length,
    {
      for (final r in rows.cast<Map>())
        if (num.tryParse('${r['clpr']}') case final price? when price > 0)
          '${r['srtnCd']}'.replaceFirst(RegExp(r'^A(?=.{6}$)'), ''): [
            '${r['itmsNm']}'.trim(),
            price.round(),
          ],
    },
  );
}

Future<String> download(Uri url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final response = await (await client.getUrl(url)).close();
    return await utf8
        .decodeStream(response)
        .timeout(const Duration(seconds: 60));
  } finally {
    client.close(force: true);
  }
}
