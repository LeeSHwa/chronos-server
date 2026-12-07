# 어드민 API 응답 시간을 잰다. (인덱스 전후 비교용)
#
# 엔드포인트마다 한 번 먼저 불러 캐시를 데운 뒤 -Runs 번 재서 최소 / 중간값 / 최대를 ms로 보여준다.
# 시간은 curl.exe 가 잰 요청 전체 시간(연결 ~ 응답 끝)이다. DB 시간 + 서버 처리 + JSON 직렬화가 다 들어간다.
#
# 실행 (저장소 루트에서, 테스트 스택이 떠 있는 상태로):
#   powershell -ExecutionPolicy Bypass -File loadtest/measure-api.ps1
#   powershell -ExecutionPolicy Bypass -File loadtest/measure-api.ps1 -Runs 10
#
# 주의: /stats/overview 와 /stats/floors 의 "오늘"은 실행하는 날이다(쿼리 파라미터로 못 바꿈).
#       실험 데이터는 덤프를 뜬 날에 멈춰 있으니, 전후 비교는 같은 날 안에서 한다.

param(
    [string]$BaseUrl = "http://localhost:8080",
    [int]$Runs = 5
)

$ErrorActionPreference = "Stop"

function Measure-Endpoint([string]$path) {
    $url = "$BaseUrl$path"
    # 첫 호출은 캐시 데우기. 기록하지 않는다.
    & curl.exe -s -o NUL $url | Out-Null
    $times = @()
    for ($i = 0; $i -lt $Runs; $i++) {
        $out = & curl.exe -s -o NUL -w "%{http_code} %{time_total}" $url
        $code, $sec = $out -split " "
        if ($code -ne "200") { throw "$path 응답 코드 $code" }
        $times += [double]::Parse($sec, [Globalization.CultureInfo]::InvariantCulture) * 1000
    }
    $sorted = $times | Sort-Object
    [pscustomobject]@{
        endpoint  = $path
        min_ms    = [math]::Round($sorted[0])
        median_ms = [math]::Round($sorted[[math]::Floor($sorted.Count / 2)])
        max_ms    = [math]::Round($sorted[-1])
    }
}

# 유저 화면에 쓸 유저: 최근 접속 유저 첫 번째
$overview = Invoke-RestMethod "$BaseUrl/api/admin/stats/overview"
$uid = $overview.recentUsers[0].userId
$prefix = $uid.Substring(0, 4)

Write-Host "유저: $uid / 검색어: $prefix / 반복: $Runs"

@(
    "/api/admin/server/status",
    "/api/admin/stats/overview",
    "/api/admin/stats/floors",
    "/api/admin/users/search?q=$prefix",
    "/api/admin/users/$uid",
    "/api/admin/users/$uid/events"
) | ForEach-Object { Measure-Endpoint $_ } | Format-Table -AutoSize
