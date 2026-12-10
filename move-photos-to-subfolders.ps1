# ============================================================================
#  จัดรูปเก่าเข้าโฟลเดอร์ย่อย
#
#  ของเดิมเก็บรูปกองรวมกันในโฟลเดอร์ของใบ  <root>\<เลขใบ>\BOX_01.jpg
#  ของใหม่แยกตามสิ่งที่รูปนั้นเป็น
#      <root>\<เลขใบ>\CSCPLATE\BOX_01.jpg       รูปตู้และป้าย CSC
#      <root>\<เลขใบ>\LINE_001\LINE_001_01.jpg  รูปของบรรทัดซ่อมที่ 1
#
#  โค้ดอ่านได้ทั้งสองแบบอยู่แล้ว (PhotoFullPath ถอยไปหาที่เดิมถ้าในโฟลเดอร์ย่อย
#  ไม่มี) สคริปต์นี้จึงไม่จำเป็นต่อการใช้งาน — มีไว้เพื่อให้ของเก่าหน้าตาเหมือน
#  ของใหม่เท่านั้น
#
#  วิธีใช้
#  -------
#     ดูก่อนว่าจะย้ายอะไรบ้าง (ไม่แตะไฟล์จริง)
#        powershell -File move-photos-to-subfolders.ps1
#
#     ย้ายจริง
#        powershell -File move-photos-to-subfolders.ps1 -Apply
#
#  ย้ายด้วย Move-Item ไม่ใช่ copy+delete ถ้าปลายทางมีไฟล์ชื่อเดียวกันอยู่แล้ว
#  จะข้ามไปและรายงาน ไม่เขียนทับ
# ============================================================================

param(
    [string] $Root = '\\krc-nt1\EIR\MnR',
    [switch] $Apply
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path $Root)) {
    Write-Host "เข้าถึงโฟลเดอร์รูปไม่ได้: $Root" -ForegroundColor Red
    exit 1
}

# โฟลเดอร์ย่อยคิดจากชื่อไฟล์ ตรงกับ PhotoSubDir() ใน api_mnr.ashx
function Get-SubDir([string] $name) {
    $n = $name.ToUpperInvariant()
    if ($n.StartsWith('LINE_') -and $n.Length -ge 8) { return $n.Substring(0, 8) }
    return 'CSCPLATE'
}

$moved = 0; $skipped = 0; $already = 0

foreach ($est in Get-ChildItem $Root -Directory) {
    # เอาเฉพาะไฟล์ที่อยู่ชั้นนอกของโฟลเดอร์ใบ ไม่ลงไปในโฟลเดอร์ย่อยที่จัดแล้ว
    $files = Get-ChildItem $est.FullName -File -Filter '*.jpg'
    if (-not $files) { continue }

    Write-Host ""
    Write-Host ("[" + $est.Name + "]") -ForegroundColor Cyan

    foreach ($f in $files) {
        $sub = Get-SubDir $f.Name
        $dstDir = Join-Path $est.FullName $sub
        $dst = Join-Path $dstDir $f.Name

        if (Test-Path $dst) {
            Write-Host ("  ข้าม  " + $f.Name + "  (ปลายทางมีอยู่แล้ว)") -ForegroundColor Yellow
            $skipped++
            continue
        }

        if ($Apply) {
            if (-not (Test-Path $dstDir)) { New-Item -ItemType Directory -Path $dstDir | Out-Null }
            Move-Item -LiteralPath $f.FullName -Destination $dst
            Write-Host ("  ย้าย  " + $f.Name + "  ->  " + $sub + "\")
        }
        else {
            Write-Host ("  จะย้าย " + $f.Name + "  ->  " + $sub + "\")
        }
        $moved++
    }
}

Write-Host ""
if ($Apply) {
    Write-Host ("ย้ายแล้ว $moved ไฟล์  ข้าม $skipped ไฟล์") -ForegroundColor Green
}
else {
    Write-Host ("ทดลองเท่านั้น — จะย้าย $moved ไฟล์  ข้าม $skipped ไฟล์") -ForegroundColor Yellow
    Write-Host 'เติม -Apply ท้ายคำสั่งเพื่อย้ายจริง'
}
