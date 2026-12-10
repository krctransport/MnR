# ============================================================================
#  ติดตั้งใบรับรองของเว็บ dev ให้เครื่องนี้เชื่อถือ
#
#  ทำไมต้องทำ
#  ----------
#  Chrome ปิดกั้นกล้องและไมโครโฟนบนหน้าเว็บที่ใบรับรองมีปัญหา "แม้ผู้ใช้จะกด
#  ขั้นสูง → ไปต่อ แล้วก็ตาม"  หน้าจะเปิดได้ก็จริง แต่ navigator.mediaDevices
#  จะเรียกใช้ไม่ได้ กล้องในหน้าคีย์ EOR จึงไม่ขึ้น โดยไม่มี error ให้เห็นชัด ๆ
#
#  พอเครื่องเชื่อถือใบรับรองใบนี้แล้ว แถบที่อยู่จะขึ้นเป็นแม่กุญแจปกติ
#  และกล้องจะใช้งานได้
#
#  วิธีรัน  (ต้องเป็น Administrator)
#  --------------------------------
#    1. กด Start พิมพ์ว่า  powershell
#    2. คลิกขวาที่ Windows PowerShell -> Run as administrator
#    3. วางคำสั่งนี้แล้วกด Enter
#
#       powershell -ExecutionPolicy Bypass -File "d:\KRC\krcms-web-asp\Dev\MnR\trust-dev-cert.ps1"
#
#  ถอนออกภายหลัง
#  -------------
#  เปิด certlm.msc -> Trusted Root Certification Authorities -> Certificates
#  หาใบที่ชื่อ "KRCMS dev HTTPS" แล้วลบทิ้ง
#
#  หมายเหตุ: ใบนี้เป็นใบรับรองของ "เซิร์ฟเวอร์ตัวเดียว" ไม่ใช่ใบ CA ที่ออก
#  ใบรับรองให้เว็บอื่นได้ การเชื่อถือจึงมีผลกับเว็บ dev ตัวนี้เท่านั้น
#
#  ต้องรันใหม่ทุกครั้งที่สร้างคอนเทนเนอร์ใหม่ เพราะใบรับรองถูกสร้างใหม่ทุกครั้ง
#  ที่คอนเทนเนอร์สตาร์ท (private key ไม่ถูกเก็บลง image โดยตั้งใจ)
# ============================================================================

$ErrorActionPreference = 'Stop'

$cer = Join-Path $PSScriptRoot 'krcms-dev-cert.cer'
if (-not (Test-Path $cer)) {
    Write-Host "ไม่พบไฟล์ใบรับรอง: $cer" -ForegroundColor Red
    Write-Host 'คอนเทนเนอร์สร้างไฟล์นี้ตอนสตาร์ท — สั่ง docker compose up -d ก่อน'
    exit 1
}

# ต้องเป็น Administrator ไม่งั้นเขียน LocalMachine store ไม่ได้
$me = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'ต้องรันด้วยสิทธิ์ Administrator' -ForegroundColor Red
    Write-Host 'คลิกขวาที่ Windows PowerShell -> Run as administrator แล้วรันคำสั่งนี้อีกครั้ง'
    exit 1
}

$cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 $cer
Write-Host ("ใบรับรอง : " + $cert.Subject)
Write-Host ("หมดอายุ  : " + $cert.NotAfter)
$san = $cert.Extensions | Where-Object { $_.Oid.Value -eq '2.5.29.17' }
if ($san) { Write-Host ("ครอบคลุม : " + $san.Format($false)) }

# ลบใบเก่าของเราออกก่อน ไม่ให้สะสมทุกครั้งที่สร้างคอนเทนเนอร์ใหม่
Get-ChildItem Cert:\LocalMachine\Root |
    Where-Object { $_.FriendlyName -eq 'KRCMS dev HTTPS' } |
    ForEach-Object {
        Write-Host ("ลบใบเก่า : " + $_.Thumbprint)
        Remove-Item ("Cert:\LocalMachine\Root\" + $_.Thumbprint) -Force
    }

$store = New-Object System.Security.Cryptography.X509Certificates.X509Store 'Root', 'LocalMachine'
$store.Open('ReadWrite')
$cert.FriendlyName = 'KRCMS dev HTTPS'
$store.Add($cert)
$store.Close()

Write-Host ''
Write-Host 'ติดตั้งเรียบร้อย' -ForegroundColor Green
Write-Host 'ปิดแท็บ Chrome ของเว็บนี้ให้หมดแล้วเปิดใหม่ที่'
Write-Host '    https://192.168.4.190:8443/Dev/MnR/MnR_Entry.aspx' -ForegroundColor Cyan
Write-Host 'ควรขึ้นแม่กุญแจปกติ ไม่มีคำเตือน และกล้องจะใช้งานได้'
