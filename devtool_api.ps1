# เครื่องมือ dev: ยิง HTTP แบบดิบด้วย HttpWebRequest ที่ไม่ throw เมื่อ status ไม่ใช่ 2xx
# ใช้ดู body จริงของคำตอบ 401/403/500 ที่ Invoke-WebRequest ซ่อนไว้
#
#   -UseConfigKey  อ่าน MnRApiKey จาก web.config ของ container เอง ไม่ต้องพิมพ์ key ลงบรรทัดคำสั่ง
#   -Text          ถ้าคำตอบเป็น HTML ให้ถอดแท็กออกเหลือข้อความ (ใช้อ่านหน้า error ของ ASP.NET)
param(
    [Parameter(Mandatory = $true)][string]$Url,
    [string]$ApiKey,
    [switch]$UseConfigKey,
    [switch]$Text,
    [string]$Method = 'GET',
    [string]$Json,
    [int]$Max = 2500
)
$ErrorActionPreference = 'Continue'

if ($UseConfigKey) {
    $cfg = [xml](Get-Content 'C:\inetpub\wwwroot\web.config')
    $node = $cfg.configuration.appSettings.add | Where-Object { $_.key -eq 'MnRApiKey' }
    if (-not $node) { 'ไม่พบ appSettings MnRApiKey ใน web.config'; return }
    $ApiKey = $node.value
}

$req = [System.Net.HttpWebRequest]::Create($Url)
$req.Method = $Method
$req.AllowAutoRedirect = $false
$req.Timeout = 180000
if ($ApiKey) { $req.Headers.Add('X-API-Key', $ApiKey) }
if ($Json) {
    $req.ContentType = 'application/json; charset=utf-8'
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Json)
    $req.ContentLength = $bytes.Length
    $s = $req.GetRequestStream()
    $s.Write($bytes, 0, $bytes.Length)
    $s.Close()
}

try { $resp = $req.GetResponse() } catch [System.Net.WebException] { $resp = $_.Exception.Response }
if (-not $resp) { 'ไม่ได้คำตอบเลย'; return }

"HTTP $([int]$resp.StatusCode) $($resp.StatusDescription)"
"Content-Type: $($resp.ContentType)"
if ($resp.Headers['Location']) { "Location: $($resp.Headers['Location'])" }

$sr = New-Object System.IO.StreamReader($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
$b = $sr.ReadToEnd()
"len=$($b.Length)"

if ($Text) {
    $t = $b
    $t = [regex]::Replace($t, '(?s)<script.*?</script>', '')
    $t = [regex]::Replace($t, '(?s)<style.*?</style>', '')
    $t = [regex]::Replace($t, '<br\s*/?>', "`n")
    $t = [regex]::Replace($t, '</(p|div|tr|td|h1|h2|h3|li|b|pre|table)>', "`n")
    $t = [regex]::Replace($t, '<[^>]+>', '')
    $t = $t.Replace('&lt;', '<').Replace('&gt;', '>').Replace('&amp;', '&').Replace('&nbsp;', ' ').Replace('&quot;', '"')
    ($t -split "`n" | Where-Object { $_.Trim() -ne '' } | Select-Object -First 45) -join "`n"
} else {
    $b.Substring(0, [Math]::Min($Max, $b.Length))
}
