# 하루 한 번 만드는 국내 종가표

국내 주식과 ETF의 하루 종가를 받아 파일로 공개합니다. 앱은 이 파일을 통째로 내려받아 휴대폰 안에서 계산하므로, 누가 어떤 종목을 가졌는지는 이곳에 오지 않습니다.

- 출처: 금융위원회 [주식시세정보](https://www.data.go.kr/data/15094808/openapi.do), [증권상품시세정보](https://www.data.go.kr/data/15094806/openapi.do) (공공데이터포털, 공공누리 제1유형)
- 종가는 다음 영업일 오후에 올라오며, 투자 권유가 아닙니다.
- `public/latest.json`: 가장 새로운 종가표와 받아 둔 거래일 목록
- `public/days/날짜.json`: 그날의 종가표

## 설치

1. GitHub에서 **공개(Public)** 저장소를 만들고 이 폴더의 내용을 올립니다.
2. Settings → Secrets and variables → Actions → New repository secret. 이름은 `DATA_GO_KR_KEY`, 값은 공공데이터포털의 일반 인증키.
3. Settings → Pages → Source를 **GitHub Actions**로 바꿉니다.
4. Actions → 종가표 만들기 → Run workflow. 처음에는 최근 한 달 치를 받고, 그 뒤로는 날마다 하루치씩 쌓입니다.
5. `https://아이디.github.io/저장소이름/latest.json`이 열리면 끝입니다.

인증키는 비밀 값(Secret)에만 넣습니다. 파일이나 이슈에 적으면 누구나 볼 수 있습니다.

## 관리

- 한국 시간 평일 13:23과 17:23에 저절로 돕니다. GitHub가 바쁘면 늦어질 수 있습니다.
- 실패하면 GitHub가 메일로 알려 줍니다. Actions에서 빨간 줄을 누르면 까닭이 나옵니다.
- 공공데이터포털의 활용 기간이 끝나기 전에 연장해야 합니다.
