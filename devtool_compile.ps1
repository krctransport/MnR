# สคริปต์ชั่วคราว: คอมไพล์ไฟล์ VB ของโฟลเดอร์นี้ด้วย vbc ตรง ๆ เพื่อดู error ให้ครบ
# (ASP.NET ไม่ log parse error ของโค้ดใน .ashx ให้เห็น จึงต้องคอมไพล์มือ)
# ลบทิ้งได้หลังทดสอบเสร็จ
$ErrorActionPreference = 'Continue'
$src = 'C:\inetpub\wwwroot\Dev\MnR'
$work = 'C:\Windows\Temp\mnrvbc'
Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $work | Out-Null

Copy-Item "$src\MnRCore.vb" $work

# ดึงโค้ดใน .ashx ออกมา โดยตัดบรรทัด directive <%@ ... %> ทิ้ง
$lines = Get-Content "$src\api_mnr.ashx"
$keep = $lines | Where-Object { $_ -notmatch '^\s*<%@' }
$keep | Out-File "$work\api_mnr_body.vb" -Encoding utf8

$vbc = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\vbc.exe'
$refDir = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319'
$gac = 'C:\Windows\Microsoft.NET\assembly\GAC_MSIL'

$refs = @(
    "$refDir\System.dll",
    "$refDir\System.Core.dll",
    "$refDir\System.Data.dll",
    "$refDir\System.Xml.dll",
    "$refDir\System.Configuration.dll",
    "$refDir\System.Web.dll"
)
# System.Web.Extensions (JavaScriptSerializer) อยู่ใน GAC ต้องหาเวอร์ชันจริง
# System.Web.Extensions (JavaScriptSerializer) ถูกอ้างถึงอยู่แล้วใน vbc.rsp ของ framework
# ถ้าใส่ /reference ซ้ำจะได้ BC2000 จึงไม่ต้องใส่
$refs = $refs | Select-Object -Unique

$args = @('/nologo', '/target:library', "/out:$work\out.dll", '/imports:Microsoft.VisualBasic,System')
foreach ($r in $refs) { $args += "/reference:$r" }
$args += "$work\MnRCore.vb"
$args += "$work\api_mnr_body.vb"

& $vbc $args 2>&1 | ForEach-Object { $_ }
"exit=$LASTEXITCODE"
