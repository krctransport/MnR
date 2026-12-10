<%@ WebHandler Language="VB" Class="api_mnr" %>
<%@ Assembly Src="MnRCore.vb" %>

' ============================================================================
'  api_mnr.ashx — API เดียวของระบบ M&R (EOR)
'  หน้าเว็บในโฟลเดอร์นี้เรียกตัวนี้ทั้งหมด และระบบภายนอก (n8n / มือถือ) ก็เรียกตัวเดียวกัน
'
'  วิธีเรียก
'    GET|POST  api_mnr.ashx?op=<ชื่องาน>
'    ตอบกลับเป็น JSON  { success, message, data }  เสมอ แม้ตอน error
'
'  การยืนยันตัวตน — ผ่านได้ 2 ทาง
'    1) มี Session("Username")  → คนที่ login หน้าเว็บอยู่แล้ว (หน้าในโฟลเดอร์นี้ใช้ทางนี้)
'    2) ส่ง header  X-API-Key   → ผู้เรียกภายนอก
'         key กลาง: web.config appSettings "MnRApiKey"            ได้สิทธิ์ ADMIN
'         key รายผู้เรียก: Report.dbo.MnR_ApiKey                   สิทธิ์ตาม Scope
'    สิทธิ์:  READ อ่าน  /  WRITE คีย์-แก้EOR  /  ADMIN สร้างไฟล์ EDI + แก้ config
'
'  รายการ op
'    ---- อ่าน (READ) ----
'    ping              ตรวจว่า API ตอบ + layout EDI โหลดได้
'    codes             รหัส CEDEX ทั้งหมดสำหรับเติม dropdown  (&op_code=ONE)
'    config            ค่าตั้ง EDI ของสายเรือ                 (&operator=ONE)
'    operators         สายเรือที่มี config
'    layout            โครงสร้างฟิลด์ EDI                      (&rec=WESTIM)
'    lookup            ค้นตู้/ใบ Gate-In เพื่อเติมหัวใบให้อัตโนมัติ (&container=ABCU1234567)
'    estimate.list     ค้น EOR    (&q= &status= &operator= &from= &to= &top=)
'    estimate.get      EOR 1 ใบ พร้อมบรรทัด (&no=)
'    estimate.validate ตรวจ EORก่อนส่ง (&no=)
'    monitor           ตัวเลขสรุป + รายการล่าสุด สำหรับหน้า monitor (&from= &to=)
'    batches           ไฟล์ EDI ที่สร้างไว้ (&top=)
'    batch.get         รายละเอียด batch + ใบที่อยู่ในไฟล์ (&batch=)
'    logs              log ล่าสุด (&top= &level=)
'    ---- เขียน (WRITE) ----
'    estimate.save     บันทึก EOR (POST JSON)
'    estimate.delete   ลบEOR ที่ยังไม่ส่ง EDI (&no=)
'    estimate.approve  อนุมัติ EOR (&no=)
'    ---- ผู้ดูแล (ADMIN) ----
'    config.save       บันทึกค่าตั้ง EDI (POST JSON)
'    edi.preview       ประกอบไฟล์ EDI ให้ดู ไม่เขียนดิสก์ ไม่แตะสถานะ
'    edi.build         สร้างไฟล์ EDI จริง เขียนดิสก์ + อัปเดตสถานะ
'    edi.test          สร้างไฟล์ทดสอบจากข้อมูลสมมติ ไม่แตะฐานข้อมูล EOR
' ============================================================================
Imports System
Imports System.Collections.Generic
Imports System.Data
Imports System.Globalization
Imports System.IO
Imports System.Text
Imports System.Web
Imports System.Web.SessionState
Imports System.Web.Script.Serialization
Imports System.Drawing.Imaging
Imports System.Drawing.Drawing2D
Imports Rx = System.Text.RegularExpressions

Public Class api_mnr : Implements IHttpHandler, IRequiresSessionState

    Private _ctx As HttpContext
    Private _user As String = ""
    Private _scope As String = ""
    Private _src As String = "API"

    ' ------------------------------------------------------------------------
    '  ผู้รับเหมา (sub) ที่ผู้ใช้คนนี้สังกัด
    '
    '  _subCode  มาจาก Session("Code_Sub") = คอลัมน์ Login.SubCode
    '            เป็น "ตัวตน" ว่าเป็นคนของผู้รับเหมารายไหน
    '  _isKrc    จริงเมื่อ _subCode = "KRC" → เห็นใบของทุกผู้รับเหมา
    '
    '  ⚠ อย่าสับสนกับ Session("SubCode") ซึ่งเป็นแค่ธง "SUB"/"KRC" ที่ LoginSub
    '    ตั้งจาก Department — พนักงาน KRC ทุกแผนกจะได้ธง "KRC" หมด ซึ่งกว้าง
    '    เกินไปสำหรับการแบ่งสิทธิ์ดูข้อมูล
    '
    '  ผู้เรียกผ่าน X-API-Key ไม่มี session จึงไม่มีสังกัด = ถือเป็น KRC
    '  (กุญแจ API ออกให้ระบบภายในเท่านั้น)
    ' ------------------------------------------------------------------------
    Private _subCode As String = ""
    Private _isKrc As Boolean = False

    ' ------------------------------------------------------------------
    '  หัวหน้างาน — คนที่อนุมัติให้ผู้รับเหมาลงมือซ่อมได้
    '  มาจากคอลัมน์ Login.supervisor ซึ่งระบบเดิมตั้งไว้แล้ว
    '  ค่าในฐานข้อมูลจริง: N 800 คน · Y 46 คน · F 10 คน · A 2 คน
    '  นับ Y และ A เป็นหัวหน้า ส่วน N/F ไม่ใช่
    '  และต้องเป็นคนของ KRC ด้วย — ผู้รับเหมาอนุมัติงานตัวเองไม่ได้
    ' ------------------------------------------------------------------
    Private _isSup As Boolean = False

    Public Sub ProcessRequest(ctx As HttpContext) Implements IHttpHandler.ProcessRequest
        _ctx = ctx
        ctx.Response.ContentType = "application/json; charset=utf-8"
        ctx.Response.ContentEncoding = Encoding.UTF8
        ctx.Response.Cache.SetCacheability(HttpCacheability.NoCache)

        ' web.config ตั้ง authentication mode="Forms" ไว้ ถ้าเราตอบ 401 เฉย ๆ
        ' FormsAuthenticationModule จะเปลี่ยนคำตอบเป็นหน้า login ทั้งหน้า
        ' ผู้เรียกจึงได้ HTML กลับไปแทน JSON บรรทัดนี้สั่งไม่ให้มันแทรก
        ctx.Response.SuppressFormsAuthenticationRedirect = True
        ' และสั่งไม่ให้ IIS เอาหน้า error ของตัวเองมาทับ body ที่เราเขียน
        ' ไม่ใส่บรรทัดนี้ ผู้เรียกจะได้ 401/500 ที่ body ว่างเปล่า อ่านไม่ได้ว่าพลาดอะไร
        ctx.Response.TrySkipIisCustomErrors = True

        Dim op As String = S("op").ToLowerInvariant()

        Try
            ' auth.login ต้องเรียกได้ "ก่อน" มี session ไม่งั้นก็ login ไม่ได้เลย
            ' เป็นทางเดียวที่ยกเว้นการตรวจสิทธิ์ และตัวมันเองตรวจรหัสผ่านอยู่แล้ว
            If op = "auth.login" Then
                AuthLogin()
                Return
            End If

            If Not Authenticate() Then
                ctx.Response.StatusCode = 401
                Fail("ไม่ได้รับอนุญาต — ต้อง login หรือส่ง header X-API-Key")
                Return
            End If

            Select Case op
                ' ---------------- READ ----------------
                Case "ping"              : Ping()
                Case "me"                : Me_()
                Case "codes"             : Codes()
                Case "config"            : CfgGet()
                Case "operators"         : Operators()
                Case "layout"            : LayoutGet()
                Case "lookup"            : Lookup()
                Case "estimate.list"     : EstList()
                Case "estimate.get"      : EstGet()
                Case "estimate.validate" : EstValidate()
                Case "monitor"           : Monitor()
                Case "batches"           : Batches()
                Case "batch.get"         : BatchGet()
                Case "batch.file"         : BatchFile()
                Case "batch.mail"         : Need("ADMIN") : BatchMail()
                Case "logs"              : Logs()
                Case "photo.view"        : PhotoView()

                ' ---------------- WRITE ----------------
                Case "photo.upload"      : Need("WRITE") : PhotoUpload()
                Case "photo.delete"      : Need("WRITE") : PhotoDelete()
                Case "estimate.save"     : Need("WRITE") : EstSave()
                Case "estimate.delete"   : Need("WRITE") : EstDelete()
                Case "estimate.approve"  : Need("WRITE") : EstApprove()
                Case "estimate.confirm"  : Need("WRITE") : EstConfirm()
                Case "estimate.lines"    : EstLines()
                ' ⚠ op ถูก ToLowerInvariant ก่อนเข้ามา ชื่อที่นี่จึงต้องพิมพ์เล็กทั้งหมด
                '   เขียนเป็น approveRepair จะไม่มีวันเข้าเงื่อนไข แล้วได้ "ไม่รู้จัก op"
                Case "estimate.approverepair" : Need("WRITE") : EstApproveRepair()
                Case "tariff.list"       : TariffList()
                Case "tariff.find"       : TariffFind()
                Case "tariff.save"       : Need("WRITE") : TariffSave()
                Case "tariff.delete"     : Need("ADMIN") : TariffDelete()

                ' ---------------- ADMIN ----------------
                Case "config.save"       : Need("ADMIN") : CfgSave()
                Case "edi.preview"       : Need("ADMIN") : EdiBuild(False, False)
                Case "edi.build"         : Need("ADMIN") : EdiBuild(True, False)
                ' GATEIN จากตู้ที่ผ่าน AV — list อ่านอย่างเดียว ไม่ต้องเป็น ADMIN
                Case "gatein.list"       : GateInList()
                Case "gatein.preview"    : Need("ADMIN") : GateInBuild(False, False)
                Case "gatein.build"      : Need("ADMIN") : GateInBuild(True, False)
                Case "edi.test"          : Need("ADMIN") : EdiTest()
                Case "mail.test"          : Need("ADMIN") : MailTest()
                Case "mail.register"      : Need("ADMIN") : MailRegister()
                Case "mail.photo"         : Need("ADMIN") : MailPhoto()
                Case "mail.preview"       : Need("ADMIN") : MailPreview()

                Case ""                  : Fail("ไม่ได้ระบุ op")
                Case Else                : Fail("ไม่รู้จัก op '" & op & "'")
            End Select

        Catch pex As MnRPermissionException
            ctx.Response.StatusCode = 403
            Fail(pex.Message)
        Catch ex As Exception
            ctx.Response.StatusCode = 500
            MnRDb.Log(If(op = "", "API", op), "ERROR", Nothing, Nothing, Nothing,
                      ex.GetType().Name & ": " & ex.Message, _user, _src)
            Fail(ex.Message)
        End Try
    End Sub

    ' ========================================================================
    '  สิทธิ์
    ' ========================================================================
    Private Function Authenticate() As Boolean
        ' 1) คน login อยู่ในหน้าเว็บ
        If _ctx.Session IsNot Nothing Then
            Dim u As Object = _ctx.Session("Username")
            If u IsNot Nothing AndAlso Convert.ToString(u).Trim().Length > 0 Then
                _user = Convert.ToString(u).Trim()
                _src = If(IsMobile(), "MOBILE", "WEB")
                ' statusEor คือสิทธิ์ EOR ที่ LoginSub ตั้งไว้แล้ว — ใช้ตัวเดิม ไม่สร้างระบบสิทธิ์ซ้อน
                Dim eor As String = Convert.ToString(_ctx.Session("statusEor")).Trim().ToUpperInvariant()
                Dim dept As String = Convert.ToString(_ctx.Session("DeptCode")).Trim().ToUpperInvariant()
                If dept = "EDP" OrElse dept = "MR" OrElse dept = "M&R" Then
                    _scope = "ADMIN"
                ElseIf eor = "Y" OrElse eor = "1" OrElse eor = "T" Then
                    _scope = "WRITE"
                Else
                    _scope = "READ"
                End If

                ' ⚠ ต้อง .Trim() ของ .NET ไม่ใช่ RTRIM ของ SQL
                '   คอลัมน์ Login.SubCode เป็น char(10) และข้อมูลจริงมีสองแบบ
                '     "KRC" + ช่องว่าง   211 คน
                '     "KRC" + แท็บ        36 คน
                '   RTRIM ของ SQL ตัดเฉพาะช่องว่าง แบบที่สองจะไม่ตรงและ 36 คนนั้น
                '   จะโดนล็อกออกเงียบ ๆ ส่วน .Trim() ของ .NET ตัดอักขระช่องว่าง
                '   ทุกชนิดรวมแท็บ จึงครอบคลุมทั้งสองแบบ
                '   ค่าที่เขียนลง EstimateH.SubCode จึงเป็นค่าที่ normalize แล้วเสมอ
                _subCode = Convert.ToString(_ctx.Session("Code_Sub")).Trim().ToUpperInvariant()
                _isKrc = (_subCode = "KRC")

                Dim sup As String = Convert.ToString(_ctx.Session("supervisor")).Trim().ToUpperInvariant()
                _isSup = _isKrc AndAlso (sup = "Y" OrElse sup = "A")
                Return True
            End If
        End If

        ' 2) ผู้เรียกภายนอก
        Dim res As MnRAuthResult = MnRAuth.Check(_ctx.Request.Headers("X-API-Key"))
        If res.Ok Then
            _user = "api:" & res.ClientName
            _scope = res.Scope
            _src = "API"
            _subCode = "KRC"
            _isKrc = True
            _isSup = True
            Return True
        End If
        Return False
    End Function

    ' ========================================================================
    '  เงื่อนไข SQL สำหรับกรองใบตามผู้รับเหมา
    '
    '  คืนสตริงว่างเมื่อเป็น KRC (เห็นทุกใบ) ไม่ต้องใส่เงื่อนไขอะไรเลย
    '  คนของผู้รับเหมาเห็นเฉพาะใบที่ SubCode ตรงกับของตัวเอง
    '
    '  ใบเก่าที่ SubCode เป็น NULL จะไม่เข้าเงื่อนไขของผู้รับเหมารายใดเลย
    '  = เห็นได้เฉพาะ KRC ซึ่งเป็นพฤติกรรมที่ปลอดภัยกว่าการเดาเจ้าของ
    '
    '  alias ใส่เมื่อ query มีหลายตาราง เช่น "h." ไม่งั้นชื่อคอลัมน์จะกำกวม
    ' ========================================================================
    Private Function SubFilter(alias_ As String) As String
        If _isKrc Then Return ""
        Dim a As String = If(alias_, "")
        If a.Length > 0 AndAlso Not a.EndsWith(".") Then a &= "."
        Return " AND UPPER(RTRIM(ISNULL(" & a & "SubCode,''))) = @mysub "
    End Function

    ' ใบนี้ผู้ใช้คนนี้เปิดดูได้ไหม — คืนรหัสผู้รับเหมาเจ้าของใบเมื่อ "ไม่ได้"
    ' คืนสตริงว่างเมื่อเปิดดูได้ เพื่อให้ผู้เรียกเอารหัสไปใส่ในข้อความเตือน
    Private Function DeniedOwner(estNo As String) As String
        If _isKrc Then Return ""
        Dim owner As String = Convert.ToString(MnRDb.Scalar(
            "SELECT TOP 1 RTRIM(ISNULL(SubCode,'')) FROM Report.dbo.EstimateH " &
            "WHERE RTRIM(EstimateNo) = @e", "@e", estNo)).Trim()
        If owner.Length = 0 Then Return "(ไม่ระบุ)"
        If String.Equals(owner, _subCode, StringComparison.OrdinalIgnoreCase) Then Return ""
        Return owner
    End Function

    Private Sub Need(level As String)
        Dim r As New MnRAuthResult()
        r.Ok = True
        r.Scope = _scope
        If Not r.Allows(level) Then
            Throw New MnRPermissionException(
                "สิทธิ์ไม่พอ — งานนี้ต้องระดับ " & level & " แต่คุณมีระดับ " & _scope)
        End If
    End Sub

    Private Function IsMobile() As Boolean
        Dim ua As String = Convert.ToString(_ctx.Request.UserAgent).ToLowerInvariant()
        Return ua.Contains("mobile") OrElse ua.Contains("android") OrElse ua.Contains("iphone") OrElse ua.Contains("ipad")
    End Function

    ' ========================================================================
    '  READ
    ' ========================================================================
    Private Sub Ping()
        Dim d As New Dictionary(Of String, Object)
        d("user") = _user
        d("scope") = _scope
        d("source") = _src
        d("serverTime") = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss")
        Dim recs As New Dictionary(Of String, Object)
        For Each kv As KeyValuePair(Of String, MnREdiRecord) In MnREdi.Layout()
            Dim r As New Dictionary(Of String, Object)
            r("recordLength") = kv.Value.RecordLength
            r("fieldCount") = kv.Value.Fields.Count
            recs(kv.Key) = r
        Next
        d("ediLayout") = recs
        Ok(d, "พร้อมใช้งาน")
    End Sub

    Private Sub Codes()
        Dim op As String = S("op_code")
        Dim d As New Dictionary(Of String, Object)
        ' LF / LP คือชิ้นส่วนของรหัสตำแหน่ง 4 ตัวอักษร (ด้าน + ส่วน) ที่หน้าคีย์เอาไปประกอบ
        ' LOC เหลือไว้แค่รหัสรวบยอด IXXX / EXXX / XXXX ที่สเปกกำหนดตายตัว
        ' ACC = ผู้รับผิดชอบค่าใช้จ่าย (ช่อง Account ในตารางคีย์ = PTY_RSPONS ของ EDI)
        ' เคยตกหล่นจากรายการนี้ ตารางเก็บไว้ครบแต่ API ไม่ส่งออกไป ช่องเลือกจึงว่างเปล่า
        For Each kind As String In New String() {"LOC", "LF", "LP", "CMP", "DMG", "RPR", "TYP", "ACC", "UOM"}
            d(kind) = Rows(MnRCode.List(kind, op))
        Next
        Ok(d, "")
    End Sub

    Private Sub CfgGet()
        Dim op As String = Dflt(S("operator"), "ONE")
        Dim dt As DataTable = MnRDb.Query(
            "SELECT * FROM Report.dbo.MnR_EdiConfig WHERE OperatorCode = @op", "@op", op.ToUpperInvariant())
        If dt.Rows.Count = 0 Then
            Fail("ยังไม่มีค่าตั้งของสายเรือ " & op)
            Return
        End If
        ' ไม่ส่งรหัสผ่าน SFTP ออกไป ส่งแค่ว่าตั้งไว้แล้วหรือยัง
        Dim d As Dictionary(Of String, Object) = Row(dt.Rows(0))
        d("SftpPassword") = Nothing
        d("HasSftpPassword") = (MnRDb.S(dt.Rows(0), "SftpPassword").Length > 0)
        ' รหัสผ่านอีเมลก็ห้ามส่งออกไปเช่นกัน หน้าเว็บรู้แค่ว่ามีเก็บไว้หรือยังก็พอ
        d("SmtpPassword") = Nothing
        d("HasSmtpPassword") = (MnRDb.S(dt.Rows(0), "SmtpPassword").Length > 0)
        Ok(d, "")
    End Sub

    Private Sub Operators()
        Ok(Rows(MnRDb.Query(
            "SELECT RTRIM(OperatorCode) AS OperatorCode, ConfigName, IsActive, RTRIM(ISNULL(DepotCode,'')) AS DepotCode " &
            "FROM Report.dbo.MnR_EdiConfig ORDER BY OperatorCode")), "")
    End Sub

    Private Sub LayoutGet()
        Dim rec As String = Dflt(S("rec"), "WESTIM").ToUpperInvariant()
        Dim r As MnREdiRecord = MnREdi.Rec(rec)
        Dim d As New Dictionary(Of String, Object)
        d("name") = r.Name
        d("recordLength") = r.RecordLength
        Dim list As New List(Of Object)
        For Each f As MnREdiField In r.Fields
            Dim x As New Dictionary(Of String, Object)
            x("no") = f.No : x("name") = f.Name : x("pos") = f.Pos
            x("width") = f.Width : x("dec") = f.Dec : x("type") = f.Typ
            x("mou") = f.Mou : x("desc") = f.Desc
            list.Add(x)
        Next
        d("fields") = list
        Ok(d, "")
    End Sub

    ' ค้นตู้จาก Gate-In เพื่อเติมหัวใบให้คนคีย์ ลดการพิมพ์ซ้ำ
    Private Sub Lookup()
        Dim con As String = S("container").Trim().ToUpperInvariant()
        Dim gin As String = S("gatein").Trim()
        If con.Length = 0 AndAlso gin.Length = 0 Then
            Fail("ต้องระบุ container หรือ gatein")
            Return
        End If

        ' ขอบเขต: เอาแต่ตู้ที่ "ยังอยู่ในลาน" คือ ContainerStatus <> 'GO'
        '   ตู้ที่ทำออกไปแล้วจะมาคีย์EORไม่ได้ ถ้าหลุดมาให้คีย์
        '   จะกลายเป็นEORตู้ที่ไม่อยู่ในมือเรา แล้วสายเรือตีกลับ
        ' เรียงจาก GateInDate ใหม่สุดก่อน เพราะตู้ใบเดิมเข้าลานหลายครั้งได้
        '   ครั้งที่คนคีย์กำลังยืนดูอยู่คือครั้งล่าสุดเสมอ
        ' เลขตู้ครบ 11 ตัวเทียบแบบตรงตัว สั้นกว่านั้นค่อยใช้ LIKE ช่วยค้น
        '
        ' ช่อง Gate In บนหน้าจอ (Empty Position หรือ Consignee Return) ไม่ได้เก็บไว้ตรง ๆ
        ' ต้องไล่จาก Containers ไป GateInH.IReservationNo แล้วไป ReservationH.RepoContainer
        '   RepoContainer = Y  คือตู้เปล่าที่รับกลับเข้าลาน  ให้เป็น Empty Position
        '   นอกนั้นเป็น Consignee Return
        ' ตรวจกับข้อมูลจริงแล้ว ค่า Y มี 15,755 แถว ค่า N มี 1,426,979 แถว
        '
        ' เรือ/เที่ยวเรือไม่ได้อยู่ในตาราง Containers (ตรวจแล้ว 123 คอลัมน์ ไม่มี)
        ' ต้องไปเอาจาก Dcms.dbo.GateInH.IVesselVoyage ซึ่งเก็บเรือ "ขาเข้า" รวมกับเที่ยวในช่องเดียว
        ' (คู่กับ OVesselVoyage ที่เป็นขาออก ซึ่งไม่ใช่ตัวที่EORต้องใช้)
        '
        ' Containers.Remark เป็นชนิด text (LOB รุ่นเก่า) ซึ่ง RTRIM รับไม่ได้
        ' ต้อง CAST เป็น nvarchar(max) ก่อน ไม่งั้นได้
        '   "Argument data type text is invalid for argument 1 of rtrim function"
        '
        ' ExistingSubCode = ผู้รับเหมาที่เป็นเจ้าของใบ EOR เดิมของตู้นี้
        ' หน้าคีย์เอาไปเทียบกับ subcode ของคนที่ login อยู่ แล้วเตือนว่าเป็น
        ' ตู้ของซับอื่น เปิดดูใบไม่ได้ — ต้องส่งรหัสซับกลับไปด้วยเพราะข้อความ
        ' เตือนต้องบอกว่าเป็นของใคร
        ' (⚠ คอมเมนต์ต้องอยู่นอกสตริง SQL ห้ามแทรกกลางบรรทัดที่ต่อด้วย & )
        '
        ' YearBuild ในตาราง Containers เก็บเป็น MMYY 4 ตัวอักษร (0118 = เดือน 1 ปี 2018)
        ' EDI ช่อง MANU_DATE ต้องเป็น MM/YY จึงแปลงให้ในคิวรี่ทีเดียว
        ' เลขที่ไม่ครบ 4 หลักหรือเดือนเกิน 12 ถือว่าใช้ไม่ได้ ส่งค่าว่างกลับไปให้คนคีย์เติมเอง
        Const sql As String =
            "SELECT TOP 20 " &
            "  RTRIM(c.ContainerPrefix) AS ContainerPrefix, RTRIM(c.ContainerNo) AS ContainerNo, " &
            "  RTRIM(c.ContainerPrefix) + RTRIM(c.ContainerNo) AS FullNo, " &
            "  RTRIM(ISNULL(c.GateInNo,'')) AS GateInNo, c.GateInDate, " &
            "  RTRIM(ISNULL(c.OperatorCode,'')) AS OperatorCode, " &
            "  RTRIM(ISNULL(c.ContainerStatus,'')) AS ContainerStatus, " &
            "  LTRIM(RTRIM(CAST(ISNULL(c.Remark,'') AS nvarchar(max)))) AS Remark, " &
            "  RTRIM(ISNULL(c.IsoCode,'')) AS IsoCode, " &
            "  RTRIM(ISNULL(c.ContainerSize,'')) AS ContainerSize, " &
            "  RTRIM(ISNULL(c.ContainerType,'')) AS ContainerType, " &
            "  RTRIM(ISNULL(c.ContainerGrade,'')) AS ContainerGrade, " &
            "  RTRIM(ISNULL(c.YearBuild,'')) AS YearBuild, " &
            "  CASE WHEN LEN(RTRIM(ISNULL(c.YearBuild,''))) = 4 " &
            "         AND TRY_CAST(LEFT(RTRIM(c.YearBuild), 2) AS int) BETWEEN 1 AND 12 " &
            "       THEN LEFT(RTRIM(c.YearBuild), 2) + '/' + RIGHT(RTRIM(c.YearBuild), 2) " &
            "       ELSE '' END AS BuiltMMYY, " &
            "  c.MaxGrossWeight, " &
            "  RTRIM(ISNULL(c.RType,'')) AS RType, " &
            "  (SELECT TOP 1 RTRIM(ISNULL(g.IVesselVoyage,'')) FROM Dcms.dbo.GateInH g WITH (NOLOCK) " &
            "     WHERE g.GateInNo = c.GateInNo) AS VesselVoyage, " &
            "  (SELECT TOP 1 LTRIM(RTRIM(CAST(ISNULL(g3.ICustomerName,'') AS nvarchar(max)))) " &
            "     FROM Dcms.dbo.GateInH g3 WITH (NOLOCK) " &
            "    WHERE g3.GateInNo = c.GateInNo) AS CustomerName, " &
            "  (SELECT TOP 1 CASE WHEN LTRIM(RTRIM(ISNULL(r.RepoContainer,''))) = 'Y' " &
            "                     THEN 'Empty Position' ELSE 'Consignee Return' END " &
            "     FROM Dcms.dbo.GateInH g2 WITH (NOLOCK) " &
            "     JOIN Dcms.dbo.ReservationH r WITH (NOLOCK) ON r.ReservationNo = g2.IReservationNo " &
            "    WHERE g2.GateInNo = c.GateInNo) AS GateInType, " &
            "  (SELECT TOP 1 RTRIM(e.EstimateNo) FROM Report.dbo.EstimateH e " &
            "     WHERE e.GateInNo = c.GateInNo " &
            "       AND e.ContainerPrefix + e.ContainerNo = c.ContainerPrefix + c.ContainerNo " &
            "     ORDER BY e.CreateDate DESC) AS ExistingEstimateNo, " &
            "  (SELECT TOP 1 UPPER(RTRIM(ISNULL(e2.SubCode,''))) FROM Report.dbo.EstimateH e2 " &
            "     WHERE e2.GateInNo = c.GateInNo " &
            "       AND e2.ContainerPrefix + e2.ContainerNo = c.ContainerPrefix + c.ContainerNo " &
            "     ORDER BY e2.CreateDate DESC) AS ExistingSubCode " &
            "FROM Dcms.dbo.Containers c WITH (NOLOCK) " &
            "WHERE ISNULL(c.ContainerStatus,'') <> 'GO' " &
            "  AND (@con = '' " &
            "       OR (LEN(@con) >= 11 AND RTRIM(c.ContainerPrefix) + RTRIM(c.ContainerNo) = @con) " &
            "       OR (LEN(@con) <  11 AND RTRIM(c.ContainerPrefix) + RTRIM(c.ContainerNo) LIKE @conLike)) " &
            "  AND (@gin = '' OR RTRIM(c.GateInNo) = @gin) " &
            "ORDER BY c.GateInDate DESC"

        ' คืนเป็นอาร์เรย์เหมือนเดิม ไม่ห่อเป็นอ็อบเจกต์
        ' หน้าคีย์เรียกตัวนี้อยู่แล้วและรับเป็นอาร์เรย์ การเปลี่ยนรูปตอบกลับ
        ' จะพังหน้าจอทันที ส่วนรหัสซับของคนที่ login มาจาก op "me" ซึ่งหน้าคีย์
        ' เรียกตั้งแต่เปิดหน้าอยู่แล้ว
        Ok(Rows(MnRDb.Query(sql,
            "@con", con, "@conLike", con & "%", "@gin", gin)), "")
    End Sub

    ' ====================================================================
    '  me — บอกว่าใครกำลังใช้งานอยู่ หน้าคีย์ใช้เติมช่องหมายเหตุตาม SubCode
    '  LoginSub.aspx ใส่ค่าไว้ใน Session อยู่แล้ว 2 ตัวที่คนละความหมาย
    '    Session("Code_Sub") = รหัสผู้รับเหมาจริง (คอลัมน์ SubCode ในตาราง Login)
    '    Session("SubCode")  = ประเภทผู้ใช้ "SUB" หรือ "KRC" เท่านั้น
    '  ที่คนใช้เรียกว่า subcode ในงานประจำวันคือตัวแรก
    ' ====================================================================
    ' ========================================================================
    '  auth.login — เข้าระบบจากกล่องเด้งในหน้า ไม่ต้องเด้งออกไป LoginSub.aspx
    '
    '  ทำไมถึงต้องมี: เซสชันหมดอายุระหว่างคีย์ใบ แล้วถูกเด้งออกไปหน้า login
    '  = ข้อมูลที่คีย์ค้างไว้หายทั้งหมด กล่องนี้ต่ออายุเซสชันในหน้าเดิม
    '  ของที่คีย์ไว้ยังอยู่ครบ
    '
    '  ⚠ ต้องตั้งค่า Session ให้ "ตรงกับ LoginSub.aspx.vb ทุกตัว" ไม่งั้นหน้าอื่น
    '    ของระบบที่อ่าน Session เหล่านี้จะทำงานผิดแบบเงียบ ๆ
    '
    '  ต่างจาก LoginSub ตรงเดียว: ที่นั่นต่อสตริง SQL ตรง ๆ ซึ่งโดน SQL injection
    '  ได้ (พิมพ์ ' or '1'='1 ในช่องรหัสผ่านก็เข้าได้) ที่นี่ใช้พารามิเตอร์
    '  เงื่อนไขการตรวจเหมือนกันเป๊ะ แต่ปลอมไม่ได้
    ' ========================================================================
    Private Sub AuthLogin()
        Dim b As Dictionary(Of String, Object) = ReadBody()
        Dim u As String = If(b Is Nothing, "", JS(b, "user")).Trim()
        Dim pw As String = If(b Is Nothing, "", JS(b, "password"))
        If u.Length = 0 Then u = S("user").Trim()
        If pw.Length = 0 Then pw = S("password")

        If u.Length = 0 OrElse pw.Length = 0 Then
            _ctx.Response.StatusCode = 400
            Fail("กรุณากรอกชื่อผู้ใช้และรหัสผ่าน")
            Return
        End If

        Dim dt As DataTable = MnRDb.Query(
            "SELECT TOP 1 *, (CASE WHEN IDRunning IS NULL THEN 0 ELSE IDRunning END) AS IDRunningNew " &
            "FROM Report.dbo.Login " &
            "WHERE (UserName = @u OR LTRIM(RTRIM(EmpId)) = @u) " &
            "  AND Password = @p AND Status = 'User'", "@u", u, "@p", pw)

        If dt.Rows.Count = 0 Then
            ' ข้อความเดียวกันทั้งกรณีไม่มีผู้ใช้และรหัสผ่านผิด
            ' ถ้าแยกข้อความ จะกลายเป็นเครื่องมือไล่เดาว่ามีชื่อผู้ใช้ไหนอยู่บ้าง
            _ctx.Response.StatusCode = 401
            MnRDb.Log("LOGIN", "WARN", Nothing, Nothing, Nothing,
                      "เข้าระบบไม่สำเร็จ: " & MnRDb.Trunc(u, 60), u, "WEB")
            Fail("ชื่อผู้ใช้หรือรหัสผ่านไม่ถูกต้อง")
            Return
        End If

        Dim r As DataRow = dt.Rows(0)
        If _ctx.Session Is Nothing Then
            _ctx.Response.StatusCode = 500
            Fail("ระบบเซสชันไม่พร้อม — กรุณารีเฟรชหน้า")
            Return
        End If

        ' ชุดค่าเดียวกับ LoginSub.aspx.vb บรรทัด 36-58
        _ctx.Session("Username") = MnRDb.S(r, "UserName")
        _ctx.Session("Password") = pw
        _ctx.Session("DeptCode") = MnRDb.S(r, "Department")
        _ctx.Session("supervisor") = MnRDb.S(r, "supervisor")
        _ctx.Session("Code_Sub") = MnRDb.S(r, "SubCode")
        _ctx.Session("position") = MnRDb.S(r, "position")
        _ctx.Session("statusEor") = MnRDb.S(r, "statusEor")

        Dim idrun As String = MnRDb.S(r, "IDRunningNew")
        _ctx.Session("IDRunningNew") = If(idrun = "0", "", idrun)

        ' ธงประเภทผู้ใช้ — LoginSub ตั้งจาก Department เหมือนกัน
        If MnRDb.S(r, "Department").Trim().ToUpperInvariant() = "SUB" Then
            _ctx.Session("SubCode") = "SUB"
        Else
            _ctx.Session("SubCode") = "KRC"
        End If

        MnRDb.Exec("UPDATE Report.dbo.Login SET LoginDateTime = GETDATE() " &
                   "WHERE UPPER(LTRIM(RTRIM(UserName))) = @u OR LTRIM(RTRIM(EmpId)) = @u2",
                   "@u", MnRDb.S(r, "UserName").ToUpperInvariant(), "@u2", u)

        _user = MnRDb.S(r, "UserName")
        _subCode = MnRDb.S(r, "SubCode").Trim().ToUpperInvariant()
        _isKrc = (_subCode = "KRC")
        Dim sup2 As String = MnRDb.S(r, "supervisor").Trim().ToUpperInvariant()
        _isSup = _isKrc AndAlso (sup2 = "Y" OrElse sup2 = "A")
        MnRDb.Log("LOGIN", "INFO", Nothing, Nothing, Nothing,
                  "เข้าระบบจากกล่องในหน้า", _user, "WEB")

        Dim d As New Dictionary(Of String, Object)
        d("user") = _user
        d("subCode") = _subCode
        d("isKrc") = _isKrc
        d("isSupervisor") = _isSup
        d("deptCode") = MnRDb.S(r, "Department")
        Ok(d, "เข้าระบบเรียบร้อย")
    End Sub

    Private Sub Me_()
        Dim d As New Dictionary(Of String, Object)
        d("user") = _user
        d("scope") = _scope
        d("source") = _src
        ' subCode ใช้ตัวที่ normalize แล้ว (ตัดแท็บ/ช่องว่าง + ตัวพิมพ์ใหญ่)
        ' เพื่อให้ฝั่งเบราว์เซอร์เทียบค่าได้ตรงกับที่เก็บใน EstimateH.SubCode
        d("subCode") = _subCode
        d("isKrc") = _isKrc
        d("isSupervisor") = _isSup
        If _ctx.Session IsNot Nothing Then
            d("userKind") = Convert.ToString(_ctx.Session("SubCode")).Trim()
            d("deptCode") = Convert.ToString(_ctx.Session("DeptCode")).Trim()
        Else
            d("userKind") = ""
            d("deptCode") = ""
        End If
        Ok(d, "")
    End Sub

    Private Sub EstList()
        Dim q As String = S("q").Trim()
        Dim st As String = S("status").Trim().ToUpperInvariant()
        Dim op As String = S("operator").Trim().ToUpperInvariant()
        Dim top As Integer = Num("top", 100)
        If top <= 0 OrElse top > 1000 Then top = 100

        ' ผู้รับเหมาเห็นเฉพาะใบของตัวเอง — กรองที่ SQL ไม่ใช่ซ่อนที่หน้าจอ
        Dim sql As String =
            "SELECT TOP (@top) * FROM Report.dbo.vw_MnR_Monitor " &
            "WHERE (@q = '' OR EstimateNo LIKE @qLike OR ContainerNo LIKE @qLike OR GateInNo LIKE @qLike) " &
            "  AND (@st = '' OR EdiStatus = @st) " &
            "  AND (@op = '' OR OperatorCode = @op) " &
            "  AND (@from IS NULL OR EstimateDate >= @from) " &
            "  AND (@to IS NULL OR EstimateDate < @to) " &
            SubFilter("") &
            "ORDER BY EstimateDate DESC, EstimateNo DESC"

        If _isKrc Then
            Ok(Rows(MnRDb.Query(sql,
                "@top", top, "@q", q, "@qLike", "%" & q & "%", "@st", st, "@op", op,
                "@from", DateOrNull("from"), "@to", DateOrNull("to", True))), "")
        Else
            Ok(Rows(MnRDb.Query(sql,
                "@top", top, "@q", q, "@qLike", "%" & q & "%", "@st", st, "@op", op,
                "@from", DateOrNull("from"), "@to", DateOrNull("to", True),
                "@mysub", _subCode)), "")
        End If
    End Sub

    Private Sub EstGet()
        Dim no As String = S("no").Trim()
        If no.Length = 0 Then Fail("ไม่ได้ระบุเลขที่ EOR") : Return

        ' กันเปิดใบของผู้รับเหมารายอื่นด้วยการพิมพ์เลขใบตรง ๆ ใน URL
        ' การซ่อนลิงก์ที่หน้าจออย่างเดียวไม่ใช่การป้องกัน
        Dim owner As String = DeniedOwner(no)
        If owner.Length > 0 Then
            Fail("ใบ " & no & " เป็นของผู้รับเหมา " & owner & " — ดูข้อมูลไม่ได้")
            Return
        End If

        Dim h As DataTable = MnRDb.Query(
            "SELECT * FROM Report.dbo.EstimateH WHERE RTRIM(EstimateNo) = @e", "@e", no)
        If h.Rows.Count = 0 Then Fail("ไม่พบEOR เลข " & no) : Return

        Dim lines As DataTable = MnREdiBuilder.LoadLines(no)
        Dim cfg As MnRCfg = MnRCfg.Load(MnRDb.S(h.Rows(0), "OperatorCode"))
        Dim rate As Decimal = MnRDb.D(h.Rows(0), "Rate")
        If rate <= 0D Then rate = cfg.LabourRate
        Dim lTax As Decimal = MnRDb.D(h.Rows(0), "LabourTaxPct")
        If lTax <= 0D Then lTax = cfg.LabourTaxPct
        Dim mTax As Decimal = MnRDb.D(h.Rows(0), "MaterialTaxPct")
        If mTax <= 0D Then mTax = cfg.MaterialTaxPct

        Dim d As New Dictionary(Of String, Object)
        d("header") = Row(h.Rows(0))
        d("lines") = Rows(lines)
        d("totals") = TotalsObj(MnRCalc.Totals(lines, rate, lTax, mTax))
        Ok(d, "")
    End Sub

    Private Sub EstValidate()
        Dim no As String = S("no").Trim()
        If no.Length = 0 Then Fail("ไม่ได้ระบุเลขที่ EOR") : Return
        Dim errs As List(Of String) = MnREdiBuilder.Validate(no)
        ' รายงานเรื่องรูปแยกออกมา เพื่อให้เห็นว่าติดเพราะข้อมูลหรือเพราะรูป
        ' ใช้ตัวตรวจตัวเดียวกับตอนยืนยันส่ง จะได้ไม่มีกฎสองชุดที่หลุดจากกัน
        Dim perr As List(Of String) = PhotoErrors(no)
        Dim d As New Dictionary(Of String, Object)
        d("estimateNo") = no
        d("valid") = (errs.Count = 0 AndAlso perr.Count = 0)
        d("errors") = errs
        d("photoErrors") = perr
        MnRDb.Log("VALIDATE", If(errs.Count = 0, "INFO", "WARN"), Nothing, no, Nothing,
                  If(errs.Count = 0, "ผ่าน", String.Join(" | ", errs.ToArray())), _user, _src)
        Ok(d, If(errs.Count = 0, "EORพร้อมส่ง EDI", "พบ " & errs.Count.ToString() & " จุดที่ต้องแก้"))
    End Sub

    Private Sub Monitor()
        Dim f As Object = DateOrNull("from")
        Dim t As Object = DateOrNull("to", True)
        If f Is Nothing Then f = DateTime.Today.AddDays(-30)
        If t Is Nothing Then t = DateTime.Today.AddDays(1)

        Dim d As New Dictionary(Of String, Object)

        ' นับแยกตามสถานะ EDI
        d("byStatus") = Rows(MnRDb.Query(
            "SELECT EdiStatus, COUNT(*) AS Cnt, SUM(AmtTotal) AS Amt " &
            "FROM Report.dbo.vw_MnR_Monitor " &
            "WHERE EstimateDate >= @f AND EstimateDate < @t " &
            "GROUP BY EdiStatus ORDER BY EdiStatus", "@f", f, "@t", t))

        ' นับแยกตามวัน ใช้วาดกราฟ
        d("byDay") = Rows(MnRDb.Query(
            "SELECT CONVERT(char(10), EstimateDate, 120) AS Day, " &
            "       COUNT(*) AS Cnt, " &
            "       SUM(CASE WHEN EdiStatus IN ('SENT','ACK') THEN 1 ELSE 0 END) AS Sent, " &
            "       SUM(CASE WHEN EdiStatus = 'REJECT' THEN 1 ELSE 0 END) AS Reject " &
            "FROM Report.dbo.vw_MnR_Monitor " &
            "WHERE EstimateDate >= @f AND EstimateDate < @t " &
            "GROUP BY CONVERT(char(10), EstimateDate, 120) ORDER BY 1", "@f", f, "@t", t))

        ' นับแยกตามสายเรือ
        d("byOperator") = Rows(MnRDb.Query(
            "SELECT OperatorCode, COUNT(*) AS Cnt, SUM(AmtTotal) AS Amt " &
            "FROM Report.dbo.vw_MnR_Monitor " &
            "WHERE EstimateDate >= @f AND EstimateDate < @t " &
            "GROUP BY OperatorCode ORDER BY Cnt DESC", "@f", f, "@t", t))

        ' ==================================================================
        '  รายการตู้ตามสถานะที่เลือก
        '
        '  เดิมตารางนี้แสดงเฉพาะ "ค้างส่ง" และ ไม่สนใจช่วงวันที่ด้านบนเลย
        '  คนเปลี่ยนวันที่แล้วตารางไม่ขยับ นึกว่าหน้าค้าง — ตอนนี้กรองตาม
        '  ทั้งสถานะและช่วงวันที่
        '
        '  PENDING = ค้างส่ง : อนุมัติแล้วแต่ยังไม่ออกไฟล์ EDI (รวมใบถูกตีกลับ
        '            ที่ต้องส่งใหม่) นี่คือคิวงานจริงที่ต้องลงมือทำ
        '  SENT    = ส่งแล้ว : ออกไฟล์ไปแล้วหรือสายเรือตอบรับแล้ว
        '  DRAFT   = ร่าง    : คีย์ค้างไว้ ยังไม่เข้ากระบวนการส่ง
        '  ALL     = ทั้งหมด
        ' ==================================================================
        Dim stat As String = S("status").Trim().ToUpperInvariant()
        If stat.Length = 0 Then stat = "PENDING"

        Dim where As String
        Select Case stat
            Case "SENT" : where = "EdiStatus IN ('SENT','ACK')"
            Case "DRAFT" : where = "EdiStatus = 'DRAFT'"
            Case "ALL" : where = "1 = 1"
            Case Else
                stat = "PENDING"
                where = "IsApproved = 1 AND EdiStatus IN ('NEW','QUEUED','REJECT')"
        End Select

        ' ค้นหาด้วยเลขตู้แบบไม่ต้องครบ — คนจำได้แค่ 4 ตัวท้ายก็หาเจอ
        ' ค้นที่เลขใบด้วย เพราะบางคนจำเลขใบแทน และเป็นช่องเดียวกัน
        ' ส่งเป็นพารามิเตอร์ ไม่ต่อสตริง SQL — ค่านี้มาจากผู้ใช้โดยตรง
        Dim q As String = S("q").Trim()
        Dim qSql As String = ""
        If q.Length > 0 Then
            qSql = " AND (ContainerNo LIKE @q OR EstimateNo LIKE @q) "
        End If

        ' ===================================================================
        '  กรองตามผู้รับเหมา
        '
        '  ผู้รับเหมา: บังคับเห็นเฉพาะของตัวเอง พารามิเตอร์ subs ที่ส่งมาถูกเมิน
        '              ทั้งหมด ไม่ใช่แค่ไม่แสดงตัวเลือกบนหน้าจอ
        '  KRC       : เห็นทุกราย และเลือกกรองเฉพาะบางรายได้ด้วย subs=A,B,C
        ' ===================================================================
        Dim subSql As String = ""
        Dim subList As New List(Of String)
        If _isKrc Then
            For Each one As String In S("subs").Split(","c)
                Dim v As String = one.Trim().ToUpperInvariant()
                If v.Length > 0 AndAlso Not subList.Contains(v) Then subList.Add(v)
            Next
            If subList.Count > 0 Then
                subSql = " AND UPPER(RTRIM(ISNULL(SubCode,''))) IN (" & InList(subList) & ") "
            End If
        Else
            subSql = SubFilter("")
        End If

        ' รวมพารามิเตอร์ไว้ชุดเดียว แล้วต่อท้ายเฉพาะตัวที่เงื่อนไขนั้นใช้จริง
        ' เดิมเขียนเป็น If(...) สองคิวรี่ซ้อนกัน พอมีตัวกรองตัวที่สามจะกลายเป็น
        ' สี่สาขาที่ต้องแก้พร้อมกันทุกครั้ง ซึ่งพลาดง่ายมาก
        Dim pars As New List(Of Object)
        pars.Add("@f") : pars.Add(f)
        pars.Add("@t") : pars.Add(t)
        If q.Length > 0 Then pars.Add("@q") : pars.Add("%" & q & "%")
        If Not _isKrc Then pars.Add("@mysub") : pars.Add(_subCode)

        d("status") = stat
        d("q") = q
        d("isKrc") = _isKrc
        d("mySubCode") = _subCode
        d("subs") = subList

        d("pending") = Rows(MnRDb.Query(
            "SELECT TOP 500 * FROM Report.dbo.vw_MnR_Monitor " &
            "WHERE " & where & " " &
            "  AND EstimateDate >= @f AND EstimateDate < @t " & qSql & subSql &
            "ORDER BY EstimateDate DESC, EstimateNo DESC", pars.ToArray()))

        ' จำนวนของแต่ละสถานะในช่วงวันที่เดียวกัน — ใช้ติดบนปุ่มเลือกสถานะ
        ' ต้องกรองผู้รับเหมาด้วย ไม่งั้นผู้รับเหมาจะเห็นตัวเลขรวมของทุกราย
        ' ซึ่งเป็นการรั่วข้อมูลแบบเงียบ ๆ ทั้งที่รายการข้างล่างกรองถูกแล้ว
        Dim cpars As New List(Of Object)
        cpars.Add("@f") : cpars.Add(f)
        cpars.Add("@t") : cpars.Add(t)
        If Not _isKrc Then cpars.Add("@mysub") : cpars.Add(_subCode)

        Dim cnt As DataTable = MnRDb.Query(
            "SELECT " &
            "  SUM(CASE WHEN IsApproved = 1 AND EdiStatus IN ('NEW','QUEUED','REJECT') " &
            "           THEN 1 ELSE 0 END) AS Pending, " &
            "  SUM(CASE WHEN EdiStatus IN ('SENT','ACK') THEN 1 ELSE 0 END) AS Sent, " &
            "  SUM(CASE WHEN EdiStatus = 'DRAFT' THEN 1 ELSE 0 END) AS Draft, " &
            "  COUNT(*) AS All_ " &
            "FROM Report.dbo.vw_MnR_Monitor " &
            "WHERE EstimateDate >= @f AND EstimateDate < @t " & subSql, cpars.ToArray())
        Dim cd As New Dictionary(Of String, Object)
        If cnt.Rows.Count > 0 Then
            cd("PENDING") = MnRDb.I(cnt.Rows(0), "Pending")
            cd("SENT") = MnRDb.I(cnt.Rows(0), "Sent")
            cd("DRAFT") = MnRDb.I(cnt.Rows(0), "Draft")
            cd("ALL") = MnRDb.I(cnt.Rows(0), "All_")
        End If
        d("statusCount") = cd

        ' รายชื่อผู้รับเหมาที่มีใบในช่วงวันที่นี้ — ใช้สร้างรายการติ๊กเลือก
        ' เฉพาะ KRC เท่านั้น ผู้รับเหมาไม่ควรแม้แต่จะรู้ว่ามีรายไหนอยู่บ้าง
        If _isKrc Then
            d("subOptions") = Rows(MnRDb.Query(
                "SELECT UPPER(RTRIM(ISNULL(SubCode,''))) AS SubCode, COUNT(*) AS Cnt " &
                "FROM Report.dbo.vw_MnR_Monitor " &
                "WHERE EstimateDate >= @f AND EstimateDate < @t " &
                "GROUP BY UPPER(RTRIM(ISNULL(SubCode,''))) " &
                "ORDER BY 2 DESC", "@f", f, "@t", t))
        Else
            d("subOptions") = New List(Of Object)
        End If

        d("recent") = Rows(MnRDb.Query(
            "SELECT TOP 50 * FROM Report.dbo.vw_MnR_Monitor " &
            "WHERE 1 = 1 " & SubFilter("") &
            "ORDER BY ISNULL(CreateDate, EstimateDate) DESC",
            If(_isKrc, New Object() {}, New Object() {"@mysub", _subCode})))

        ' ★ เลขตู้/เลขใบของ batch มาจาก 2 ทะเบียนที่คนละคีย์กัน ต้องรวมทั้งคู่
        '     MnR_EdiBatchItem  คีย์ด้วยเลขใบประเมิน  -> WESTIM / WESTIMDT
        '     MnR_EdiGateIn     คีย์ด้วย Gate-In+เลขตู้ -> GATEIN ที่ออกจากสถานะ AV
        '   ถ้าดูแต่ตารางแรก batch ของ GATEIN จะขึ้นเลขตู้เป็น "—" ทั้งที่มีตู้อยู่ในไฟล์
        '   ซึ่งทำให้ตามรอยไม่ได้เลยว่าไฟล์นั้นมีตู้อะไรบ้าง
        d("batches") = Rows(MnRDb.Query(
            "SELECT TOP 20 b.BatchNo, b.OperatorCode, b.RecordType, b.FileName, " &
            "       b.LineCount, b.ByteCount, b.IsTest, b.Status, b.BuildDate, b.BuildUser, " &
            "       STUFF((SELECT DISTINCT ', ' + RTRIM(i2.EstimateNo) " &
            "                FROM Report.dbo.MnR_EdiBatchItem i2 " &
            "               WHERE i2.BatchNo = b.BatchNo " &
            "                 FOR XML PATH('')), 1, 2, '') AS EstimateNos, " &
            "       STUFF(ISNULL((SELECT DISTINCT ', ' + RTRIM(ISNULL(m2.ContainerNo,'')) " &
            "                FROM Report.dbo.MnR_EdiBatchItem i3 " &
            "                JOIN Report.dbo.vw_MnR_Monitor m2 ON m2.EstimateNo = i3.EstimateNo " &
            "               WHERE i3.BatchNo = b.BatchNo " &
            "                 FOR XML PATH('')), '') + " &
            "             ISNULL((SELECT DISTINCT ', ' + RTRIM(g2.ContainerNo) " &
            "                FROM Report.dbo.MnR_EdiGateIn g2 " &
            "               WHERE g2.BatchNo = b.BatchNo " &
            "                 FOR XML PATH('')), ''), 1, 2, '') AS Containers, " &
            "       STUFF((SELECT DISTINCT ', ' + RTRIM(g3.GateInNo) " &
            "                FROM Report.dbo.MnR_EdiGateIn g3 " &
            "               WHERE g3.BatchNo = b.BatchNo " &
            "                 FOR XML PATH('')), 1, 2, '') AS GateInNos " &
            "FROM Report.dbo.MnR_EdiBatch b ORDER BY b.BuildDate DESC"))

        d("errors") = Rows(MnRDb.Query(
            "SELECT TOP 50 LogDate, Level, Action, EstimateNo, BatchNo, Message, ByUser " &
            "FROM Report.dbo.MnR_EdiLog WHERE Level IN ('WARN','ERROR') ORDER BY LogDate DESC"))

        Ok(d, "")
    End Sub

    Private Sub Batches()
        Dim top As Integer = Num("top", 100)
        Ok(Rows(MnRDb.Query(
            "SELECT TOP (@top) * FROM Report.dbo.MnR_EdiBatch ORDER BY BuildDate DESC", "@top", top)), "")
    End Sub

    Private Sub BatchGet()
        Dim b As String = S("batch").Trim()
        Dim dt As DataTable = MnRDb.Query(
            "SELECT * FROM Report.dbo.MnR_EdiBatch WHERE BatchNo = @b", "@b", b)
        If dt.Rows.Count = 0 Then Fail("ไม่พบ batch " & b) : Return
        Dim d As New Dictionary(Of String, Object)
        d("batch") = Row(dt.Rows(0))
        d("items") = Rows(MnRDb.Query(
            "SELECT i.ItemNo, i.EstimateNo, m.ContainerNo, m.AmtTotal, m.EdiStatus " &
            "FROM Report.dbo.MnR_EdiBatchItem i " &
            "LEFT JOIN Report.dbo.vw_MnR_Monitor m ON m.EstimateNo = i.EstimateNo " &
            "WHERE i.BatchNo = @b ORDER BY i.ItemNo", "@b", b))

        ' GATEIN ที่ออกจากสถานะ AV อยู่คนละทะเบียน และไม่มีเลขใบประเมินให้ join
        ' ถ้าไม่คืนก้อนนี้ไปด้วย ปุ่ม "ดูใบ" ของ batch GATEIN จะว่างเปล่าตลอด
        d("gateInItems") = Rows(MnRDb.Query(
            "SELECT g.GateInNo, g.ContainerNo, g.OperatorCode, " &
            "       CONVERT(varchar(19), g.SentDate, 120) AS SentDate, g.SentUser " &
            "FROM Report.dbo.MnR_EdiGateIn g " &
            "WHERE g.BatchNo = @b ORDER BY g.ContainerNo", "@b", b))
        Ok(d, "")
    End Sub

    ' ========================================================================
    '  batch.mail — ส่งไฟล์ของ batch ที่สร้างไว้แล้วทางอีเมล (ส่งซ้ำได้)
    '
    '  ใช้ตอนที่สร้างไฟล์ไว้แล้วแต่ยังไม่ได้ส่ง หรือส่งไปแล้วสายเรือบอกไม่ได้รับ
    '  อ่านไฟล์จากดิสก์ตาม FilePath ที่บันทึกไว้ จึงได้ไฟล์ "ตัวเดิมเป๊ะ" ที่เคยสร้าง
    '  ไม่ประกอบใหม่ — ถ้าประกอบใหม่ ข้อมูลที่เปลี่ยนไปหลังจากนั้นจะทำให้ได้คนละไฟล์
    '  แล้วเลข batch กับเนื้อไฟล์จะไม่ตรงกัน ตามรอยย้อนหลังไม่ได้
    ' ========================================================================
    Private Sub BatchMail()
        Dim b As Dictionary(Of String, Object) = ReadBody()
        Dim nos As New List(Of String)
        If b IsNot Nothing AndAlso b.ContainsKey("batchNos") AndAlso b("batchNos") IsNot Nothing Then
            For Each o As Object In DirectCast(b("batchNos"), Object())
                Dim v As String = Convert.ToString(o).Trim()
                If v.Length > 0 Then nos.Add(v)
            Next
        End If
        For Each v As String In S("batch").Split(","c)
            If v.Trim().Length > 0 Then nos.Add(v.Trim())
        Next
        If nos.Count = 0 Then Fail("ไม่ได้ระบุ batch ที่จะส่ง") : Return

        Dim op As String = ""
        Dim atts As New List(Of KeyValuePair(Of String, Byte()))
        Dim recs As New List(Of String)
        Dim miss As New List(Of String)

        For Each bn As String In nos
            Dim dt As DataTable = MnRDb.Query(
                "SELECT TOP 1 BatchNo, OperatorCode, RecordType, FileName, FilePath " &
                "FROM Report.dbo.MnR_EdiBatch WHERE BatchNo = @b", "@b", bn)
            If dt.Rows.Count = 0 Then miss.Add(bn & " (ไม่พบ batch)") : Continue For

            Dim r As DataRow = dt.Rows(0)
            If op.Length = 0 Then op = MnRDb.S(r, "OperatorCode")
            Dim fp As String = MnRDb.S(r, "FilePath")
            Dim fn As String = MnRDb.S(r, "FileName")
            If fp.Length = 0 OrElse Not IO.File.Exists(fp) Then
                miss.Add(fn & " (ไม่พบไฟล์บนดิสก์)")
                Continue For
            End If
            Try
                atts.Add(New KeyValuePair(Of String, Byte())(fn, IO.File.ReadAllBytes(fp)))
                recs.Add(MnRDb.S(r, "RecordType"))
            Catch ex As Exception
                miss.Add(fn & " (" & ex.Message & ")")
            End Try
        Next

        If atts.Count = 0 Then
            Fail("ไม่มีไฟล์ที่ส่งได้ — " & String.Join(", ", miss.ToArray()))
            Return
        End If

        Dim cfg As MnRCfg = MnRCfg.Load(If(op.Length > 0, op, "ONE"))
        Dim toAddr As String = S("to")
        If b IsNot Nothing AndAlso b.ContainsKey("to") Then toAddr = JS(b, "to")
        toAddr = toAddr.Trim()
        If toAddr.Length = 0 Then toAddr = Dflt(cfg.DataMailTo, cfg.UploadEmail)

        Dim now As DateTime = DateTime.Now
        Dim subj As String = MnRMail.Subject(cfg.SubjectData, cfg,
                                             String.Join("+", recs.ToArray()), "", 0, now)

        Dim body As String =
            "ไฟล์ EDI จากลาน " & cfg.DepotCode & vbCrLf & vbCrLf &
            "แนบไฟล์ " & atts.Count.ToString() & " ไฟล์" & vbCrLf
        For Each kv As KeyValuePair(Of String, Byte()) In atts
            body &= "  - " & kv.Key & " (" & kv.Value.Length.ToString("N0", CultureInfo.InvariantCulture) & " ไบต์)" & vbCrLf
        Next

        Dim err As String = MnRMail.Send(cfg, toAddr, subj, body, atts)

        Dim d As New Dictionary(Of String, Object)
        d("to") = toAddr
        d("from") = cfg.SenderEmail
        d("subject") = subj
        d("fileCount") = atts.Count
        d("skipped") = miss

        If err.Length = 0 Then
            For Each bn As String In nos
                MnRDb.Exec("UPDATE Report.dbo.MnR_EdiBatch SET Status = 'MAILED', " &
                           "Message = @m WHERE BatchNo = @b",
                           "@m", "ส่งอีเมลถึง " & MnRDb.Trunc(toAddr, 200) & " เมื่อ " &
                                 now.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture),
                           "@b", bn)
            Next
            MnRDb.Log("MAIL", "INFO", op, Nothing, String.Join(",", nos.ToArray()),
                      "ส่งไฟล์ EDI " & atts.Count.ToString() & " ไฟล์ ถึง " & toAddr, _user, _src)

            ' ==========================================================
            '  ส่งรูปต่อ — คู่มือข้อ 4.1 (3)
            '
            '  การส่งใบประเมินหนึ่งครั้งไม่ได้จบที่ไฟล์ EDI ฉบับเดียว
            '  ต้องตามด้วยอีเมลรูป "หนึ่งฉบับต่อหนึ่งบรรทัดซ่อม" ที่มีรูป
            '  หัวเรื่องคือสิ่งที่ ONE ใช้จับคู่รูปกับบรรทัด ไม่ได้ดูชื่อไฟล์
            '
            '  ทำต่อในคำสั่งเดียวกัน เพราะถ้าแยกให้คนกดเองจะมีวันที่ลืม
            '  แล้วใบนั้นไปถึง ONE โดยไม่มีรูป ซึ่งรู้ตัวอีกทีตอนถูกตีกลับ
            '
            '  ไฟล์ EDI ส่งสำเร็จแล้วค่อยส่งรูป ถ้ารูปบางบรรทัดล้มเหลว
            '  ไม่ย้อนไปยกเลิกไฟล์ที่ส่งไปแล้ว แต่รายงานให้เห็นครบทุกใบ
            ' ==========================================================
            Dim photoSent As Integer = 0
            Dim photoFail As New List(Of String)

            If b Is Nothing OrElse Not JBool(b, "skipPhotos") Then
                ' ----------------------------------------------------------
                '  รูประดับตู้ (ป้าย CSC / หน้าตู้) อยู่ที่ EstimateH ไม่ใช่ EstimateD
                '  จึงไม่มีเลขบรรทัดของตัวเอง ถ้าไม่ดึงมาด้วยรูปพวกนี้จะไม่เคย
                '  ไปถึง ONE เลย ทั้งที่เป็นหลักฐานยืนยันตัวตู้
                '
                '  อีเมลตัวอย่างของ ONE (AABBBXYZA-100323-1.msg) เขียนไว้ว่า
                '    "for the last part of the Subject format (line item),
                '     can use 1 as the default value"
                '  จึงยัดรวมไปกับอีเมลของบรรทัดที่ 1 ถ้ามี ถ้าไม่มีก็ส่งเดี่ยว
                '  โดยใช้เลขบรรทัด 1 — ไม่ส่งแยกซ้ำหัวเรื่องเดิมสองฉบับ
                ' ----------------------------------------------------------
                Dim headPhotos As New Dictionary(Of String, List(Of String))
                Dim heads As DataTable = MnRDb.Query(
                    "SELECT DISTINCT h.EstimateNo, " &
                    "       ISNULL(h.PhotoFront,'') AS PhotoFront, " &
                    "       ISNULL(h.PhotoCsc,'')   AS PhotoCsc " &
                    "FROM Report.dbo.MnR_EdiBatchItem i " &
                    "JOIN Report.dbo.EstimateH h ON RTRIM(h.EstimateNo) = RTRIM(i.EstimateNo) " &
                    "WHERE i.BatchNo IN (" & InList(nos) & ") " &
                    "  AND (ISNULL(h.PhotoFront,'') <> '' OR ISNULL(h.PhotoCsc,'') <> '')")
                For Each hr As DataRow In heads.Rows
                    Dim hEst As String = MnRDb.S(hr, "EstimateNo")
                    Dim hl As New List(Of String)
                    hl.AddRange(SplitNames(MnRDb.S(hr, "PhotoFront")))
                    hl.AddRange(SplitNames(MnRDb.S(hr, "PhotoCsc")))
                    If hl.Count > 0 Then headPhotos(hEst) = hl
                Next

                Dim lines As DataTable = MnRDb.Query(
                    "SELECT DISTINCT d2.EstimateNo, d2.SeqNo, ISNULL(d2.PhotoPath,'') AS PhotoPath " &
                    "FROM Report.dbo.MnR_EdiBatchItem i " &
                    "JOIN Report.dbo.EstimateD d2 ON RTRIM(d2.EstimateNo) = RTRIM(i.EstimateNo) " &
                    "WHERE i.BatchNo IN (" & InList(nos) & ") " &
                    "  AND ISNULL(d2.PhotoPath,'') <> '' " &
                    "ORDER BY d2.EstimateNo, d2.SeqNo")

                ' ใบที่มีรูประดับตู้แต่ไม่มีบรรทัดที่ 1 ให้มีแถวเทียมของบรรทัด 1
                ' จะได้ส่งรูปป้าย CSC ออกไปได้ ไม่ตกหล่นเพราะไม่มีบรรทัดรองรับ
                Dim hasLine1 As New List(Of String)
                For Each lr0 As DataRow In lines.Rows
                    If MnRDb.I(lr0, "SeqNo") <= 1 Then hasLine1.Add(MnRDb.S(lr0, "EstimateNo"))
                Next
                For Each kv0 As KeyValuePair(Of String, List(Of String)) In headPhotos
                    If Not hasLine1.Contains(kv0.Key) Then
                        Dim nr As DataRow = lines.NewRow()
                        nr("EstimateNo") = kv0.Key
                        nr("SeqNo") = 1
                        nr("PhotoPath") = ""
                        lines.Rows.Add(nr)
                    End If
                Next

                For Each lr As DataRow In lines.Rows
                    Dim lEst As String = MnRDb.S(lr, "EstimateNo")
                    ' ONE ไม่รับเลขบรรทัด 0 หรือว่าง — ใช้ 1 เป็นค่าตั้งต้นตามอีเมลตัวอย่าง
                    Dim lSeq As Integer = MnRDb.I(lr, "SeqNo")
                    If lSeq < 1 Then lSeq = 1
                    ' รูปป้าย CSC / หน้าตู้ ต้องมา "ก่อน" รูปแผล ไม่ใช่ต่อท้าย
                    ' คนตรวจของ ONE เปิดไฟล์แนบเรียงจากบนลงล่าง ต้องเห็นว่า
                    ' เป็นตู้ใบไหนก่อน แล้วค่อยดูว่าเสียหายตรงไหน
                    Dim pnames As New List(Of String)
                    If lSeq = 1 AndAlso headPhotos.ContainsKey(lEst) Then
                        pnames.AddRange(headPhotos(lEst))
                    End If
                    For Each ln As String In SplitNames(MnRDb.S(lr, "PhotoPath"))
                        If Not pnames.Contains(ln) Then pnames.Add(ln)
                    Next
                    If pnames.Count = 0 Then Continue For

                    Dim patts As New List(Of KeyValuePair(Of String, Byte()))
                    For Each pn As String In pnames
                        Dim pf As String = PhotoFullPath(lEst, pn)
                        If pf.Length = 0 OrElse Not IO.File.Exists(pf) Then Continue For
                        Try
                            patts.Add(New KeyValuePair(Of String, Byte())(pn, IO.File.ReadAllBytes(pf)))
                        Catch
                        End Try
                    Next
                    If patts.Count = 0 Then
                        photoFail.Add(lEst & " บรรทัด " & lSeq.ToString() & " (อ่านไฟล์รูปไม่ได้)")
                        Continue For
                    End If

                    Dim psubj As String = MnRMail.Subject(cfg.SubjectPhoto, cfg, "", lEst, lSeq, now)
                    Dim pbody As String =
                        "Estimate: " & lEst & vbCrLf &
                        "Line item: " & lSeq.ToString(CultureInfo.InvariantCulture) & vbCrLf &
                        "Photos: " & patts.Count.ToString(CultureInfo.InvariantCulture) & vbCrLf

                    Dim perr As String = MnRMail.Send(cfg, toAddr, psubj, pbody, patts)
                    If perr.Length = 0 Then
                        photoSent += 1
                    Else
                        photoFail.Add(lEst & " บรรทัด " & lSeq.ToString() & " (" & perr & ")")
                    End If
                Next

                MnRDb.Log("MAIL", If(photoFail.Count = 0, "INFO", "WARN"), op, Nothing,
                          String.Join(",", nos.ToArray()),
                          "ส่งอีเมลรูป " & photoSent.ToString() & " ฉบับ" &
                          If(photoFail.Count > 0, " ล้มเหลว " & photoFail.Count.ToString() & " ฉบับ", ""),
                          _user, _src)
            End If

            d("photoMailSent") = photoSent
            d("photoMailFailed") = photoFail

            Dim msg As String = "ส่งอีเมลถึง " & toAddr & " แล้ว — ไฟล์ EDI " &
                                atts.Count.ToString() & " ไฟล์"
            If photoSent > 0 Then msg &= " · อีเมลรูป " & photoSent.ToString() & " ฉบับ"
            If photoFail.Count > 0 Then msg &= " · รูปส่งไม่ผ่าน " & photoFail.Count.ToString() & " ฉบับ"
            Ok(d, msg)
        Else
            d("error") = err
            MnRDb.Log("MAIL", "ERROR", op, Nothing, String.Join(",", nos.ToArray()),
                      "ส่งไฟล์ EDI ไม่สำเร็จ: " & err, _user, _src)
            Fail("ส่งอีเมลไม่สำเร็จ: " & err, d)
        End If
    End Sub

    ' ========================================================================
    '  batch.file — ดาวน์โหลดไฟล์ของ batch ที่สร้างไว้
    ' ========================================================================
    Private Sub BatchFile()
        Dim bn As String = S("batch").Trim()
        If bn.Length = 0 Then Fail("ไม่ได้ระบุ batch") : Return

        Dim dt As DataTable = MnRDb.Query(
            "SELECT TOP 1 FileName, FilePath FROM Report.dbo.MnR_EdiBatch WHERE BatchNo = @b", "@b", bn)
        If dt.Rows.Count = 0 Then Fail("ไม่พบ batch " & bn) : Return

        Dim fn As String = MnRDb.S(dt.Rows(0), "FileName")
        Dim fp As String = MnRDb.S(dt.Rows(0), "FilePath")
        If fp.Length = 0 OrElse Not IO.File.Exists(fp) Then
            Fail("ไม่พบไฟล์บนดิสก์ — อาจถูกย้ายหรือลบไปแล้ว")
            Return
        End If

        Dim bytes As Byte()
        Try
            bytes = IO.File.ReadAllBytes(fp)
        Catch ex As Exception
            Fail("อ่านไฟล์ไม่ได้: " & ex.Message)
            Return
        End Try

        _ctx.Response.ClearContent()
        _ctx.Response.ContentType = "text/plain; charset=us-ascii"
        _ctx.Response.AddHeader("Content-Disposition", "attachment; filename=""" & fn & """")
        _ctx.Response.AddHeader("Content-Length", bytes.Length.ToString(CultureInfo.InvariantCulture))
        _ctx.Response.Cache.SetCacheability(HttpCacheability.NoCache)
        _ctx.Response.BinaryWrite(bytes)
        ' ห้ามใช้ Response.End() — ดูเหตุผลที่ PhotoView
        _ctx.ApplicationInstance.CompleteRequest()
    End Sub

    ' ========================================================================
    '  mail.register — อีเมลลงทะเบียนบัญชี EDI กับ SeaOnline
    '
    '  ONE_EDI_GUIDE_v101 ข้อ 3 กำหนดรูปแบบไว้ตายตัว
    '      Subject    : ONE EDI Registration <รหัสลาน>
    '      Attachment : ไฟล์ตัวอย่าง WESTIM / WESTIMDT / GATEIN
    '      Body       : 6 ข้อตามลำดับ
    '
    '  ⚠ หัวเรื่องกับลำดับข้อในเนื้อความห้ามเปลี่ยน — ฝั่ง SeaOnline อ่านด้วยคน
    '    แต่ถ้าผิดรูปแบบจะถูกตีกลับให้ส่งใหม่ เสียเวลาไปอีกรอบ
    '    จึงประกอบจากค่าตั้งให้ทั้งหมด ไม่ให้พิมพ์เองทีละครั้ง
    ' ========================================================================
    Private Sub MailRegister()
        Dim b As Dictionary(Of String, Object) = ReadBody()
        Dim op As String = Dflt(S("operator"), "ONE").ToUpperInvariant()
        If b IsNot Nothing AndAlso b.ContainsKey("operator") Then op = JS(b, "operator").ToUpperInvariant()
        Dim cfg As MnRCfg = MnRCfg.Load(op)

        If cfg.DepotCode.Trim().Length = 0 Then
            Fail("ยังไม่ได้ตั้งรหัสลาน (Depot Code) ที่หน้า ""ตั้งค่า EDI""")
            Return
        End If

        Dim toAddr As String = S("to")
        If b IsNot Nothing AndAlso b.ContainsKey("to") Then toAddr = JS(b, "to")
        toAddr = toAddr.Trim()
        If toAddr.Length = 0 Then
            Fail("ใส่อีเมลปลายทางก่อน (ตอนส่งจริงคือ onesupport@seaonline.net)")
            Return
        End If

        Dim company As String = JS(b, "company")
        If company.Trim().Length = 0 Then company = Dflt(cfg.ConfigName, "KRC Transport")

        ' รหัสลาน 9 ตัว = Location Code 5 ตัว + Vendor Code 4 ตัว (ข้อ 3 ของคู่มือ)
        Dim dep As String = cfg.DepotCode.Trim().ToUpperInvariant()
        Dim locCode As String = If(dep.Length >= 5, dep.Substring(0, 5), dep)
        Dim venCode As String = Dflt(cfg.VendorCode, If(dep.Length > 5, dep.Substring(5), ""))

        ' ---- ไฟล์ตัวอย่างทั้งสามแบบ ----
        Dim now As DateTime = DateTime.Now
        Dim atts As New List(Of KeyValuePair(Of String, Byte()))
        Dim warn As New List(Of String)()
        Dim buildErr As String = ""

        Try
            Dim h As DataTable = FakeHeaderTable()
            Dim hr As DataRow = h.NewRow()
            hr("EstimateNo") = dep & "00001"
            hr("GateInNo") = "SAMPLE01"
            hr("ContainerPrefix") = "ONEU"
            hr("ContainerNo") = "3318463"
            hr("OperatorCode") = op
            hr("EstimateDate") = now
            hr("RevisionNo") = "0"
            hr("IsoSizeType") = "2210"
            hr("EquipType") = "RG"
            hr("CategoryCode") = "20x8.5 General"
            hr("BuiltMMYY") = now.AddYears(-8).ToString("MM/yy", CultureInfo.InvariantCulture)
            hr("CscReexam") = "ACEP"
            hr("MaxGrossWeight") = 30480D
            hr("BaseCurrency") = cfg.BaseCurrency
            hr("Rate") = If(cfg.LabourRate > 0D, cfg.LabourRate, 250D)
            hr("LabourTaxPct") = cfg.LabourTaxPct
            hr("MaterialTaxPct") = cfg.MaterialTaxPct
            hr("Party") = "O"
            hr("EstimateNote") = "REGISTRATION SAMPLE"
            hr("UnitOfMeasure") = cfg.DefaultUom
            hr("MaterialCode") = "SK"
            hr("CompletionDate") = now.AddDays(1)
            h.Rows.Add(hr)

            Dim lt As DataTable = FakeLineTable()
            Dim lr As DataRow = lt.NewRow()
            lr("SeqNo") = 1
            lr("LocationCode") = "DB2N"
            lr("CompCode") = "DSB"
            lr("DamageCode") = "DT"
            lr("RepairCode") = "IT"
            lr("DamageType") = "DMG"
            lr("Party") = "O"
            lr("RepeatQty") = 1
            lr("Lenght") = 300D
            lr("Width") = 150D
            lr("Height") = 0D
            lr("UnitOfMeasure") = cfg.DefaultUom
            lr("Manhours") = 1.5D
            lr("Material") = 250D
            lr("LineNote") = "REGISTRATION SAMPLE LINE"
            lt.Rows.Add(lr)

            atts.Add(New KeyValuePair(Of String, Byte())(
                cfg.ResolveFileName("WESTIM", now, 1),
                cfg.Encoding().GetBytes(
                    MnREdi.BuildLine("WESTIM", MnREdiBuilder.HeaderValues(hr, lt, cfg, warn),
                                     cfg.PadTrailing) & cfg.NewLine)))

            atts.Add(New KeyValuePair(Of String, Byte())(
                cfg.ResolveFileName("WESTIMDT", now, 1),
                cfg.Encoding().GetBytes(
                    MnREdi.BuildLine("WESTIMDT", MnREdiBuilder.LineValues(hr, lr, cfg, 1, warn),
                                     cfg.PadTrailing) & cfg.NewLine)))

            atts.Add(New KeyValuePair(Of String, Byte())(
                cfg.ResolveFileName("GATEIN", now, 1),
                cfg.Encoding().GetBytes(
                    MnREdi.BuildLine("GATEIN", MnREdiBuilder.GateInValues(hr, cfg, warn),
                                     cfg.PadTrailing) & cfg.NewLine)))
        Catch ex As Exception
            buildErr = ex.Message
        End Try

        If buildErr.Length > 0 Then
            Fail("สร้างไฟล์ตัวอย่างไม่สำเร็จ: " & buildErr)
            Return
        End If

        ' ---- หัวเรื่องและเนื้อความตามข้อ 3 ของคู่มือ ----
        Dim subj As String = "ONE EDI Registration " & dep

        Dim body As String =
            "1. Company Name: " & company & vbCrLf &
            "2. Location Code: " & locCode & vbCrLf &
            "3. Preferred Vendor Code: " & venCode & vbCrLf &
            "4. Administrative Contact Email Address: " & cfg.AdminEmail & vbCrLf &
            "5. Data Upload Email Address: " & Dflt(cfg.UploadEmail, cfg.SenderEmail) & vbCrLf &
            "6. Report Recipients Email Address: " & cfg.ReportEmail & vbCrLf

        Dim err As String = MnRMail.Send(cfg, toAddr, subj, body, atts)

        Dim d As New Dictionary(Of String, Object)
        d("to") = toAddr
        d("from") = cfg.SenderEmail
        d("subject") = subj
        d("body") = body
        d("attachmentCount") = atts.Count
        Dim names As New List(Of String)
        For Each kv As KeyValuePair(Of String, Byte()) In atts
            names.Add(kv.Key)
        Next
        d("attachments") = names.ToArray()

        ' ช่องที่ยังว่างต้องบอก ไม่ใช่ส่งอีเมลที่มีข้อว่าง ๆ ไปให้ SeaOnline
        Dim blank As New List(Of String)
        If cfg.AdminEmail.Trim().Length = 0 Then blank.Add("ข้อ 4 Administrative Contact Email")
        If Dflt(cfg.UploadEmail, cfg.SenderEmail).Trim().Length = 0 Then blank.Add("ข้อ 5 Data Upload Email")
        If cfg.ReportEmail.Trim().Length = 0 Then blank.Add("ข้อ 6 Report Recipients Email")
        If venCode.Trim().Length = 0 Then blank.Add("ข้อ 3 Vendor Code")
        d("blank") = blank

        If err.Length = 0 Then
            MnRDb.Log("MAIL", "INFO", op, Nothing, Nothing,
                      "ส่งอีเมลลงทะเบียน EDI ถึง " & toAddr, _user, _src)
            Ok(d, "ส่งอีเมลลงทะเบียนถึง " & toAddr & " แล้ว (แนบ " & atts.Count.ToString() & " ไฟล์)")
        Else
            d("error") = err
            MnRDb.Log("MAIL", "ERROR", op, Nothing, Nothing,
                      "ส่งอีเมลลงทะเบียนไม่สำเร็จ: " & err, _user, _src)
            Fail("ส่งอีเมลไม่สำเร็จ: " & err, d)
        End If
    End Sub

    ' ========================================================================
    '  mail.photo — ส่งรูปของบรรทัดซ่อมหนึ่งบรรทัดทางอีเมล
    '
    '  คู่มือข้อ 4.1 (3): หนึ่งอีเมลต่อหนึ่งบรรทัด แนบ JPG ของบรรทัดนั้น
    '  หัวเรื่อง "รหัสผู้ขาย"-"เลขใบประเมิน"-"เลขบรรทัด"
    '  หัวเรื่องคือตัวจับคู่รูปกับบรรทัด ไม่ใช่ชื่อไฟล์ ผิดรูปแบบ = จับคู่ไม่ได้
    ' ========================================================================
    Private Sub MailPhoto()
        Dim b As Dictionary(Of String, Object) = ReadBody()
        Dim estNo As String = JS(b, "estimateNo").Trim()
        If estNo.Length = 0 Then estNo = S("estimateNo").Trim()
        If estNo.Length = 0 Then Fail("ไม่ได้ระบุเลขที่ EOR") : Return

        Dim seq As Integer = CInt(JD(b, "seq"))
        If seq <= 0 Then Integer.TryParse(S("seq"), seq)

        Dim hd As DataTable = MnRDb.Query(
            "SELECT TOP 1 RTRIM(ISNULL(OperatorCode,'')) AS Op FROM Report.dbo.EstimateH " &
            "WHERE RTRIM(EstimateNo) = @e", "@e", estNo)
        Dim op As String = If(hd.Rows.Count > 0, MnRDb.S(hd.Rows(0), "Op"), "ONE")
        If op.Length = 0 Then op = "ONE"
        Dim cfg As MnRCfg = MnRCfg.Load(op)

        Dim toAddr As String = JS(b, "to").Trim()
        If toAddr.Length = 0 Then toAddr = S("to").Trim()
        If toAddr.Length = 0 Then toAddr = Dflt(cfg.DataMailTo, cfg.UploadEmail)
        If toAddr.Length = 0 Then Fail("ไม่ได้ระบุอีเมลปลายทาง") : Return

        ' รูปป้าย CSC / หน้าตู้ มาก่อนรูปแผลเสมอ (เหมือนใน batch.mail)
        ' ติดไปกับบรรทัดที่ 1 ตามที่อีเมลตัวอย่างของ ONE บอกว่าใช้ 1 เป็นค่าตั้งต้น
        Dim names As New List(Of String)
        If seq <= 1 Then
            Dim hp As DataTable = MnRDb.Query(
                "SELECT TOP 1 ISNULL(PhotoFront,'') AS F, ISNULL(PhotoCsc,'') AS C " &
                "FROM Report.dbo.EstimateH WHERE RTRIM(EstimateNo) = @e", "@e", estNo)
            If hp.Rows.Count > 0 Then
                names.AddRange(SplitNames(MnRDb.S(hp.Rows(0), "F")))
                names.AddRange(SplitNames(MnRDb.S(hp.Rows(0), "C")))
            End If
        End If

        ' รูปของบรรทัดนี้ — ชื่อไฟล์เก็บเป็นรายการคั่นจุลภาคใน EstimateD.PhotoPath
        Dim raw As String = Convert.ToString(MnRDb.Scalar(
            "SELECT TOP 1 ISNULL(PhotoPath,'') FROM Report.dbo.EstimateD " &
            "WHERE RTRIM(EstimateNo) = @e AND SeqNo = @s", "@e", estNo, "@s", seq))
        For Each ln As String In SplitNames(raw)
            If Not names.Contains(ln) Then names.Add(ln)
        Next
        If names.Count = 0 Then
            Fail("บรรทัดที่ " & seq.ToString() & " ของใบ " & estNo & " ยังไม่มีรูปแนบ")
            Return
        End If

        Dim atts As New List(Of KeyValuePair(Of String, Byte()))
        Dim miss As New List(Of String)
        For Each n As String In names
            Dim fp As String = PhotoFullPath(estNo, n)
            If fp.Length = 0 OrElse Not IO.File.Exists(fp) Then miss.Add(n) : Continue For
            Try
                atts.Add(New KeyValuePair(Of String, Byte())(n, IO.File.ReadAllBytes(fp)))
            Catch ex As Exception
                miss.Add(n & " (" & ex.Message & ")")
            End Try
        Next
        If atts.Count = 0 Then
            Fail("อ่านไฟล์รูปไม่ได้เลย — " & String.Join(", ", miss.ToArray()))
            Return
        End If

        Dim subj As String = MnRMail.Subject(cfg.SubjectPhoto, cfg, "", estNo, seq, DateTime.Now)
        Dim body As String =
            "Estimate: " & estNo & vbCrLf &
            "Line item: " & seq.ToString(CultureInfo.InvariantCulture) & vbCrLf &
            "Photos: " & atts.Count.ToString(CultureInfo.InvariantCulture) & vbCrLf

        Dim err As String = MnRMail.Send(cfg, toAddr, subj, body, atts)

        Dim d As New Dictionary(Of String, Object)
        d("to") = toAddr
        d("from") = cfg.SenderEmail
        d("subject") = subj
        d("photoCount") = atts.Count
        d("skipped") = miss

        If err.Length = 0 Then
            MnRDb.Log("MAIL", "INFO", op, estNo, Nothing,
                      "ส่งรูปบรรทัด " & seq.ToString() & " จำนวน " & atts.Count.ToString() &
                      " รูป ถึง " & toAddr, _user, _src)
            Ok(d, "ส่งรูป " & atts.Count.ToString() & " รูปของบรรทัดที่ " & seq.ToString() & " แล้ว")
        Else
            d("error") = err
            MnRDb.Log("MAIL", "ERROR", op, estNo, Nothing,
                      "ส่งรูปไม่สำเร็จ: " & err, _user, _src)
            Fail("ส่งอีเมลไม่สำเร็จ: " & err, d)
        End If
    End Sub

    Private Sub Logs()
        Dim top As Integer = Num("top", 200)
        Dim lv As String = S("level").Trim().ToUpperInvariant()
        Ok(Rows(MnRDb.Query(
            "SELECT TOP (@top) * FROM Report.dbo.MnR_EdiLog " &
            "WHERE (@lv = '' OR Level = @lv) ORDER BY LogDate DESC", "@top", top, "@lv", lv)), "")
    End Sub

    ' ========================================================================
    '  WRITE — บันทึก EOR
    '  รับ JSON:  { "header": { ... }, "lines": [ { ... } ] }
    '  ไม่ส่ง header.EstimateNo มา = ใบใหม่ (ระบบออกเลขให้)
    '  บรรทัดถูกเขียนทับทั้งชุดทุกครั้ง (ลบของเดิมแล้ว insert ใหม่) เพราะหน้าคีย์
    '  ส่งมาทั้งใบอยู่แล้ว วิธีนี้ทำให้ลำดับ SeqNo ตรงกับที่เห็นบนจอเสมอ
    ' ========================================================================
    Private Sub EstSave()
        Dim postJson As Dictionary(Of String, Object) = ReadBody()
        If postJson Is Nothing OrElse Not postJson.ContainsKey("header") Then
            Fail("ต้องส่ง JSON { header, lines }")
            Return
        End If

        Dim hh As Dictionary(Of String, Object) = DirectCast(postJson("header"), Dictionary(Of String, Object))
        Dim ll As New List(Of Dictionary(Of String, Object))
        If postJson.ContainsKey("lines") AndAlso postJson("lines") IsNot Nothing Then
            For Each o As Object In DirectCast(postJson("lines"), Object())
                ll.Add(DirectCast(o, Dictionary(Of String, Object)))
            Next
        End If

        Dim op As String = JS(hh, "OperatorCode").ToUpperInvariant()
        If op.Length = 0 Then Fail("ไม่ได้ระบุสายเรือ (OperatorCode)") : Return
        Dim cfg As MnRCfg = MnRCfg.Load(op)

        Dim estNo As String = JS(hh, "EstimateNo").Trim()
        Dim isNew As Boolean = (estNo.Length = 0)
        Dim now As DateTime = DateTime.Now

        ' ==========================================================
        '  โหมดร่าง (draft)
        '
        '  คนสำรวจตู้เดินตรวจหน้างานแล้วคีย์เท่าที่เห็น บางช่องยังไม่รู้
        '  (รหัสซ่อม ชั่วโมง ค่าของ) ต้องกลับมาดูรายละเอียดอีกทีถึงจะเติมครบ
        '  ถ้าบังคับให้กรอกครบก่อนจึงบันทึกได้ เขาจะเสียงานที่คีย์ไปทั้งหมด
        '  หรือไม่ก็ใส่เลขมั่ว ๆ ไปก่อน ซึ่งแย่กว่าเพราะแยกไม่ออกว่าอันไหนจริง
        '
        '  ใบร่างเก็บด้วย EdiStatus = 'DRAFT' ซึ่งไม่เข้าคิวส่ง EDI
        '  (ดูเงื่อนไขที่ Batches/EdiBuild ซึ่งรับเฉพาะ NEW/QUEUED/REJECT)
        '  พอกลับมากด "บันทึก" ปกติแล้วข้อมูลครบ จะกลายเป็น NEW = ใบจริงที่ส่งได้
        ' ==========================================================
        Dim isDraft As Boolean = (JS(postJson, "draft").ToLowerInvariant() = "true")
        If Not isDraft AndAlso postJson.ContainsKey("draft") Then
            Try
                isDraft = Convert.ToBoolean(postJson("draft"))
            Catch
                isDraft = False
            End Try
        End If

        ' ใบที่ส่ง EDI ไปแล้วห้ามแก้ทับ — ต้องขึ้น revision ใหม่
        If Not isNew Then
            Dim cur As Object = MnRDb.Scalar(
                "SELECT ISNULL(EdiStatus,'NEW') FROM Report.dbo.EstimateH WHERE RTRIM(EstimateNo) = @e", "@e", estNo)
            Dim curSt As String = Convert.ToString(cur).Trim().ToUpperInvariant()

            ' ==========================================================
            '  ใบที่บันทึกจริงไปแล้ว ย้อนกลับไปเป็นร่างไม่ได้
            '
            '  ร่างแปลว่า "ยังคีย์ไม่เสร็จ ยังไม่พร้อมส่ง" พอบันทึกจริงครั้งหนึ่ง
            '  ใบนั้นเข้าสู่กระบวนการส่ง EDI แล้ว (สถานะ NEW หรือ QUEUED ขึ้นไป)
            '  ถ้าปล่อยให้กดบันทึกร่างทับได้ ใบที่เข้าคิวอยู่จะหลุดออกจากคิวเงียบ ๆ
            '  แล้วไม่มีใครรู้ว่าทำไมไม่ถูกส่ง
            '
            '  แก้ใบเดิมได้ตามปกติ — แค่ต้องกด "บันทึก" ซึ่งตรวจความครบถ้วนให้ด้วย
            ' ==========================================================
            If isDraft AndAlso curSt.Length > 0 AndAlso curSt <> "DRAFT" Then
                Fail("ใบ " & estNo & " บันทึกจริงไปแล้ว (สถานะ " & curSt & ") " &
                     "จึงเก็บเป็นร่างซ้ำไม่ได้ — แก้ข้อมูลแล้วกด ""บันทึก"" ได้เลย")
                Return
            End If

            If curSt = "SENT" OrElse curSt = "ACK" Then
                Fail("ใบ " & estNo & " ส่ง EDI ไปแล้ว (สถานะ " & curSt & ") แก้ทับไม่ได้ " &
                     "ให้เพิ่มเลข Revision แล้วบันทึกเป็นใบแก้ไข")
                Return
            End If
        End If

        If isNew Then estNo = MnREdiBuilder.NewEstimateNo(cfg, now)

        ' ---- คำนวณยอดจากบรรทัดที่ส่งมา ไม่เชื่อยอดที่ client คำนวณ ----
        Dim rate As Decimal = JD(hh, "Rate")
        If rate <= 0D Then rate = cfg.LabourRate
        Dim lTax As Decimal = JD(hh, "LabourTaxPct")
        If lTax <= 0D Then lTax = cfg.LabourTaxPct
        Dim mTax As Decimal = JD(hh, "MaterialTaxPct")
        If mTax <= 0D Then mTax = cfg.MaterialTaxPct

        Dim calcTbl As DataTable = LinesToTable(ll)
        Dim tot As MnRTotals = MnRCalc.Totals(calcTbl, rate, lTax, mTax)

        Dim conPfx As String = JS(hh, "ContainerPrefix").ToUpperInvariant()
        Dim conNo As String = JS(hh, "ContainerNo").ToUpperInvariant()
        ' เผื่อหน้าเว็บส่งเลขตู้มาเป็นก้อนเดียว 11 ตัวอักษร
        If conPfx.Length = 0 AndAlso conNo.Length >= 11 Then
            conPfx = conNo.Substring(0, 4)
            conNo = conNo.Substring(4)
        End If

        Using cn As New SqlClient.SqlConnection(MnRDb.ConnString)
            cn.Open()
            Using tran As SqlClient.SqlTransaction = cn.BeginTransaction()
                Try
                    ' ---- หัวใบ ----
                    Dim hSql As String
                    If isNew Then
                        hSql =
                            "INSERT INTO Report.dbo.EstimateH " &
                            " (EstimateNo, GateInNo, GateInDate, ContainerPrefix, ContainerNo, OperatorCode, EstimateDate, " &
                            "  RevisionNo, IsoSizeType, EquipType, TariffCode, CategoryCode, BuiltMMYY, CscReexam, " &
                            "  MaxGrossWeight, BaseCurrency, LabourTaxPct, MaterialTaxPct, VesselName, VoyageNo, " &
                            "  EstimateNote, OriginalEstimateNo, OriginalEstimateDate, OriginalAmount, " & RemarkCol() &
                            "  MachineryMaker, MachineryModel, Grading, CscNo, DppAmount, DppCurrency, " &
                            "  Carrier, MaterialCode, GateInType, OnHireAt, OnHireDate, OffHireAt, OffHireDate, " &
                            "  LatestEstimateDate, CompletionDate, " &
                            "  Rate, Manhour, HourAmount, MaterialAmount, " &
                            "  AmtDamage, AmtWearTear, AmtImproper, AmtCleaning, AmtTax, AmtTotal, " &
                            "  EdiStatus, SubCode, CreateUser, CreateDate, UpdateUser, UpdateDate, SourceApp) " &
                            "VALUES " &
                            " (@EstimateNo, @GateInNo, @GateInDate, @ContainerPrefix, @ContainerNo, @OperatorCode, @EstimateDate, " &
                            "  @RevisionNo, @IsoSizeType, @EquipType, @TariffCode, @CategoryCode, @BuiltMMYY, @CscReexam, " &
                            "  @MaxGrossWeight, @BaseCurrency, @LabourTaxPct, @MaterialTaxPct, @VesselName, @VoyageNo, " &
                            "  @EstimateNote, @OriginalEstimateNo, @OriginalEstimateDate, @OriginalAmount, " & RemarkVal() &
                            "  @MachineryMaker, @MachineryModel, @Grading, @CscNo, @DppAmount, @DppCurrency, " &
                            "  @Carrier, @MaterialCode, @GateInType, @OnHireAt, @OnHireDate, @OffHireAt, @OffHireDate, " &
                            "  @LatestEstimateDate, @CompletionDate, " &
                            "  @Rate, @Manhour, @HourAmount, @MaterialAmount, " &
                            "  @AmtDamage, @AmtWearTear, @AmtImproper, @AmtCleaning, @AmtTax, @AmtTotal, " &
                            "  @EdiStatus, @SubCode, @User, @Now, @User, @Now, @Src)"
                    Else
                        ' EdiStatus: ใบร่างยังเป็นร่างต่อไป ส่วนการกดบันทึกจริงจะปลดจากร่างเป็น NEW
                        ' สถานะที่เดินหน้าไปแล้ว (QUEUED / SENT / ACK / REJECT) ไม่แตะ
                        hSql =
                            "UPDATE Report.dbo.EstimateH SET " &
                            "  GateInNo = @GateInNo, GateInDate = @GateInDate, " &
                            "  ContainerPrefix = @ContainerPrefix, ContainerNo = @ContainerNo, " &
                            "  OperatorCode = @OperatorCode, EstimateDate = @EstimateDate, RevisionNo = @RevisionNo, " &
                            "  IsoSizeType = @IsoSizeType, EquipType = @EquipType, TariffCode = @TariffCode, " &
                            "  CategoryCode = @CategoryCode, BuiltMMYY = @BuiltMMYY, CscReexam = @CscReexam, " &
                            "  MaxGrossWeight = @MaxGrossWeight, BaseCurrency = @BaseCurrency, " &
                            "  LabourTaxPct = @LabourTaxPct, MaterialTaxPct = @MaterialTaxPct, " &
                            "  VesselName = @VesselName, VoyageNo = @VoyageNo, EstimateNote = @EstimateNote, " &
                            "  OriginalEstimateNo = @OriginalEstimateNo, OriginalEstimateDate = @OriginalEstimateDate, " &
                            "  OriginalAmount = @OriginalAmount, " & RemarkSet() &
                            "  MachineryMaker = @MachineryMaker, MachineryModel = @MachineryModel, " &
                            "  Grading = @Grading, CscNo = @CscNo, DppAmount = @DppAmount, " &
                            "  DppCurrency = @DppCurrency, Carrier = @Carrier, MaterialCode = @MaterialCode, " &
                            "  GateInType = @GateInType, OnHireAt = @OnHireAt, OnHireDate = @OnHireDate, " &
                            "  OffHireAt = @OffHireAt, OffHireDate = @OffHireDate, " &
                            "  LatestEstimateDate = @LatestEstimateDate, CompletionDate = @CompletionDate, " &
                            "  Rate = @Rate, Manhour = @Manhour, HourAmount = @HourAmount, MaterialAmount = @MaterialAmount, " &
                            "  AmtDamage = @AmtDamage, AmtWearTear = @AmtWearTear, AmtImproper = @AmtImproper, " &
                            "  AmtCleaning = @AmtCleaning, AmtTax = @AmtTax, AmtTotal = @AmtTotal, " &
                            "  UpdateUser = @User, UpdateDate = @Now, SourceApp = @Src, " &
                            "  EdiStatus = CASE WHEN @EdiStatus = 'DRAFT' THEN 'DRAFT' " &
                            "                   WHEN ISNULL(EdiStatus,'NEW') = 'DRAFT' THEN 'NEW' " &
                            "                   ELSE ISNULL(EdiStatus,'NEW') END " &
                            "WHERE RTRIM(EstimateNo) = @EstimateNo"
                    End If

                    ' @SubCode = เจ้าของใบ มาจาก session เท่านั้น ไม่รับจาก body
                    ' ถ้ารับจากฝั่งเบราว์เซอร์ ผู้ใช้จะปลอมเป็นผู้รับเหมารายอื่นได้
                    ' ใช้เฉพาะตอน INSERT — การแก้ใบเดิมไม่เปลี่ยนเจ้าของ
                    ' (⚠ คอมเมนต์ต้องอยู่นอกรายการอาร์กิวเมนต์ของ Bind)
                    Using cmd As New SqlClient.SqlCommand(hSql, cn, tran)
                        MnRDb.Bind(cmd,
                                "@EdiStatus", If(isDraft, "DRAFT", "NEW"),
                            "@SubCode", If(_subCode.Length = 0, CType(DBNull.Value, Object), CType(_subCode, Object)),
                            "@EstimateNo", estNo,
                            "@GateInNo", JS(hh, "GateInNo"),
                            "@GateInDate", JDateOrNull(hh, "GateInDate"),
                            "@ContainerPrefix", conPfx,
                            "@ContainerNo", conNo,
                            "@OperatorCode", op,
                            "@EstimateDate", JDate(hh, "EstimateDate", now),
                            "@RevisionNo", Dflt(JS(hh, "RevisionNo"), "0"),
                            "@IsoSizeType", JS(hh, "IsoSizeType"),
                            "@EquipType", Dflt(JS(hh, "EquipType"), "RG"),
                            "@TariffCode", Dflt(JS(hh, "TariffCode"), cfg.TariffCode),
                            "@CategoryCode", JS(hh, "CategoryCode"),
                            "@BuiltMMYY", JS(hh, "BuiltMMYY"),
                            "@CscReexam", Dflt(JS(hh, "CscReexam"), "ACEP"),
                            "@MaxGrossWeight", JD(hh, "MaxGrossWeight"),
                            "@BaseCurrency", Dflt(JS(hh, "BaseCurrency"), cfg.BaseCurrency),
                            "@LabourTaxPct", lTax,
                            "@MaterialTaxPct", mTax,
                            "@VesselName", JS(hh, "VesselName"),
                            "@VoyageNo", JS(hh, "VoyageNo"),
                            "@EstimateNote", JS(hh, "EstimateNote"),
                            "@OriginalEstimateNo", JS(hh, "OriginalEstimateNo"),
                            "@OriginalEstimateDate", JDateOrNull(hh, "OriginalEstimateDate"),
                            "@OriginalAmount", JD(hh, "OriginalAmount"),
                            "@Remark", JS(hh, "Remark"),
                            "@MachineryMaker", JS(hh, "MachineryMaker"),
                            "@MachineryModel", JS(hh, "MachineryModel"),
                            "@Grading", JS(hh, "Grading"),
                            "@CscNo", JS(hh, "CscNo"),
                            "@DppAmount", JD(hh, "DppAmount"),
                            "@DppCurrency", JS(hh, "DppCurrency"),
                            "@Carrier", JS(hh, "Carrier"),
                            "@MaterialCode", JS(hh, "MaterialCode"),
                            "@GateInType", JS(hh, "GateInType"),
                            "@OnHireAt", JS(hh, "OnHireAt"),
                            "@OnHireDate", JDateOrNull(hh, "OnHireDate"),
                            "@OffHireAt", JS(hh, "OffHireAt"),
                            "@OffHireDate", JDateOrNull(hh, "OffHireDate"),
                            "@LatestEstimateDate", JDateOrNull(hh, "LatestEstimateDate"),
                            "@CompletionDate", JDateOrNull(hh, "CompletionDate"),
                            "@Rate", rate,
                            "@Manhour", tot.Hours,
                            "@HourAmount", tot.Labour,
                            "@MaterialAmount", tot.Material,
                            "@AmtDamage", tot.Damage,
                            "@AmtWearTear", tot.WearTear,
                            "@AmtImproper", tot.Improper,
                            "@AmtCleaning", tot.Cleaning,
                            "@AmtTax", tot.Tax,
                            "@AmtTotal", tot.Total,
                            "@User", _user,
                            "@Now", now,
                            "@Src", _src)
                        If cmd.ExecuteNonQuery() = 0 AndAlso Not isNew Then
                            Throw New InvalidOperationException("ไม่พบEOR เลข " & estNo & " ที่จะแก้")
                        End If
                    End Using

                    ' ---- บรรทัดซ่อม: ลบทั้งชุดแล้วเขียนใหม่ ----
                    Using cmd As New SqlClient.SqlCommand(
                        "DELETE FROM Report.dbo.EstimateD WHERE RTRIM(EstimateNo) = @e", cn, tran)
                        cmd.Parameters.AddWithValue("@e", estNo)
                        cmd.ExecuteNonQuery()
                    End Using

                    Dim seq As Integer = 0
                    For Each d As Dictionary(Of String, Object) In ll
                        seq += 1
                        Dim rep As Integer = CInt(JD(d, "RepeatQty"))
                        If rep <= 0 Then rep = 1
                        Dim hrs As Decimal = JD(d, "Manhours")
                        Dim mat As Decimal = JD(d, "Material")
                        ' ⚠ Repeat ไม่เข้าสูตรคิดเงิน — ต้องตรงกับ MnRCalc.Totals
                        '   ตรวจกับใบจริงของ ONE แล้ว: Hour 0.25 Repeat 14 Rate 80 ออก Labour = 20
                        '   บรรทัดนี้ยังคูณ rep ค้างอยู่ตอนแก้สูตรรอบก่อน ทำให้ยอดรายบรรทัด
                        '   ที่เก็บลงตารางไม่ตรงกับยอดรวมที่หน้าจอกับ MnRCalc คำนวณ
                        Dim lineAmt As Decimal = MnRCalc.Round2(hrs * rate) + MnRCalc.Round2(mat)

                        ' EstimateD ของระบบเดิมมีคอลัมน์ NOT NULL ที่ไม่มีค่าตั้งต้นอยู่ 3 ตัว
                        ' คือ GateInNo, ContainerPrefix, ContainerNo ถ้าไม่ส่งไปจะได้
                        ' "Cannot insert the value NULL into column GateInNo" แล้วบันทึกไม่ผ่านทั้งใบ
                        ' ใช้เลข Gate-In ของหัวใบกับทุกบรรทัด เพราะทั้งใบเป็นตู้ใบเดียวกัน
                        ' เคสคีย์มือที่ Gate-In ยังไม่เข้าระบบจะได้ค่าว่าง ซึ่งผ่านเงื่อนไข NOT NULL
                        Const dSql As String =
                            "INSERT INTO Report.dbo.EstimateD " &
                            " (EstimateNo, GateInNo, ContainerPrefix, ContainerNo, SeqNo, LocationCode, CompCode, PartCode, DamageCode, RepairCode, " &
                            "  DamageType, Party, PartName, RepeatQty, Lenght, Width, Height, UnitOfMeasure, " &
                            "  Manhours, HoursCost, Material, Qty, LineAmount, LineNote, PhotoPath, " &
                            "  UpdateUser, UpdateDate) " &
                            "VALUES " &
                            " (@EstimateNo, @GateInNo, @ContainerPrefix, @ContainerNo, @SeqNo, @LocationCode, @CompCode, @PartCode, @DamageCode, @RepairCode, " &
                            "  @DamageType, @Party, @PartName, @RepeatQty, @Lenght, @Width, @Height, @UnitOfMeasure, " &
                            "  @Manhours, @HoursCost, @Material, @Qty, @LineAmount, @LineNote, @PhotoPath, " &
                            "  @User, @Now)"

                        Using cmd As New SqlClient.SqlCommand(dSql, cn, tran)
                            MnRDb.Bind(cmd,
                                "@EstimateNo", estNo,
                                "@GateInNo", JS(hh, "GateInNo"),
                                "@ContainerPrefix", JS(hh, "ContainerPrefix").ToUpperInvariant(),
                                "@ContainerNo", JS(hh, "ContainerNo"),
                                "@SeqNo", seq,
                                "@LocationCode", JS(d, "LocationCode").ToUpperInvariant(),
                                "@CompCode", JS(d, "CompCode").ToUpperInvariant(),
                                "@PartCode", JS(d, "PartCode").ToUpperInvariant(),
                                "@DamageCode", JS(d, "DamageCode").ToUpperInvariant(),
                                "@RepairCode", JS(d, "RepairCode").ToUpperInvariant(),
                                "@DamageType", Dflt(JS(d, "DamageType").ToUpperInvariant(), "DMG"),
                                "@Party", Dflt(JS(d, "Party").ToUpperInvariant(), "O"),
                                "@PartName", JS(d, "PartName"),
                                "@RepeatQty", rep,
                                "@Lenght", JD(d, "Lenght"),
                                "@Width", JD(d, "Width"),
                                "@Height", JD(d, "Height"),
                                "@UnitOfMeasure", Dflt(JS(d, "UnitOfMeasure").ToUpperInvariant(), cfg.DefaultUom),
                                "@Manhours", hrs,
                                "@HoursCost", MnRCalc.Round2(hrs * rate),
                                "@Material", mat,
                                "@Qty", rep,
                                "@LineAmount", lineAmt,
                                "@LineNote", JS(d, "LineNote"),
                                "@PhotoPath", JS(d, "PhotoPath"),
                                "@User", _user,
                                "@Now", now)
                            cmd.ExecuteNonQuery()
                        End Using
                    Next

                    tran.Commit()
                Catch
                    Try : tran.Rollback() : Catch : End Try
                    Throw
                End Try
            End Using
        End Using

        MnRDb.Log("SAVE", "INFO", op, estNo, Nothing,
                  If(isNew, "สร้างใบใหม่ ", "แก้ไขใบ ") & ll.Count.ToString() & " บรรทัด ยอด " &
                  tot.Total.ToString("N2", CultureInfo.InvariantCulture), _user, _src)

        ' เก็บราคาที่คีย์จริงกลับเข้าตารางราคา — นอก transaction โดยตั้งใจ
        ' ตารางราคาเป็นของเสริม ถ้าเขียนไม่สำเร็จต้องไม่ลากให้ใบที่บันทึกแล้วหายไปด้วย
        Try
            LearnTariff(op, JS(hh, "CategoryCode"), JS(hh, "IsoSizeType"), estNo, ll)
        Catch ex As Exception
            MnRDb.Log("TARIFF", "WARN", op, estNo, Nothing,
                      "อัปเดตตารางราคาไม่สำเร็จ: " & ex.Message, _user, _src)
        End Try

        ' ==========================================================
        '  กดบันทึก (ไม่ใช่ร่าง) แล้วข้อมูลครบ = เข้าคิวส่ง EDI ให้เลย
        '
        '  เดิมต้องกด "อนุมัติ" อีกทีซึ่งเป็นขั้นตอนที่ไม่ได้ตัดสินใจอะไรเพิ่ม
        '  เพราะเงื่อนไขการอนุมัติคือ "ข้อมูลครบ" ซึ่งตรวจไปแล้วตอนบันทึก
        '  ปุ่มที่กดแล้วได้ผลเหมือนเดิมทุกครั้ง มีไว้ก็แค่เพิ่มโอกาสลืมกด
        '
        '  ใบร่างไม่เข้าคิว และใบที่ยังกรอกไม่ครบก็ไม่เข้า (ค้างเป็น NEW)
        '  ใบที่เดินหน้าไปแล้ว (SENT/ACK) ไม่ถูกดึงกลับ
        ' ==========================================================
        Dim errs As List(Of String) = MnREdiBuilder.Validate(estNo)
        Dim queued As Boolean = False

        If Not isDraft AndAlso errs.Count = 0 Then
            MnRDb.Exec(
                "UPDATE Report.dbo.EstimateH SET Approve = 'Y', ApproveUser = @u, ApproveDate = GETDATE(), " &
                "  EdiStatus = CASE WHEN ISNULL(EdiStatus,'NEW') IN ('NEW','REJECT','DRAFT') " &
                "                   THEN 'QUEUED' ELSE ISNULL(EdiStatus,'NEW') END " &
                "WHERE RTRIM(EstimateNo) = @e", "@u", _user, "@e", estNo)
            MnRDb.Log("APPROVE", "INFO", op, estNo, Nothing, "เข้าคิวส่ง EDI อัตโนมัติตอนบันทึก", _user, _src)
            queued = True
        End If

        Dim res As New Dictionary(Of String, Object)
        res("estimateNo") = estNo
        res("isNew") = isNew
        res("lineCount") = ll.Count
        res("totals") = TotalsObj(tot)
        res("validation") = errs
        res("isDraft") = isDraft
        res("queued") = queued
        Ok(res, If(isDraft,
                   "บันทึกร่าง " & estNo & " แล้ว",
                   If(queued,
                      "บันทึก " & estNo & " แล้ว และเข้าคิวส่ง EDI เรียบร้อย",
                      "บันทึกใบ " & estNo & " แล้ว")))
    End Sub

    ' ====================================================================
    '  photo.upload — รับรูปจากหน้าคีย์
    '  POST { "estimateNo": "...", "kind": "FRONT|CSC|LINE", "seq": 1,
    '         "data": "data:image/jpeg;base64,..." }
    '
    '  เก็บเป็นไฟล์ใต้ share ของลาน ไม่เก็บลงฐานข้อมูล
    '  โครงโฟลเดอร์  <PhotoPath>\<เลขใบ>\  ชื่อไฟล์บอกเองว่าเป็นรูปอะไร
    '      FRONT.jpg        รูปหน้าตู้
    '      CSC.jpg          รูปป้าย CSC
    '      LINE_01.jpg      รูปแผลของบรรทัดที่ 1
    '  ใบเดียวถ่ายซ้ำได้ ไฟล์ชื่อเดิมถูกเขียนทับ ไม่สะสมขยะ
    '
    '  ย่อรูปก่อนเขียนลงดิสก์ — กล้องมือถือสมัยนี้ให้ไฟล์ 3-8 MB ต่อใบ
    '  ใบหนึ่งมี 20 แผลก็ 100 MB ต่อตู้ ซึ่งเกินจำเป็นมากสำหรับดูรอยเสียหาย
    ' ====================================================================
    ' รูปทุกใบถูกทำให้เป็นจตุรัส 400x400 เท่ากันหมด
    ' คุณภาพ 92 สูงกว่าค่าปกติ (75-85) เพราะ 400px เล็กอยู่แล้ว
    ' บีบแรงกว่านี้รอยร้าว/สนิมจะเละจนดูไม่ออกว่าเสียหายตรงไหน
    ' ไฟล์ที่ได้ประมาณ 40-70 KB ต่อใบ ซึ่งยังเล็กกว่าเดิมมาก
    Private Const PhotoSize As Integer = 400
    Private Const PhotoQuality As Long = 92L

    Private Sub PhotoUpload()
        Dim b As Dictionary(Of String, Object) = ReadBody()
        If b Is Nothing Then Fail("ต้องส่ง JSON") : Return

        Dim estNo As String = JS(b, "estimateNo").Trim()
        Dim kind As String = JS(b, "kind").Trim().ToUpperInvariant()
        Dim seq As Integer = CInt(JD(b, "seq"))
        Dim pkey As String = JS(b, "key")
        Dim raw As String = JS(b, "data")

        If estNo.Length = 0 Then Fail("ยังไม่มีเลขที่ EOR — บันทึกใบก่อนจึงจะแนบรูปได้") : Return
        If raw.Length = 0 Then Fail("ไม่มีข้อมูลรูป") : Return

        If kind <> "BOX" AndAlso kind <> "FRONT" AndAlso kind <> "CSC" AndAlso kind <> "LINE" Then
            Fail("ชนิดรูปไม่ถูกต้อง (ต้องเป็น BOX หรือ LINE)")
            Return
        End If
        ' มี key (ชื่อตามเนื้อหาแผล) ก็ไม่ต้องพึ่งเลขบรรทัดในการตั้งชื่อไฟล์
        ' แต่ยังต้องใช้ seq ไปอัปเดตคอลัมน์ PhotoPath ของแถวนั้นอยู่ดี
        If kind = "LINE" AndAlso (seq <= 0 OrElse seq > 999) Then
            Fail("เลขบรรทัดไม่ถูกต้อง")
            Return
        End If

        ' เลขใบที่เราออกเองเป็น A-Z 0-9 เท่านั้น กรองอีกชั้นกัน path แปลกปลอม
        Dim safeEst As String = Rx.Regex.Replace(estNo.ToUpperInvariant(), "[^A-Z0-9_-]", "")
        If safeEst.Length = 0 Then Fail("เลขที่ EOR ไม่ถูกต้อง") : Return

        Dim cfg As MnRCfg = MnRCfg.Load(
            Convert.ToString(MnRDb.Scalar(
                "SELECT TOP 1 RTRIM(ISNULL(OperatorCode,'')) FROM Report.dbo.EstimateH " &
                "WHERE RTRIM(EstimateNo) = @e", "@e", estNo)))

        Dim root As String = PhotoRoot(cfg)
        If root.Length = 0 Then
            Fail("ยังไม่ได้ตั้งโฟลเดอร์เก็บรูป — ตั้งที่หน้า ""ตั้งค่า EDI"" ช่อง PhotoPath")
            Return
        End If

        Dim bytes As Byte() = DecodeDataUrl(raw)
        If bytes Is Nothing OrElse bytes.Length = 0 Then Fail("อ่านข้อมูลรูปไม่ได้") : Return


        ' ── หาเลขลำดับรูปถัดไปของบรรทัดนี้ ──
        ' รูปตู้ (FRONT/CSC) มีอย่างละใบเดียว ถ่ายใหม่ = ทับของเดิม
        ' ส่วนรูปแผล เก็บสะสมได้หลายใบต่อบรรทัด จึงต้องหาเลขที่ยังว่างอยู่
        ' อ่านรายการเดิมจากตารางก่อน ไม่ใช่ไล่ดูไฟล์ในโฟลเดอร์ เพราะไฟล์ที่ถูกลบ
        ' จากตารางแล้วแต่ยังค้างบนดิสก์ ไม่ควรกันเลขลำดับไว้
        Dim existing As New List(Of String)
        If kind = "LINE" Then
            existing = SplitNames(Convert.ToString(MnRDb.Scalar(
                "SELECT TOP 1 ISNULL(PhotoPath,'') FROM Report.dbo.EstimateD " &
                "WHERE RTRIM(EstimateNo) = @e AND SeqNo = @s", "@e", estNo, "@s", seq)))
        ElseIf kind = "BOX" Then
            existing = SplitNames(Convert.ToString(MnRDb.Scalar(
                "SELECT TOP 1 ISNULL(PhotoFront,'') FROM Report.dbo.EstimateH " &
                "WHERE RTRIM(EstimateNo) = @e", "@e", estNo)))
        End If

        ' ====================================================================
        '  แต่ละบรรทัดต้องมีโฟลเดอร์ของตัวเอง ห้ามใช้ร่วมกัน
        '
        '  ปกติชื่อ LOC_CMP_DMG_RPR แยกบรรทัดออกจากกันได้อยู่แล้ว
        '  ยกเว้นกรณีเดียวคือ GRS ตำแหน่งเดียวกัน ซึ่งคู่มืออนุญาตให้คีย์
        '  หลายบรรทัดได้ (ข้อ 9) สองบรรทัดนั้นจะคิดชื่อได้เหมือนกันเป๊ะ
        '
        '  ไม่ใช้ราคาเป็นตัวแยก เพราะราคาแก้ได้ตลอด พอแก้ให้เท่ากันเมื่อไหร่
        '  สองบรรทัดจะชี้มาโฟลเดอร์เดียวกัน แล้วรูปเขียนทับกันหายถาวร
        '  ใช้เลขต่อท้าย _2 _3 แทน แล้ว "ตรึงไว้" ด้วยชื่อไฟล์ที่บันทึกไปแล้ว
        '  บรรทัดที่เคยได้ _2 จะได้ _2 ตลอดไป ไม่ว่าจะแก้ราคาหรือเรียงใหม่
        ' ====================================================================
        Dim useKey As String = SafeKey(pkey)
        If kind = "LINE" AndAlso useKey.Length > 0 Then
            ' 1) บรรทัดนี้เคยมีรูปแล้ว ใช้ชื่อเดิมของมันต่อ — ตรึงไม่ให้ย้ายโฟลเดอร์
            Dim ownKey As String = ""
            For Each en As String In existing
                Dim mm As Rx.Match = Rx.Regex.Match(en, "^(.+)_\d{2}\.jpg$", Rx.RegexOptions.IgnoreCase)
                If mm.Success Then ownKey = mm.Groups(1).Value : Exit For
            Next

            If ownKey.Length > 0 Then
                useKey = ownKey
            Else
                ' 2) ยังไม่มีรูป — หาชื่อที่ยังไม่มีบรรทัดอื่นในใบนี้จองไว้
                Dim taken As New List(Of String)
                Dim others As DataTable = MnRDb.Query(
                    "SELECT SeqNo, ISNULL(PhotoPath,'') AS P FROM Report.dbo.EstimateD " &
                    "WHERE RTRIM(EstimateNo) = @e AND SeqNo <> @s", "@e", estNo, "@s", seq)
                For Each orow As DataRow In others.Rows
                    For Each on_ As String In SplitNames(MnRDb.S(orow, "P"))
                        Dim m2 As Rx.Match = Rx.Regex.Match(on_, "^(.+)_\d{2}\.jpg$", Rx.RegexOptions.IgnoreCase)
                        If m2.Success AndAlso Not taken.Contains(m2.Groups(1).Value.ToUpperInvariant()) Then
                            taken.Add(m2.Groups(1).Value.ToUpperInvariant())
                        End If
                    Next
                Next

                Dim baseKey As String = useKey
                Dim n As Integer = 1
                Do While taken.Contains(useKey) AndAlso n < 50
                    n += 1
                    useKey = baseKey & "_" & n.ToString(CultureInfo.InvariantCulture)
                Loop
            End If
        End If

        Dim idx As Integer = 1
        If kind = "LINE" OrElse kind = "BOX" Then
            Do While idx <= 99 AndAlso existing.Contains(PhotoFileName(kind, seq, idx, useKey))
                idx += 1
            Loop
            If idx > 99 Then Fail("แนบรูปครบ 99 ใบแล้ว") : Return
        End If

        Dim fileName As String = PhotoFileName(kind, seq, idx, useKey)
        If fileName.Length = 0 Then Fail("ชื่อไฟล์รูปไม่ถูกต้อง") : Return

        ' ใช้ PhotoFullPath ตัวเดียวกับตอนอ่าน เพื่อไม่ให้ที่เขียนกับที่อ่านหลุดกัน
        ' (เคยพลาดมาแล้วตอนเพิ่มโฟลเดอร์ย่อย — เขียนที่ใหม่แต่ยังอ่านที่เก่า)
        Dim full As String = PhotoFullPath(estNo, fileName)
        If full.Length = 0 Then Fail("หาที่เก็บรูปไม่เจอ") : Return
        Dim subDir As String = IO.Path.GetDirectoryName(full)
        Dim savedBytes As Integer

        Try
            ' CreateDirectory สร้างชั้นกลางให้เองอยู่แล้ว จึงสั่งทีเดียวถึงโฟลเดอร์ย่อย
            If Not IO.Directory.Exists(subDir) Then IO.Directory.CreateDirectory(subDir)
            savedBytes = SaveResized(bytes, full)
        Catch ex As Exception
            MnRDb.Log("PHOTO", "ERROR", cfg.OperatorCode, estNo, Nothing,
                      "เขียนรูปไม่สำเร็จ " & full & " : " & ex.Message, _user, _src)
            Fail("บันทึกรูปไม่สำเร็จ: " & ex.Message)
            Return
        End Try

        ' จำ path ไว้ที่ใบ/บรรทัด เพื่อให้เปิดใบเดิมมาแล้วรู้ว่ามีรูปอยู่
        If kind = "BOX" Then
            ' ต่อท้ายรายการเดิม ไม่ทับ — ตู้ใบหนึ่งถ่ายได้หลายมุม
            If Not existing.Contains(fileName) Then existing.Add(fileName)
            MnRDb.Exec("UPDATE Report.dbo.EstimateH SET PhotoFront = @p WHERE RTRIM(EstimateNo) = @e",
                       "@p", String.Join(",", existing.ToArray()), "@e", estNo)
        ElseIf kind = "FRONT" Then
            MnRDb.Exec("UPDATE Report.dbo.EstimateH SET PhotoFront = @p WHERE RTRIM(EstimateNo) = @e",
                       "@p", full, "@e", estNo)
        ElseIf kind = "CSC" Then
            MnRDb.Exec("UPDATE Report.dbo.EstimateH SET PhotoCsc = @p WHERE RTRIM(EstimateNo) = @e",
                       "@p", full, "@e", estNo)
        Else
            ' ต่อท้ายรายการเดิม ไม่ทับ — บรรทัดหนึ่งมีได้หลายรูป
            If Not existing.Contains(fileName) Then existing.Add(fileName)
            MnRDb.Exec("UPDATE Report.dbo.EstimateD SET PhotoPath = @p " &
                       "WHERE RTRIM(EstimateNo) = @e AND SeqNo = @s",
                       "@p", String.Join(",", existing.ToArray()), "@e", estNo, "@s", seq)
        End If

        MnRDb.Log("PHOTO", "INFO", cfg.OperatorCode, estNo, Nothing,
                  kind & " " & fileName & " " & savedBytes.ToString() & " ไบต์", _user, _src)

        Dim d As New Dictionary(Of String, Object)
        d("fileName") = fileName
        d("names") = existing.ToArray()
        d("path") = full
        d("bytes") = savedBytes
        d("url") = PhotoUrl(cfg, safeEst, fileName)
        Ok(d, "แนบรูปแล้ว")
    End Sub

    ' ===========================================================================
    '  photo.view — ส่งไฟล์รูปออกมาให้เบราว์เซอร์เปิดดู
    '
    '  รูปเก็บอยู่บน share ของลาน ไม่ได้อยู่ใต้ wwwroot เบราว์เซอร์จึงเปิดตรง ๆ ไม่ได้
    '  (PhotoUrlBase ตั้งได้ก็จริง แต่ลานยังไม่ได้เปิด share ให้เป็น URL)
    '  จึงให้ API อ่านไฟล์ส่งออกมาแทน ได้สิทธิ์เดียวกับคนที่ login อยู่โดยอัตโนมัติ
    '
    '  ชื่อไฟล์ประกอบจาก kind/seq ที่ฝั่งนี้เอง ไม่รับ path จากผู้เรียก
    '  และเลขใบถูกกรองเหลือ A-Z 0-9 _ - เท่านั้น จึงออกนอกโฟลเดอร์ไม่ได้
    ' ===========================================================================
    Private Sub PhotoView()
        Dim estNo As String = S("estimateNo").Trim()
        Dim fileName As String = SafeFileName(S("name"))
        If fileName.Length = 0 Then Fail("ชื่อไฟล์รูปไม่ถูกต้อง") : Return

        Dim full As String = PhotoFullPath(estNo, fileName)
        If full.Length = 0 Then Fail("หาที่เก็บรูปไม่เจอ") : Return

        If Not IO.File.Exists(full) Then
            _ctx.Response.StatusCode = 404
            Fail("ไม่พบไฟล์รูป")
            Return
        End If

        Dim bytes As Byte()
        Try
            bytes = IO.File.ReadAllBytes(full)
        Catch ex As Exception
            Fail("อ่านไฟล์รูปไม่ได้: " & ex.Message)
            Return
        End Try

        ' ไม่ใช่ JSON แล้ว — เปลี่ยนชนิดเนื้อหาก่อนเขียนออก
        _ctx.Response.ClearContent()
        _ctx.Response.ContentType = "image/jpeg"
        _ctx.Response.AddHeader("Content-Length", bytes.Length.ToString(CultureInfo.InvariantCulture))
        ' รูปทับชื่อไฟล์เดิมได้ จึงห้ามแคช ไม่งั้นจะเห็นรูปเก่าค้าง
        _ctx.Response.Cache.SetCacheability(HttpCacheability.NoCache)
        _ctx.Response.BinaryWrite(bytes)
        ' ห้ามใช้ Response.End() ตรงนี้ — มันโยน ThreadAbortException ซึ่ง Catch
        ' ด้านนอกจะจับแล้วตั้งสถานะเป็น 500 ทั้งที่รูปถูกส่งออกไปครบแล้ว
        ' เบราว์เซอร์ได้ไฟล์ภาพมาพร้อมสถานะ 500 ซึ่ง <img> บางตัวไม่ยอมแสดง
        _ctx.ApplicationInstance.CompleteRequest()
    End Sub
    ' ===========================================================================
    '  photo.delete — ลบรูปทิ้ง ทั้งไฟล์และ path ที่จำไว้ในตาราง
    '  ลบไฟล์ไม่สำเร็จ (ถูกเปิดค้าง/สิทธิ์ไม่พอ) ยังล้าง path ในตารางให้
    '  เพราะสิ่งที่ผู้ใช้ต้องการคือ "ใบนี้ไม่มีรูปนี้แล้ว" ไม่ใช่การจัดการไฟล์
    ' ===========================================================================
    Private Sub PhotoDelete()
        Dim b As Dictionary(Of String, Object) = ReadBody()
        If b Is Nothing Then Fail("ต้องส่ง JSON") : Return

        Dim estNo As String = JS(b, "estimateNo").Trim()
        Dim kind As String = JS(b, "kind").Trim().ToUpperInvariant()
        Dim seq As Integer = CInt(JD(b, "seq"))
        Dim fileName As String = SafeFileName(JS(b, "name"))
        If fileName.Length = 0 Then Fail("ชื่อไฟล์รูปไม่ถูกต้อง") : Return

        Dim full As String = PhotoFullPath(estNo, fileName)
        Dim removed As Boolean = False
        If full.Length > 0 Then
            Try
                If IO.File.Exists(full) Then
                    IO.File.Delete(full)
                    removed = True
                End If
            Catch ex As Exception
                MnRDb.Log("PHOTO", "WARN", "", estNo, Nothing,
                          "ลบไฟล์ไม่สำเร็จ " & full & " : " & ex.Message, _user, _src)
            End Try
        End If

        ' ลบไฟล์ไม่สำเร็จก็ยังตัดชื่อออกจากตาราง เพราะสิ่งที่ผู้ใช้สั่งคือ
        ' "ใบนี้ไม่เอารูปนี้แล้ว" ไม่ใช่การจัดการไฟล์บนดิสก์
        If kind = "BOX" Then
            Dim bn As List(Of String) = SplitNames(Convert.ToString(MnRDb.Scalar(
                "SELECT TOP 1 ISNULL(PhotoFront,'') FROM Report.dbo.EstimateH " &
                "WHERE RTRIM(EstimateNo) = @e", "@e", estNo)))
            bn.Remove(fileName)
            MnRDb.Exec("UPDATE Report.dbo.EstimateH SET PhotoFront = @p WHERE RTRIM(EstimateNo) = @e",
                       "@p", String.Join(",", bn.ToArray()), "@e", estNo)
        ElseIf kind = "FRONT" Then
            MnRDb.Exec("UPDATE Report.dbo.EstimateH SET PhotoFront = '' WHERE RTRIM(EstimateNo) = @e", "@e", estNo)
        ElseIf kind = "CSC" Then
            MnRDb.Exec("UPDATE Report.dbo.EstimateH SET PhotoCsc = '' WHERE RTRIM(EstimateNo) = @e", "@e", estNo)
        Else
            Dim names As List(Of String) = SplitNames(Convert.ToString(MnRDb.Scalar(
                "SELECT TOP 1 ISNULL(PhotoPath,'') FROM Report.dbo.EstimateD " &
                "WHERE RTRIM(EstimateNo) = @e AND SeqNo = @s", "@e", estNo, "@s", seq)))
            names.Remove(fileName)
            MnRDb.Exec("UPDATE Report.dbo.EstimateD SET PhotoPath = @p " &
                       "WHERE RTRIM(EstimateNo) = @e AND SeqNo = @s",
                       "@p", String.Join(",", names.ToArray()), "@e", estNo, "@s", seq)
        End If

        MnRDb.Log("PHOTO", "INFO", "", estNo, Nothing, "ลบรูป " & fileName, _user, _src)

        Dim d As New Dictionary(Of String, Object)
        d("fileDeleted") = removed
        Ok(d, "ลบรูปแล้ว")
    End Sub
    ' ===========================================================================
    '  ชื่อไฟล์รูป — ประกอบจากฝั่งเซิร์ฟเวอร์เสมอ ไม่เคยรับ path จากผู้เรียก
    '
    '  หนึ่งบรรทัดซ่อมมีได้หลายรูป (รอยร้าวใบเดียวมักต้องถ่ายทั้งใกล้และไกล)
    '  จึงต่อท้ายด้วยลำดับรูป  LINE_007_02.jpg
    '  ไฟล์แบบเก่า LINE_007.jpg ยังอ่านได้ ถือเป็นรูปที่ 1 ของบรรทัดนั้น
    ' ===========================================================================
    ' สร้างรายการค่าสำหรับ IN (...) จากเลข batch
    ' เลข batch ออกโดยระบบเอง (รูปแบบ REC-yyyyMMdd-nnnn) จึงกรองเหลือ A-Z 0-9 _ -
    ' ได้โดยไม่เสียความหมาย และกัน SQL injection ไปในตัว
    Private Shared Function InList(vals As List(Of String)) As String
        Dim parts As New List(Of String)
        For Each v As String In vals
            Dim s2 As String = Rx.Regex.Replace(v.ToUpperInvariant(), "[^A-Z0-9_-]", "")
            If s2.Length > 0 Then parts.Add("'" & s2 & "'")
        Next
        If parts.Count = 0 Then Return "''"
        Return String.Join(",", parts.ToArray())
    End Function

    Private Shared Function PhotoFileName(kind As String, seq As Integer, idx As Integer,
                                          Optional key As String = "") As String
        Select Case kind
            ' รูปตู้ — ไม่จำกัดจำนวน เก็บเป็นรายชื่อไฟล์ใน EstimateH.PhotoFront
            ' เดิมมีช่องตายตัวแค่ FRONT กับ CSC ซึ่งไม่พอ: ตู้ใบหนึ่งอาจต้องถ่าย
            ' ทั้งสี่ด้าน หลังคา พื้น และป้าย CSC
            Case "BOX"
                If idx < 1 Then idx = 1
                If idx > 99 Then Return ""
                Return "BOX_" & idx.ToString("00", CultureInfo.InvariantCulture) & ".jpg"
            ' สองชนิดนี้เก็บไว้อ่านใบเก่าที่บันทึกก่อนเปลี่ยนมาเป็น BOX
            Case "FRONT" : Return "FRONT.jpg"
            Case "CSC"   : Return "CSC.jpg"
            Case "LINE"
                If idx < 1 Then idx = 1
                If idx > 99 Then Return ""
                ' ชื่อตามเนื้อหาของแผล (LOC_CMP_DMG_RPR) ถ้าผู้เรียกส่งมา
                ' ไม่ส่งมาค่อยถอยไปใช้เลขบรรทัดแบบเดิม
                Dim k As String = SafeKey(key)
                If k.Length > 0 Then
                    Return k & "_" & idx.ToString("00", CultureInfo.InvariantCulture) & ".jpg"
                End If
                If seq <= 0 OrElse seq > 999 Then Return ""
                Return "LINE_" & seq.ToString("000", CultureInfo.InvariantCulture) &
                       "_" & idx.ToString("00", CultureInfo.InvariantCulture) & ".jpg"
        End Select
        Return ""
    End Function

    ' ========================================================================
    '  กุญแจชื่อไฟล์รูปของบรรทัดซ่อม
    '
    '  รูปแบบ  LOC_CMP_DMG_RPR            เช่น BL1N_FPP_BR_SN
    '          LOC_CMP_DMG_RPR_ราคา        เมื่อสี่รหัสซ้ำกับบรรทัดอื่นในใบเดียวกัน
    '
    '  ทำไมไม่ใช้เลขบรรทัด: เลขบรรทัดเปลี่ยนได้เมื่อกด "เรียงลำดับ" หรือลบแถว
    '  โฟลเดอร์ LINE_001 จึงกลายเป็นของอีกแผลหนึ่งโดยที่ไฟล์ไม่ได้ย้าย
    '  ระบบไม่พัง (ยึดชื่อไฟล์จากคอลัมน์ PhotoPath) แต่คนที่เปิดแชร์ดูจะสับสน
    '  ชื่อที่มาจากเนื้อหาของแผลจะติดไปกับแผลเสมอ ไม่ว่าจะเรียงใหม่กี่ครั้ง
    '
    '  ค่าที่รับมาจากฝั่งเบราว์เซอร์ ต้องกรองให้เหลือเฉพาะ A-Z 0-9 และ _
    '  ก่อนเอาไปประกอบเป็นพาธเสมอ ไม่งั้นเปิดช่องให้พาออกนอกโฟลเดอร์ได้
    ' ========================================================================
    Private Shared Function SafeKey(key As String) As String
        Dim k As String = (key & "").Trim().ToUpperInvariant()
        If k.Length = 0 Then Return ""
        k = Rx.Regex.Replace(k, "[^A-Z0-9_]", "")
        k = Rx.Regex.Replace(k, "_{2,}", "_").Trim("_"c)
        If k.Length = 0 OrElse k.Length > 40 Then Return ""
        ' ต้องมีอย่างน้อย 4 ท่อน (ตำแหน่ง ชิ้นส่วน ความเสียหาย วิธีซ่อม)
        ' และห้ามขึ้นต้นด้วย LINE_ เพราะจะไปชนกับรูปแบบเดิม
        If k.StartsWith("LINE_") Then Return ""
        If k.Split("_"c).Length < 4 Then Return ""
        Return k
    End Function

    ' ชื่อไฟล์ที่ผู้เรียกส่งมาต้องตรงรูปแบบที่เราออกเองเป๊ะ ๆ
    ' ไม่ตรง = ถูกแก้มา ปฏิเสธทิ้งไปเลย ไม่พยายามซ่อมให้
    Private Shared Function SafeFileName(name As String) As String
        Dim n As String = (name & "").Trim()
        If Rx.Regex.IsMatch(n, "^(FRONT|CSC)\.jpg$") Then Return n
        If Rx.Regex.IsMatch(n, "^BOX_\d{2}\.jpg$") Then Return n
        If Rx.Regex.IsMatch(n, "^LINE_\d{3}(_\d{2})?\.jpg$") Then Return n
        ' ชื่อตามเนื้อหาของแผล — LOC_CMP_DMG_RPR[_ราคา]_ลำดับรูป.jpg
        ' อย่างน้อย 4 ท่อนแรกเป็นรหัส A-Z 0-9 แล้วปิดท้ายด้วยเลขลำดับรูป 2 หลัก
        If Rx.Regex.IsMatch(n, "^[A-Z0-9]{1,6}(_[A-Z0-9]{1,8}){3,4}_\d{2}\.jpg$") Then Return n
        Return ""
    End Function

    ' ===========================================================================
    '  โฟลเดอร์ย่อยของรูป
    '
    '  เดิมกองรวมกันในโฟลเดอร์ของใบเดียว ตู้ที่มี 10 บรรทัด บรรทัดละ 5 รูป
    '  จะได้ 50 ไฟล์เรียงกันเป็นพรืด หาว่ารูปไหนของแผลไหนต้องไล่อ่านชื่อทีละไฟล์
    '
    '  แยกเป็นโฟลเดอร์ย่อยตามสิ่งที่รูปนั้นเป็น:
    '      CSCPLATE\   รูปตู้และป้าย CSC
    '      LINE_001\   รูปของบรรทัดซ่อมที่ 1
    '      LINE_002\   รูปของบรรทัดซ่อมที่ 2
    '
    '  ชื่อไฟล์ไม่เปลี่ยน โฟลเดอร์จึงคิดจากชื่อไฟล์ได้เลย ไม่ต้องเก็บ path ลงตาราง
    '  และไม่ต้องแก้ข้อมูลเดิม — ไฟล์เก่าที่ยังอยู่ชั้นนอกก็ยังเปิดได้
    '  (ดู PhotoFullPath ที่ถอยไปหาที่เดิมถ้าในโฟลเดอร์ย่อยไม่มี)
    ' ===========================================================================
    Private Shared Function PhotoSubDir(fileName As String) As String
        Dim n As String = (fileName & "").ToUpperInvariant()
        ' รูปของบรรทัดซ่อม = ตัด "_ลำดับรูป.jpg" ท้ายออก ที่เหลือคือชื่อโฟลเดอร์
        '   LINE_001_01.jpg        -> LINE_001        (ชื่อเดิม ยังใช้ได้)
        '   BL1N_FPP_BR_SN_01.jpg  -> BL1N_FPP_BR_SN  (ชื่อใหม่ตามเนื้อหาแผล)
        ' กฎเดียวครอบคลุมทั้งสองแบบ จึงไม่ต้องแยกทางเดินให้หลุดกันทีหลัง
        Dim m As Rx.Match = Rx.Regex.Match(n, "^(.+)_\d{2}\.JPG$", Rx.RegexOptions.IgnoreCase)
        If m.Success AndAlso Not n.StartsWith("BOX_") Then Return m.Groups(1).Value
        If n.StartsWith("LINE_") AndAlso n.Length >= 8 Then Return n.Substring(0, 8)
        Return "CSCPLATE"
    End Function

    ' รายชื่อไฟล์ของบรรทัด เก็บเป็น "a.jpg,b.jpg" ในคอลัมน์ PhotoPath เดิม
    ' ชื่อไฟล์ยาว ~15 ตัว คอลัมน์ nvarchar(300) จึงเก็บได้ราว 19 รูปต่อบรรทัด
    ' พอกับงานจริง และไม่ต้องแก้โครงตาราง = ไม่ต้องให้ใครไปรัน migration ก่อนใช้
    ' ค่าที่บันทึกไว้แต่เดิมเป็น path เต็ม — ตัดเอาเฉพาะชื่อไฟล์ท้ายสุด
    Private Shared Function SplitNames(raw As String) As List(Of String)
        Dim outp As New List(Of String)
        For Each part As String In (raw & "").Split(","c)
            Dim s As String = part.Trim()
            If s.Length = 0 Then Continue For
            Dim k As Integer = s.LastIndexOfAny(New Char() {"\"c, "/"c})
            If k >= 0 Then s = s.Substring(k + 1)
            s = SafeFileName(s)
            If s.Length > 0 AndAlso Not outp.Contains(s) Then outp.Add(s)
        Next
        Return outp
    End Function

    ' ===========================================================================
    '  ที่อยู่ของไฟล์รูป
    '
    '      <root>\yyyy-MM-dd\<เลขตู้>\<เลขใบ>\<โฟลเดอร์ย่อย>\<ชื่อไฟล์>
    '
    '  เช่น  \\krc-nt1\EIR\MnR\2026-12-05\FFAU6399009\THLCHKRCA00003\LINE_001\LINE_001_01.jpg
    '
    '  ทำไมต้องมีชั้นวันที่
    '    โฟลเดอร์เดียวที่มีทุกใบจะโตขึ้นเรื่อย ๆ จนเปิดดูด้วย File Explorer ไม่ไหว
    '    (ลานออกใบหลายสิบใบต่อวัน ปีหนึ่งเป็นหมื่นโฟลเดอร์) แบ่งตามวันแล้วหาของ
    '    ย้อนหลังได้จากวันที่ซึ่งเป็นสิ่งที่คนจำได้จริง
    '
    '  ทำไมต้องมีชั้นเลขตู้
    '    เวลาสายเรือทักมาเรื่องตู้ใบหนึ่ง คนหาจะถือเลขตู้มา ไม่ได้ถือเลขใบประเมิน
    '
    '  ใช้ "วันที่ของใบประเมิน" ไม่ใช่วันที่วันนี้ — ไม่งั้นรูปที่แนบเพิ่มทีหลัง
    '  จะไปอยู่คนละวันกับรูปชุดแรกของใบเดียวกัน
    '
    '  ไฟล์เก่าที่อยู่ที่เดิมยังเปิดได้ ไล่หาถอยหลังให้ 3 แบบ (ดูท้ายฟังก์ชัน)
    ' ===========================================================================
    Private Function PhotoFullPath(estNo As String, fileName As String) As String
        Dim safeEst As String = Rx.Regex.Replace(estNo.ToUpperInvariant(), "[^A-Z0-9_-]", "")
        If safeEst.Length = 0 Then Return ""

        Dim hd As DataTable = MnRDb.Query(
            "SELECT TOP 1 RTRIM(ISNULL(OperatorCode,'')) AS Op, " &
            "       RTRIM(ISNULL(ContainerPrefix,'')) + RTRIM(ISNULL(ContainerNo,'')) AS Con, " &
            "       EstimateDate, CreateDate " &
            "FROM Report.dbo.EstimateH WHERE RTRIM(EstimateNo) = @e", "@e", estNo)

        Dim op As String = "", con As String = ""
        Dim dt As DateTime = DateTime.Today
        If hd IsNot Nothing AndAlso hd.Rows.Count > 0 Then
            Dim r As DataRow = hd.Rows(0)
            op = MnRDb.S(r, "Op")
            con = MnRDb.S(r, "Con")
            If Not IsDBNull(r("EstimateDate")) AndAlso r("EstimateDate") IsNot Nothing Then
                dt = Convert.ToDateTime(r("EstimateDate"))
            ElseIf Not IsDBNull(r("CreateDate")) AndAlso r("CreateDate") IsNot Nothing Then
                dt = Convert.ToDateTime(r("CreateDate"))
            End If
        End If

        ' หาแถวใบไม่เจอ (ใบถูกลบ หรือยังไม่ได้บันทึก) ก็ยังต้องเปิดรูปที่มีอยู่ได้
        ' ตกลงมาใช้ค่าตั้งของสายเรือตั้งต้นเพื่อให้รู้ที่เก็บรูป
        ' ไม่งั้นรูปที่อัปโหลดไว้แล้วจะกลายเป็น "หาที่เก็บรูปไม่เจอ" ทั้งที่ไฟล์อยู่ครบ
        If op.Length = 0 Then op = "ONE"

        Dim cfg As MnRCfg = MnRCfg.Load(op)
        Dim root As String = PhotoRoot(cfg)
        If root.Length = 0 Then Return ""

        ' ชื่อโฟลเดอร์ต้องปลอดอักขระที่ Windows ใช้ไม่ได้ และห้ามให้ค่าจาก DB
        ' พาออกนอกรากได้ จึงกรองเหลือ A-Z 0-9 เหมือนที่ทำกับเลขใบ
        Dim safeCon As String = Rx.Regex.Replace(con.ToUpperInvariant(), "[^A-Z0-9]", "")
        If safeCon.Length = 0 Then safeCon = "NOCONTAINER"
        Dim day As String = dt.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture)

        Dim estDir As String = IO.Path.Combine(
            IO.Path.Combine(IO.Path.Combine(root, day), safeCon), safeEst)
        Dim subPath As String = IO.Path.Combine(IO.Path.Combine(estDir, PhotoSubDir(fileName)), fileName)
        If IO.File.Exists(subPath) Then Return subPath

        ' ── ถอยหลังไปหาที่เก็บแบบเก่า ──
        ' 1) <root>\<เลขใบ>\<โฟลเดอร์ย่อย>\   ตอนที่เพิ่งแยกโฟลเดอร์ย่อยแต่ยังไม่มีชั้นวันที่
        ' 2) <root>\<เลขใบ>\                  ตอนที่ยังกองรวมกันหมด
        ' ไม่ย้ายไฟล์ให้เอง เพราะการย้ายไฟล์บนแชร์งานจริงควรเป็นสิ่งที่คนสั่งเอง
        ' (มีสคริปต์ move-photos-to-subfolders.ps1 ไว้ให้)
        Dim legacyEst As String = IO.Path.Combine(root, safeEst)
        Dim legacySub As String = IO.Path.Combine(IO.Path.Combine(legacyEst, PhotoSubDir(fileName)), fileName)
        If IO.File.Exists(legacySub) Then Return legacySub

        Dim legacyFlat As String = IO.Path.Combine(legacyEst, fileName)
        If IO.File.Exists(legacyFlat) Then Return legacyFlat

        ' ไม่เจอที่ไหนเลย — คืนที่อยู่แบบใหม่ ให้ผู้เรียกไปเจอ 404 เอง
        Return subPath
    End Function
    ' ===========================================================================
    '  EstimateH.Remark — หมายเหตุภายใน
    '
    '  คอลัมน์นี้เพิ่งถูกเพิ่มใน MnR_Schema.sql  เครื่องที่ยังไม่ได้รันสคีมารุ่นใหม่
    '  จะยังไม่มีคอลัมน์ แล้วการบันทึกใบจะล้มทั้งใบด้วย
    '  "Invalid column name 'Remark'" ซึ่งไม่คุ้มเลย เพราะเป็นแค่ช่องหมายเหตุ
    '  ที่ไม่ได้ส่งออก EDI
    '
    '  จึงตรวจครั้งเดียวตอนเริ่มว่ามีคอลัมน์ไหม ไม่มีก็ข้ามช่องนี้ไป
    '  บันทึกส่วนที่เหลือได้ตามปกติ แล้วค่อยได้ช่องนี้คืนเมื่อรันสคีมา
    ' ===========================================================================
    Private Shared _hasRemark As Integer = -1   ' -1 = ยังไม่ได้ตรวจ

    Private Shared Function HasRemark() As Boolean
        If _hasRemark < 0 Then
            Try
                Dim v As Object = MnRDb.Scalar("SELECT COL_LENGTH('Report.dbo.EstimateH','Remark')")
                _hasRemark = If(v Is Nothing OrElse v Is DBNull.Value, 0, 1)
            Catch
                _hasRemark = 0
            End Try
        End If
        Return (_hasRemark = 1)
    End Function

    Private Shared Function RemarkCol() As String
        Return If(HasRemark(), "Remark, ", "")
    End Function

    Private Shared Function RemarkVal() As String
        Return If(HasRemark(), "@Remark, ", "")
    End Function

    Private Shared Function RemarkSet() As String
        Return If(HasRemark(), "Remark = @Remark, ", "")
    End Function
    Private Function PhotoRoot(cfg As MnRCfg) As String
        Dim p As String = Convert.ToString(MnRDb.Scalar(
            "SELECT TOP 1 ISNULL(PhotoPath,'') FROM Report.dbo.MnR_EdiConfig WHERE OperatorCode = @op",
            "@op", cfg.OperatorCode)).Trim()
        Return p
    End Function

    Private Function PhotoUrl(cfg As MnRCfg, est As String, fileName As String) As String
        Dim b As String = Convert.ToString(MnRDb.Scalar(
            "SELECT TOP 1 ISNULL(PhotoUrlBase,'') FROM Report.dbo.MnR_EdiConfig WHERE OperatorCode = @op",
            "@op", cfg.OperatorCode)).Trim()
        If b.Length = 0 Then Return ""
        If Not b.EndsWith("/") Then b &= "/"
        Return b & est & "/" & fileName
    End Function

    ' รับได้ทั้ง "data:image/jpeg;base64,xxxx" และ base64 เปล่า ๆ
    Private Shared Function DecodeDataUrl(s As String) As Byte()
        Try
            Dim i As Integer = s.IndexOf(",", StringComparison.Ordinal)
            Dim b64 As String = If(s.StartsWith("data:", StringComparison.OrdinalIgnoreCase) AndAlso i > 0,
                                   s.Substring(i + 1), s)
            Return Convert.FromBase64String(b64.Trim())
        Catch
            Return Nothing
        End Try
    End Function

    ' ทำรูปให้เป็นจตุรัส 400x400 แล้วบันทึกเป็น JPEG
    '
    ' ตัดกลางภาพให้เป็นจตุรัสก่อน ไม่ยืดภาพ เพราะตู้ที่ถูกยืดจะดูบิดเบี้ยว
    ' และรอยเสียหายจะดูผิดสัดส่วนไปจากของจริง
    '
    ' ⚠ การตัดกลางแปลว่าขอบภาพหายไป ถ้าถ่ายโดยให้รอยเสียหายอยู่ริมเฟรม
    '   รอยนั้นอาจถูกตัดทิ้ง — บอกคนถ่ายให้จัดรอยไว้กลางภาพ
    Private Shared Function SaveResized(bytes As Byte(), fullPath As String) As Integer
        Using msIn As New IO.MemoryStream(bytes)
            Using src As System.Drawing.Image = System.Drawing.Image.FromStream(msIn)

                ' กรอบจตุรัสที่ใหญ่ที่สุดที่อยู่กลางภาพต้นฉบับ
                Dim side As Integer = Math.Min(src.Width, src.Height)
                Dim sx As Integer = (src.Width - side) \ 2
                Dim sy As Integer = (src.Height - side) \ 2

                Using flat As New System.Drawing.Bitmap(PhotoSize, PhotoSize,
                                                        PixelFormat.Format24bppRgb)
                    flat.SetResolution(96.0F, 96.0F)
                    Using g As System.Drawing.Graphics = System.Drawing.Graphics.FromImage(flat)
                        g.InterpolationMode = InterpolationMode.HighQualityBicubic
                        g.SmoothingMode = SmoothingMode.HighQuality
                        g.PixelOffsetMode = PixelOffsetMode.HighQuality
                        g.CompositingQuality = CompositingQuality.HighQuality
                        ' TileFlipXY กันเส้นเบลอที่ขอบภาพ ซึ่งเป็นผลข้างเคียงของการย่อ
                        Using ia As New ImageAttributes()
                            ia.SetWrapMode(WrapMode.TileFlipXY)
                            g.DrawImage(src,
                                        New System.Drawing.Rectangle(0, 0, PhotoSize, PhotoSize),
                                        sx, sy, side, side,
                                        System.Drawing.GraphicsUnit.Pixel, ia)
                        End Using
                    End Using

                    ' ย่อจาก 3000px เหลือ 400px ทำให้ภาพนุ่มลงเสมอ
                    ' ชดเชยด้วยการเน้นขอบเล็กน้อย รอยร้าวและตัวอักษรบนป้าย CSC จะอ่านออก
                    Using crisp As System.Drawing.Bitmap = Sharpen(flat)
                        StampDate(crisp)

                        Dim enc As ImageCodecInfo = Nothing
                        For Each c As ImageCodecInfo In ImageCodecInfo.GetImageEncoders()
                            If c.MimeType = "image/jpeg" Then enc = c : Exit For
                        Next
                        Using ps As New EncoderParameters(1)
                            ps.Param(0) = New EncoderParameter(
                                System.Drawing.Imaging.Encoder.Quality, PhotoQuality)
                            If enc IsNot Nothing Then
                                crisp.Save(fullPath, enc, ps)
                            Else
                                crisp.Save(fullPath, ImageFormat.Jpeg)
                            End If
                        End Using
                    End Using
                End Using
            End Using
        End Using
        Return CInt(New IO.FileInfo(fullPath).Length)
    End Function

    ' ประทับวันที่เวลาไว้มุมขวาล่าง
    '
    ' ลายน้ำนี้ไม่ใช่เรื่องความสวยงาม — รูปพวกนี้เป็นหลักฐานที่ส่งให้สายเรือ
    ' ต้องบอกได้ว่าถ่ายเมื่อไหร่ ไม่งั้นเอารูปเก่ามาใช้ซ้ำก็ได้
    ' ประทับที่ฝั่งเซิร์ฟเวอร์ ไม่ใช่ที่เบราว์เซอร์ เพราะฝั่งเบราว์เซอร์แก้ค่าเวลาได้
    '
    ' โปร่ง ไม่มีพื้นสี ตามที่ขอ — แต่พื้นหลังของรูปมีทั้งสว่างและมืด
    ' ตัวอักษรสีเดียวจะจมหายในบางรูป จึงวาดเงาดำจาง ๆ เยื้องลงหนึ่งจุดรองไว้ก่อน
    ' แล้ววางตัวอักษรขาวทับ อ่านออกทั้งบนตู้สีขาวและในเงามืด โดยไม่ต้องมีกล่องพื้นสี
    Private Shared Sub StampDate(bmp As System.Drawing.Bitmap)
        Dim text As String = DateTime.Now.ToString("dd/MM/yyyy HH:mm", CultureInfo.InvariantCulture)

        ' ขนาดตัวอักษรคิดจากด้านกว้างของรูป ย่อขยายรูปแล้วสัดส่วนยังเท่าเดิม
        ' 4.5% ของ 400px = 18px ซึ่งพออ่านออกแต่ไม่บังรอยเสียหาย
        Dim em As Single = Math.Max(11.0F, bmp.Width * 0.045F)

        Using g As System.Drawing.Graphics = System.Drawing.Graphics.FromImage(bmp)
            g.SmoothingMode = SmoothingMode.AntiAlias
            g.TextRenderingHint = Drawing.Text.TextRenderingHint.AntiAliasGridFit

            Using f As New System.Drawing.Font("Tahoma", em,
                                               System.Drawing.FontStyle.Bold,
                                               System.Drawing.GraphicsUnit.Pixel)
                Dim sz As System.Drawing.SizeF = g.MeasureString(text, f)
                Dim pad As Single = Math.Max(5.0F, bmp.Width * 0.02F)
                Dim x As Single = bmp.Width - sz.Width - pad
                Dim y As Single = bmp.Height - sz.Height - pad

                Using shadow As New System.Drawing.SolidBrush(
                        System.Drawing.Color.FromArgb(150, 0, 0, 0))
                    g.DrawString(text, f, shadow, x + 1.0F, y + 1.0F)
                End Using
                Using ink As New System.Drawing.SolidBrush(
                        System.Drawing.Color.FromArgb(225, 255, 255, 255))
                    g.DrawString(text, f, ink, x, y)
                End Using
            End Using
        End Using
    End Sub
    ' เน้นขอบแบบ 3x3 (unsharp อย่างง่าย)
    '   ตรงกลาง 5  รอบข้าง -1 ทั้งสี่ทิศ  รวมน้ำหนัก = 1 ความสว่างรวมจึงไม่เปลี่ยน
    ' ใช้ LockBits อ่าน-เขียนทีเดียวทั้งภาพ เร็วกว่า GetPixel/SetPixel หลักร้อยเท่า
    ' (400x400 = 160,000 จุด ถ้าเรียกทีละจุดจะกินเวลาจนผู้ใช้รู้สึกได้)
    Private Shared Function Sharpen(src As System.Drawing.Bitmap) As System.Drawing.Bitmap
        Dim w As Integer = src.Width
        Dim h As Integer = src.Height
        Dim rect As New System.Drawing.Rectangle(0, 0, w, h)

        Dim dst As New System.Drawing.Bitmap(w, h, PixelFormat.Format24bppRgb)
        dst.SetResolution(96.0F, 96.0F)

        Dim sd As BitmapData = src.LockBits(rect, ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb)
        Dim dd As BitmapData = dst.LockBits(rect, ImageLockMode.WriteOnly, PixelFormat.Format24bppRgb)
        Try
            Dim stride As Integer = sd.Stride
            Dim total As Integer = stride * h
            Dim sb(total - 1) As Byte
            Dim db(total - 1) As Byte
            Runtime.InteropServices.Marshal.Copy(sd.Scan0, sb, 0, total)

            For y As Integer = 0 To h - 1
                For x As Integer = 0 To w - 1
                    Dim o As Integer = y * stride + x * 3
                    ' ขอบภาพไม่มีเพื่อนบ้านครบ คัดลอกไปตรง ๆ ไม่ต้องเน้น
                    If x = 0 OrElse y = 0 OrElse x = w - 1 OrElse y = h - 1 Then
                        db(o) = sb(o) : db(o + 1) = sb(o + 1) : db(o + 2) = sb(o + 2)
                        Continue For
                    End If
                    For ch As Integer = 0 To 2
                        Dim v As Integer =
                            5 * CInt(sb(o + ch)) -
                            CInt(sb(o - stride + ch)) -
                            CInt(sb(o + stride + ch)) -
                            CInt(sb(o - 3 + ch)) -
                            CInt(sb(o + 3 + ch))
                        If v < 0 Then v = 0
                        If v > 255 Then v = 255
                        db(o + ch) = CByte(v)
                    Next
                Next
            Next

            Runtime.InteropServices.Marshal.Copy(db, 0, dd.Scan0, total)
        Finally
            src.UnlockBits(sd)
            dst.UnlockBits(dd)
        End Try
        Return dst
    End Function

    Private Sub EstDelete()
        Dim no As String = S("no").Trim()
        If no.Length = 0 Then Fail("ไม่ได้ระบุเลขที่ EOR") : Return

        Dim st As String = Convert.ToString(MnRDb.Scalar(
            "SELECT ISNULL(EdiStatus,'NEW') FROM Report.dbo.EstimateH WHERE RTRIM(EstimateNo) = @e", "@e", no)).Trim()
        If st.Length = 0 Then Fail("ไม่พบEOR เลข " & no) : Return
        If st = "SENT" OrElse st = "ACK" Then
            Fail("ใบ " & no & " ส่ง EDI ไปแล้ว ลบไม่ได้")
            Return
        End If

        MnRDb.Exec("DELETE FROM Report.dbo.EstimateD WHERE RTRIM(EstimateNo) = @e", "@e", no)
        MnRDb.Exec("DELETE FROM Report.dbo.EstimateH WHERE RTRIM(EstimateNo) = @e", "@e", no)
        MnRDb.Log("SAVE", "WARN", Nothing, no, Nothing, "ลบ EOR", _user, _src)
        Ok(New Dictionary(Of String, Object)(), "ลบใบ " & no & " แล้ว")
    End Sub

    Private Sub EstApprove()
        Dim no As String = S("no").Trim()
        If no.Length = 0 Then Fail("ไม่ได้ระบุเลขที่ EOR") : Return

        Dim errs As List(Of String) = MnREdiBuilder.Validate(no)
        If errs.Count > 0 Then
            Dim d As New Dictionary(Of String, Object)
            d("errors") = errs
            Fail("อนุมัติไม่ได้ ต้องแก้ " & errs.Count.ToString() & " จุดก่อน", d)
            Return
        End If

        ' ใบร่างที่ผ่านการตรวจครบแล้ว ให้ปลดเป็น QUEUED ไปเลยพร้อมกับการอนุมัติ
        ' ถ้าไม่รวม DRAFT ไว้ในเงื่อนไข สถานะจะค้างเป็น DRAFT แล้วไม่เข้าคิวส่ง EDI
        ' ทั้งที่หน้าจอขึ้นว่าอนุมัติแล้ว ซึ่งเป็นความผิดพลาดแบบเงียบที่หายากมาก
        MnRDb.Exec(
            "UPDATE Report.dbo.EstimateH SET Approve = 'Y', ApproveUser = @u, ApproveDate = GETDATE(), " &
            "  EdiStatus = CASE WHEN ISNULL(EdiStatus,'NEW') IN ('NEW','REJECT','DRAFT') THEN 'QUEUED' ELSE EdiStatus END " &
            "WHERE RTRIM(EstimateNo) = @e", "@u", _user, "@e", no)
        MnRDb.Log("APPROVE", "INFO", Nothing, no, Nothing, "อนุมัติ EOR", _user, _src)

        Dim r As New Dictionary(Of String, Object)
        r("estimateNo") = no
        Ok(r, "อนุมัติใบ " & no & " แล้ว เข้าคิวรอส่ง EDI")
    End Sub

    ' ========================================================================
    '  ตรวจว่ารูปครบพอจะส่ง EDI ได้หรือยัง
    '
    '  MnREdiBuilder.Validate ตรวจเฉพาะค่าที่ไฟล์ EDI บังคับ ไม่ได้ดูรูปเลย
    '  แต่คู่มือข้อ 4.1 (3) กำหนดให้ส่งรูปแนบทุกบรรทัดซ่อม ใบที่ไม่มีรูป
    '  จะถูก ONE ตีกลับทีหลัง ซึ่งรู้ตัวช้ากว่าการตรวจตั้งแต่ตอนนี้มาก
    '
    '  ตรวจไฟล์บนดิสก์จริงด้วย ไม่ใช่แค่ดูว่าคอลัมน์มีชื่อไฟล์
    '  เคยเจอกรณีชื่อไฟล์อยู่ในฐานข้อมูลแต่ไฟล์หายไปจากเครื่อง
    ' ========================================================================
    Private Function PhotoErrors(estNo As String) As List(Of String)
        Dim errs As New List(Of String)

        Dim hp As DataTable = MnRDb.Query(
            "SELECT TOP 1 ISNULL(PhotoFront,'') AS F, ISNULL(PhotoCsc,'') AS C " &
            "FROM Report.dbo.EstimateH WHERE RTRIM(EstimateNo) = @e", "@e", estNo)
        Dim headCount As Integer = 0
        If hp.Rows.Count > 0 Then
            headCount = SplitNames(MnRDb.S(hp.Rows(0), "F")).Count +
                        SplitNames(MnRDb.S(hp.Rows(0), "C")).Count
        End If
        If headCount = 0 Then errs.Add("ยังไม่มีรูปป้าย CSC หรือรูปหน้าตู้")

        Dim lines As DataTable = MnRDb.Query(
            "SELECT SeqNo, ISNULL(PhotoPath,'') AS P FROM Report.dbo.EstimateD " &
            "WHERE RTRIM(EstimateNo) = @e ORDER BY SeqNo", "@e", estNo)

        Dim noPhoto As New List(Of String)
        Dim missFile As New List(Of String)
        For Each r As DataRow In lines.Rows
            Dim seq As Integer = MnRDb.I(r, "SeqNo")
            Dim names As List(Of String) = SplitNames(MnRDb.S(r, "P"))
            If names.Count = 0 Then
                noPhoto.Add(seq.ToString(CultureInfo.InvariantCulture))
                Continue For
            End If
            Dim ok As Boolean = False
            For Each n As String In names
                Dim fp As String = PhotoFullPath(estNo, n)
                If fp.Length > 0 AndAlso IO.File.Exists(fp) Then ok = True : Exit For
            Next
            If Not ok Then missFile.Add(seq.ToString(CultureInfo.InvariantCulture))
        Next

        If noPhoto.Count > 0 Then
            errs.Add("บรรทัดที่ยังไม่มีรูป: " & String.Join(", ", noPhoto.ToArray()))
        End If
        If missFile.Count > 0 Then
            errs.Add("บรรทัดที่มีชื่อไฟล์รูปแต่หาไฟล์ไม่เจอบนเครื่อง: " &
                     String.Join(", ", missFile.ToArray()))
        End If
        Return errs
    End Function

    ' ========================================================================
    '  estimate.confirm — ยืนยันใบร่างหลายใบพร้อมกันเพื่อเข้าคิวส่ง EDI
    '
    '  ตรวจทีละใบแล้วปล่อยเฉพาะใบที่ผ่าน ไม่ใช่ล้มทั้งชุดเพราะใบเดียวพลาด
    '  คนเลือกมา 20 ใบแล้วติดใบเดียว ถ้าบล็อกหมดเขาต้องมานั่งไล่เลือกใหม่
    '  ใบที่ไม่ผ่านไม่ถูกแตะต้องเลย และได้รายงานว่าติดอะไรเป็นข้อ ๆ
    ' ========================================================================
    Private Sub EstConfirm()
        Dim b As Dictionary(Of String, Object) = ReadBody()
        Dim nos As New List(Of String)
        If b IsNot Nothing AndAlso b.ContainsKey("estimateNos") AndAlso
           b("estimateNos") IsNot Nothing Then
            For Each o As Object In DirectCast(b("estimateNos"), Object())
                Dim v As String = Convert.ToString(o).Trim()
                If v.Length > 0 AndAlso Not nos.Contains(v) Then nos.Add(v)
            Next
        End If
        For Each v As String In S("no").Split(","c)
            If v.Trim().Length > 0 AndAlso Not nos.Contains(v.Trim()) Then nos.Add(v.Trim())
        Next
        If nos.Count = 0 Then Fail("ไม่ได้เลือกใบที่จะยืนยัน") : Return

        Dim okList As New List(Of Object)
        Dim badList As New List(Of Object)

        For Each no As String In nos
            Dim con As String = Convert.ToString(MnRDb.Scalar(
                "SELECT TOP 1 RTRIM(ISNULL(ContainerPrefix,'')) + RTRIM(ISNULL(ContainerNo,'')) " &
                "FROM Report.dbo.EstimateH WHERE RTRIM(EstimateNo) = @e", "@e", no)).Trim()

            Dim st As String = Convert.ToString(MnRDb.Scalar(
                "SELECT TOP 1 ISNULL(EdiStatus,'NEW') FROM Report.dbo.EstimateH " &
                "WHERE RTRIM(EstimateNo) = @e", "@e", no)).Trim().ToUpperInvariant()

            Dim errs As New List(Of String)
            If st.Length = 0 Then
                errs.Add("ไม่พบใบนี้")
            ElseIf st = "SENT" OrElse st = "ACK" Then
                errs.Add("ใบนี้ส่ง EDI ไปแล้ว (สถานะ " & st & ") ไม่ต้องยืนยันซ้ำ")
            Else
                errs.AddRange(MnREdiBuilder.Validate(no))
                errs.AddRange(PhotoErrors(no))
            End If

            If errs.Count = 0 Then
                MnRDb.Exec(
                    "UPDATE Report.dbo.EstimateH SET Approve = 'Y', ApproveUser = @u, " &
                    "  ApproveDate = GETDATE(), " &
                    "  EdiStatus = CASE WHEN ISNULL(EdiStatus,'NEW') IN ('NEW','REJECT','DRAFT') " &
                    "                   THEN 'QUEUED' ELSE EdiStatus END " &
                    "WHERE RTRIM(EstimateNo) = @e", "@u", _user, "@e", no)
                MnRDb.Log("APPROVE", "INFO", Nothing, no, Nothing,
                          "ยืนยันใบร่างเข้าคิวส่ง EDI", _user, _src)
                Dim r As New Dictionary(Of String, Object)
                r("estimateNo") = no
                r("containerNo") = con
                okList.Add(r)
            Else
                MnRDb.Log("VALIDATE", "WARN", Nothing, no, Nothing,
                          "ยืนยันไม่ผ่าน: " & MnRDb.Trunc(String.Join(" / ", errs.ToArray()), 400),
                          _user, _src)
                Dim r2 As New Dictionary(Of String, Object)
                r2("estimateNo") = no
                r2("containerNo") = con
                r2("errors") = errs
                badList.Add(r2)
            End If
        Next

        Dim d As New Dictionary(Of String, Object)
        d("confirmed") = okList
        d("failed") = badList

        Dim msg As String
        If badList.Count = 0 Then
            msg = "ยืนยัน " & okList.Count.ToString() & " ใบ เข้าคิวรอส่ง EDI แล้ว"
        ElseIf okList.Count = 0 Then
            msg = "ยืนยันไม่ได้ทั้ง " & badList.Count.ToString() & " ใบ — ข้อมูลยังไม่ครบ"
        Else
            msg = "ยืนยันได้ " & okList.Count.ToString() & " ใบ · " &
                  "ยืนยันไม่ได้ " & badList.Count.ToString() & " ใบ (ข้อมูลยังไม่ครบ)"
        End If
        Ok(d, msg)
    End Sub

    ' ========================================================================
    '  estimate.approveRepair — หัวหน้า KRC อนุมัติให้ผู้รับเหมาลงมือซ่อม
    '
    '  คนละเรื่องกับ Approve เดิมซึ่งหมายถึง "อนุมัติให้ส่ง EDI"
    '    Approve        = ใบถูกต้อง ส่งให้สายเรือได้
    '    RepairApproved = หัวหน้าสั่งให้ซับเริ่มซ่อมได้จริง
    '  สองอย่างนี้เกิดคนละจังหวะและคนละคนตัดสิน จึงแยกคอลัมน์กัน
    '
    '  เก็บวันที่และชื่อคนอนุมัติไว้ด้วย เพราะเป็นการอนุมัติให้ใช้เงิน
    '  ต้องตอบได้ว่าใครสั่งและสั่งเมื่อไหร่
    ' ========================================================================
    Private Sub EstApproveRepair()
        If Not _isSup Then
            _ctx.Response.StatusCode = 403
            Fail("เฉพาะหัวหน้างานของ KRC เท่านั้นที่อนุมัติให้ซ่อมได้")
            Return
        End If

        Dim b As Dictionary(Of String, Object) = ReadBody()
        Dim nos As New List(Of String)
        If b IsNot Nothing AndAlso b.ContainsKey("estimateNos") AndAlso
           b("estimateNos") IsNot Nothing Then
            For Each o As Object In DirectCast(b("estimateNos"), Object())
                Dim v As String = Convert.ToString(o).Trim()
                If v.Length > 0 AndAlso Not nos.Contains(v) Then nos.Add(v)
            Next
        End If
        If nos.Count = 0 Then Fail("ไม่ได้เลือกใบที่จะอนุมัติ") : Return

        ' revoke = ถอนการอนุมัติ ใช้ตอนอนุมัติผิดใบ
        Dim revoke As Boolean = (b IsNot Nothing AndAlso JBool(b, "revoke"))
        Dim note As String = If(b Is Nothing, "", JS(b, "note"))

        Dim okList As New List(Of Object)
        Dim badList As New List(Of Object)

        For Each no As String In nos
            Dim hd As DataTable = MnRDb.Query(
                "SELECT TOP 1 RTRIM(ISNULL(ContainerPrefix,'')) + RTRIM(ISNULL(ContainerNo,'')) AS Con, " &
                "       ISNULL(RepairApproved,'') AS RA, ISNULL(AmtTotal,0) AS Amt " &
                "FROM Report.dbo.EstimateH WHERE RTRIM(EstimateNo) = @e", "@e", no)
            If hd.Rows.Count = 0 Then
                Dim bad As New Dictionary(Of String, Object)
                bad("estimateNo") = no
                bad("reason") = "ไม่พบใบนี้"
                badList.Add(bad)
                Continue For
            End If

            Dim con As String = MnRDb.S(hd.Rows(0), "Con")
            Dim already As Boolean = (MnRDb.S(hd.Rows(0), "RA").ToUpperInvariant() = "Y")
            If (Not revoke) AndAlso already Then
                Dim bad2 As New Dictionary(Of String, Object)
                bad2("estimateNo") = no
                bad2("containerNo") = con
                bad2("reason") = "อนุมัติไปแล้ว"
                badList.Add(bad2)
                Continue For
            End If

            MnRDb.Exec(
                "UPDATE Report.dbo.EstimateH SET RepairApproved = @a, " &
                "  RepairApproveUser = @u, RepairApproveDate = @d, RepairApproveNote = @n " &
                "WHERE RTRIM(EstimateNo) = @e",
                "@a", If(revoke, "N", "Y"),
                "@u", If(revoke, CType(DBNull.Value, Object), CType(_user, Object)),
                "@d", If(revoke, CType(DBNull.Value, Object), CType(DateTime.Now, Object)),
                "@n", MnRDb.Trunc(note, 300), "@e", no)

            MnRDb.Log("APPROVE", "INFO", Nothing, no, Nothing,
                      If(revoke, "ถอนอนุมัติซ่อม", "อนุมัติให้ซ่อม") &
                      If(note.Length > 0, " — " & MnRDb.Trunc(note, 200), ""), _user, _src)

            Dim okr As New Dictionary(Of String, Object)
            okr("estimateNo") = no
            okr("containerNo") = con
            okr("amount") = MnRDb.D(hd.Rows(0), "Amt")
            okList.Add(okr)
        Next

        Dim d As New Dictionary(Of String, Object)
        d("approved") = okList
        d("failed") = badList
        d("revoke") = revoke
        Dim verb As String = If(revoke, "ถอนอนุมัติ", "อนุมัติให้ซ่อม")
        Ok(d, verb & " " & okList.Count.ToString() & " ใบ" &
              If(badList.Count > 0, " · ข้าม " & badList.Count.ToString() & " ใบ", ""))
    End Sub

    ' ========================================================================
    '  estimate.lines — รายการแผลของใบหนึ่ง สำหรับกางดูในหน้า Monitor
    '  โหลดตอนกดกางเท่านั้น ไม่ดึงมาพร้อมตารางหลัก
    '  ใบหนึ่งมีได้ 20 แผล ถ้าดึงมาหมดตั้งแต่แรกจะได้ข้อมูลหลายพันแถว
    '  ที่คนดูแค่ไม่กี่ใบ
    ' ========================================================================
    Private Sub EstLines()
        Dim no As String = S("no").Trim()
        If no.Length = 0 Then Fail("ไม่ได้ระบุเลขที่ EOR") : Return

        Dim owner As String = DeniedOwner(no)
        If owner.Length > 0 Then
            Fail("ใบ " & no & " เป็นของผู้รับเหมา " & owner & " — ดูข้อมูลไม่ได้")
            Return
        End If

        Dim rate As Decimal = CDec(MnRDb.Scalar(
            "SELECT TOP 1 ISNULL(Rate,0) FROM Report.dbo.EstimateH WHERE RTRIM(EstimateNo) = @e",
            "@e", no))

        Dim dt As DataTable = MnRDb.Query(
            "SELECT SeqNo, RTRIM(ISNULL(LocationCode,'')) AS LocationCode, " &
            "       RTRIM(ISNULL(PartName,'')) AS PartName, " &
            "       RTRIM(ISNULL(CompCode,'')) AS CompCode, " &
            "       RTRIM(ISNULL(DamageCode,'')) AS DamageCode, " &
            "       RTRIM(ISNULL(RepairCode,'')) AS RepairCode, " &
            "       RTRIM(ISNULL(DamageType,'')) AS DamageType, " &
            "       RTRIM(ISNULL(Party,'')) AS Party, " &
            "       ISNULL(Qty,1) AS Qty, ISNULL(Lenght,0) AS Lenght, ISNULL(Width,0) AS Width, " &
            "       ISNULL(Manhours,0) AS Manhours, ISNULL(HoursCost,0) AS HoursCost, " &
            "       ISNULL(Material,0) AS Material, ISNULL(LineAmount,0) AS LineAmount, " &
            "       ISNULL(LineNote,'') AS LineNote, ISNULL(PhotoPath,'') AS PhotoPath " &
            "FROM Report.dbo.EstimateD WHERE RTRIM(EstimateNo) = @e ORDER BY SeqNo", "@e", no)

        Dim list As New List(Of Object)
        Dim sumH As Decimal = 0, sumL As Decimal = 0, sumM As Decimal = 0
        For Each r As DataRow In dt.Rows
            Dim hrs As Decimal = MnRDb.D(r, "Manhours")
            Dim lab As Decimal = MnRDb.D(r, "HoursCost")
            If lab = 0 Then lab = MnRCalc.Round2(hrs * rate)
            Dim mat As Decimal = MnRDb.D(r, "Material")
            Dim amt As Decimal = MnRDb.D(r, "LineAmount")
            If amt = 0 Then amt = MnRCalc.Round2(lab + mat)

            sumH += hrs : sumL += lab : sumM += mat

            Dim o As New Dictionary(Of String, Object)
            o("seqNo") = MnRDb.I(r, "SeqNo")
            o("location") = MnRDb.S(r, "LocationCode")
            o("part") = MnRDb.S(r, "PartName")
            o("comp") = MnRDb.S(r, "CompCode")
            o("damage") = MnRDb.S(r, "DamageCode")
            o("repair") = MnRDb.S(r, "RepairCode")
            o("type") = MnRDb.S(r, "DamageType")
            o("party") = MnRDb.S(r, "Party")
            o("qty") = MnRDb.I(r, "Qty")
            o("length") = MnRDb.D(r, "Lenght")
            o("width") = MnRDb.D(r, "Width")
            o("hours") = hrs
            o("labour") = lab
            o("material") = mat
            o("amount") = amt
            o("note") = MnRDb.S(r, "LineNote")
            o("photos") = SplitNames(MnRDb.S(r, "PhotoPath"))
            list.Add(o)
        Next

        ' รูประดับตู้ แสดงรวมไว้บนสุดของกล่องที่กางออกมา
        Dim headPhotos As New List(Of String)
        Dim hp As DataTable = MnRDb.Query(
            "SELECT TOP 1 ISNULL(PhotoFront,'') AS F, ISNULL(PhotoCsc,'') AS C " &
            "FROM Report.dbo.EstimateH WHERE RTRIM(EstimateNo) = @e", "@e", no)
        If hp.Rows.Count > 0 Then
            headPhotos.AddRange(SplitNames(MnRDb.S(hp.Rows(0), "F")))
            headPhotos.AddRange(SplitNames(MnRDb.S(hp.Rows(0), "C")))
        End If

        Dim d As New Dictionary(Of String, Object)
        d("estimateNo") = no
        d("rate") = rate
        d("lines") = list
        d("boxPhotos") = headPhotos
        d("sumHours") = MnRCalc.Round2(sumH)
        d("sumLabour") = MnRCalc.Round2(sumL)
        d("sumMaterial") = MnRCalc.Round2(sumM)
        d("sumTotal") = MnRCalc.Round2(sumL + sumM)
        Ok(d, "")
    End Sub

    ' ========================================================================
    '  ตารางราคามาตรฐาน (MnR_Tariff)
    '
    '  tariff.list    อ่านรายการ (กรองด้วย kind / q)
    '  tariff.save    เพิ่มหรือแก้ไขหนึ่งรายการ
    '  tariff.delete  ลบ
    '  tariff.find    หาราคาของแผลหนึ่ง ใช้ตอนคีย์ใบ
    ' ========================================================================
    Private Function TariffKind() As String
        Dim k As String = S("kind").Trim().ToUpperInvariant()
        Return If(k = "REEFER", "REEFER", "DRY")
    End Function

    Private Sub TariffList()
        Dim kind As String = TariffKind()
        Dim q As String = S("q").Trim()

        Dim sql As String =
            "SELECT TariffId, EquipKind, ISNULL(OperatorCode,'') AS OperatorCode, " &
            "       ISNULL(LocationCode,'') AS LocationCode, " &
            "       PartName, CompCode, DamageCode, RepairCode, " &
            "       Lenght, Width, Qty, StdHours, StdMaterial, SourceCount, TariffRef, " &
            "       Remark, IsActive, UpdateUser, UpdateDate " &
            "FROM Report.dbo.MnR_Tariff WHERE EquipKind = @k "
        If q.Length > 0 Then
            sql &= "AND (CompCode LIKE @q OR DamageCode LIKE @q OR RepairCode LIKE @q " &
                   "     OR PartName LIKE @q OR ISNULL(Remark,'') LIKE @q " &
                   "     OR ISNULL(LocationCode,'') LIKE @q " &
                   "     OR ISNULL(OperatorCode,'') LIKE @q) "
        End If
        ' แถวที่ระบุตำแหน่งเป็นข้อยกเว้นของแถวทั่วไป จึงเรียงให้อยู่ติดกัน
        ' โดยแถวทั่วไป (ตำแหน่งว่าง) มาก่อน แล้วค่อยตามด้วยข้อยกเว้น
        sql &= "ORDER BY CompCode, DamageCode, RepairCode, Lenght, Width, Qty, " &
               "         ISNULL(LocationCode,'')"

        Dim d As New Dictionary(Of String, Object)
        d("kind") = kind
        d("rows") = Rows(If(q.Length > 0,
            MnRDb.Query(sql, "@k", kind, "@q", "%" & q & "%"),
            MnRDb.Query(sql, "@k", kind)))

        ' นับทั้งสองชนิดไว้ติดบนปุ่มสลับ
        Dim c As DataTable = MnRDb.Query(
            "SELECT EquipKind, COUNT(*) AS Cnt FROM Report.dbo.MnR_Tariff GROUP BY EquipKind")
        Dim cd As New Dictionary(Of String, Object)
        cd("DRY") = 0 : cd("REEFER") = 0
        For Each r As DataRow In c.Rows
            cd(MnRDb.S(r, "EquipKind").ToUpperInvariant()) = MnRDb.I(r, "Cnt")
        Next
        d("counts") = cd
        Ok(d, "")
    End Sub

    Private Sub TariffSave()
        Dim b As Dictionary(Of String, Object) = ReadBody()
        If b Is Nothing Then Fail("ต้องส่ง JSON") : Return

        Dim id As Integer = CInt(JD(b, "TariffId"))
        Dim kind As String = JS(b, "EquipKind").Trim().ToUpperInvariant()
        If kind <> "REEFER" Then kind = "DRY"

        Dim cmp As String = JS(b, "CompCode").Trim().ToUpperInvariant()
        Dim dmg As String = JS(b, "DamageCode").Trim().ToUpperInvariant()
        Dim rpr As String = JS(b, "RepairCode").Trim().ToUpperInvariant()
        If cmp.Length = 0 OrElse dmg.Length = 0 OrElse rpr.Length = 0 Then
            Fail("ต้องระบุ Component, Damage และ Repair")
            Return
        End If

        ' สายเรือและตำแหน่ง — ว่างได้ แปลว่า "ใช้ได้ทุกสายเรือ / ทุกตำแหน่ง"
        ' เก็บเป็นสตริงว่าง ไม่ใช่ NULL เพื่อให้เทียบค่าตอนค้นหาได้ตรง ๆ
        Dim opc As String = JS(b, "OperatorCode").Trim().ToUpperInvariant()
        Dim loc As String = JS(b, "LocationCode").Trim().ToUpperInvariant()

        Dim len As Decimal = CDec(JD(b, "Lenght"))
        Dim wid As Decimal = CDec(JD(b, "Width"))
        Dim qty As Integer = CInt(JD(b, "Qty"))
        If qty < 1 Then qty = 1

        ' กันสร้างรายการซ้ำคีย์เดียวกัน — ตารางราคาที่มีสองแถวคีย์เดียวกัน
        ' จะทำให้การเติมราคาอัตโนมัติหยิบแถวไหนก็ได้ ซึ่งไม่คงที่
        Dim dupId As Object = MnRDb.Scalar(
            "SELECT TOP 1 TariffId FROM Report.dbo.MnR_Tariff " &
            "WHERE EquipKind=@k AND ISNULL(OperatorCode,'')=@o AND ISNULL(LocationCode,'')=@loc " &
            "  AND CompCode=@c AND DamageCode=@d AND RepairCode=@r " &
            "  AND Lenght=@l AND Width=@w AND Qty=@q AND TariffId <> @id",
            "@k", kind, "@o", opc, "@loc", loc, "@c", cmp, "@d", dmg, "@r", rpr,
            "@l", len, "@w", wid, "@q", qty, "@id", id)
        If dupId IsNot Nothing AndAlso Not IsDBNull(dupId) Then
            Fail("มีรายการนี้อยู่แล้ว (" & cmp & " " & dmg & " " & rpr &
                 If(loc.Length > 0, " ที่ " & loc, "") & ") — แก้รายการเดิมแทน")
            Return
        End If

        If id > 0 Then
            MnRDb.Exec(
                "UPDATE Report.dbo.MnR_Tariff SET EquipKind=@k, OperatorCode=@o, " &
                "  LocationCode=@loc, PartName=@p, CompCode=@c, " &
                "  DamageCode=@d, RepairCode=@r, Lenght=@l, Width=@w, Qty=@q, " &
                "  StdHours=@h, StdMaterial=@m, TariffRef=@tr, Remark=@rm, IsActive=@a, " &
                "  UpdateUser=@u, UpdateDate=GETDATE() WHERE TariffId=@id",
                "@k", kind, "@o", opc, "@loc", loc,
                "@p", JS(b, "PartName"), "@c", cmp, "@d", dmg, "@r", rpr,
                "@l", len, "@w", wid, "@q", qty,
                "@h", CDec(JD(b, "StdHours")), "@m", CDec(JD(b, "StdMaterial")),
                "@tr", JS(b, "TariffRef"), "@rm", JS(b, "Remark"),
                "@a", If(JBool(b, "IsActive"), 1, 0), "@u", _user, "@id", id)
        Else
            MnRDb.Exec(
                "INSERT INTO Report.dbo.MnR_Tariff " &
                " (EquipKind, OperatorCode, LocationCode, PartName, " &
                "  CompCode, DamageCode, RepairCode, Lenght, Width, Qty, " &
                "  StdHours, StdMaterial, SourceCount, TariffRef, Remark, IsActive, CreateUser) " &
                "VALUES (@k, @o, @loc, @p, @c, @d, @r, @l, @w, @q, @h, @m, 0, @tr, @rm, 1, @u)",
                "@k", kind, "@o", opc, "@loc", loc,
                "@p", JS(b, "PartName"), "@c", cmp, "@d", dmg, "@r", rpr,
                "@l", len, "@w", wid, "@q", qty,
                "@h", CDec(JD(b, "StdHours")), "@m", CDec(JD(b, "StdMaterial")),
                "@tr", JS(b, "TariffRef"), "@rm", JS(b, "Remark"), "@u", _user)
        End If

        MnRDb.Log("TARIFF", "INFO", Nothing, Nothing, Nothing,
                  If(id > 0, "แก้ราคา ", "เพิ่มราคา ") & kind & " " & cmp & " " & dmg & " " & rpr,
                  _user, _src)
        Ok(New Dictionary(Of String, Object)(), If(id > 0, "แก้ไขแล้ว", "เพิ่มแล้ว"))
    End Sub

    ' ------------------------------------------------------------------
    '  เก็บราคาที่คีย์จริงกลับเข้าตารางราคา
    '
    '  คนคีย์เจอราคาจริงจากใบงานก่อนใคร ถ้าแก้ในใบแล้วตารางไม่รู้
    '  ใบถัดไปจะโดนเติมราคาเก่าให้อีก แล้วต้องแก้ซ้ำทุกใบไปเรื่อย ๆ
    '
    '  เขียนยังไง
    '    มีแถวอยู่แล้ว  -> อัปเดตค่าวัสดุให้เป็นค่าล่าสุด (ค่าที่แก้ทีหลังชนะ)
    '    ยังไม่มีแถว    -> เพิ่มแถวใหม่ ทำเครื่องหมายว่ามาจากการคีย์ ให้คนมาทวนทีหลัง
    '
    '  ชั่วโมง: แถวที่มีอยู่แล้วไม่แตะ เพราะชั่วโมงที่คีย์อาจเป็นค่าหลังลด 10%
    '  ถ้าเขียนทับลงไป ครั้งหน้าระบบจะเอาค่าที่ลดแล้วไปลดซ้ำอีกรอบ
    '  แถวใหม่จำเป็นต้องใช้ค่าที่คีย์มา เพราะไม่มีค่าเต็มให้อ้างอิง — จึงตั้ง
    '  SourceCount = 0 และเขียนหมายเหตุไว้ ให้คนเปิดดูแล้วยืนยันว่าลดแล้วหรือยัง
    ' ------------------------------------------------------------------
    Private Sub LearnTariff(op As String, cat As String, iso As String,
                            estNo As String, lines As List(Of Dictionary(Of String, Object)))
        ' ตู้เย็นกับตู้แห้งคนละตารางราคา ดูจากหมวดตู้ก่อน ไม่มีค่อยดูตัวที่ 3 ของ ISO
        Dim kind As String = "DRY"
        If cat.Trim().ToUpperInvariant().StartsWith("RF") Then
            kind = "REEFER"
        ElseIf iso.Length >= 3 AndAlso Char.ToUpperInvariant(iso(2)) = "R"c Then
            kind = "REEFER"
        End If

        Dim opc As String = op.Trim().ToUpperInvariant()
        Dim added As Integer = 0, changed As Integer = 0

        For Each d As Dictionary(Of String, Object) In lines
            Dim cmp As String = JS(d, "CompCode").Trim().ToUpperInvariant()
            Dim dmg As String = JS(d, "DamageCode").Trim().ToUpperInvariant()
            Dim rpr As String = JS(d, "RepairCode").Trim().ToUpperInvariant()
            If cmp.Length = 0 OrElse dmg.Length = 0 OrElse rpr.Length = 0 Then Continue For

            Dim hrs As Decimal = JD(d, "Manhours")
            Dim mat As Decimal = JD(d, "Material")
            ' ไม่มีทั้งชั่วโมงและค่าวัสดุ = บรรทัด NR หรือยังคีย์ไม่เสร็จ ไม่ใช่ราคา
            If hrs <= 0D AndAlso mat <= 0D Then Continue For

            Dim loc As String = JS(d, "LocationCode").Trim().ToUpperInvariant()
            Dim len As Decimal = JD(d, "Lenght")
            Dim wid As Decimal = JD(d, "Width")
            Dim qty As Integer = CInt(JD(d, "RepeatQty"))
            If qty <= 0 Then qty = 1

            ' หาแถวที่ "คีย์เดียวกันเป๊ะ" เท่านั้น ไม่เอาแถวใกล้เคียง
            ' เพราะการเรียนรู้ต้องเขียนลงช่องของตัวเอง ไม่ใช่ไปทับช่องของแผลอื่น
            Dim hit As DataTable = MnRDb.Query(
                "SELECT TOP 1 TariffId, StdHours, StdMaterial FROM Report.dbo.MnR_Tariff " &
                "WHERE EquipKind=@k AND ISNULL(OperatorCode,'')=@o AND ISNULL(LocationCode,'')=@loc " &
                "  AND CompCode=@c AND DamageCode=@d AND RepairCode=@r " &
                "  AND Lenght=@l AND Width=@w AND Qty=@q " &
                "ORDER BY ISNULL(UpdateDate, CreateDate) DESC, TariffId DESC",
                "@k", kind, "@o", opc, "@loc", loc, "@c", cmp, "@d", dmg, "@r", rpr,
                "@l", len, "@w", wid, "@q", qty)

            If hit.Rows.Count > 0 Then
                If mat <= 0D Then Continue For
                Dim id As Integer = MnRDb.I(hit.Rows(0), "TariffId")
                ' เท่าเดิมก็ไม่ต้องเขียน ไม่งั้น UpdateDate ขยับทุกครั้งที่บันทึกใบ
                ' แล้วลำดับ "ล่าสุด" จะกลายเป็นลำดับของใบที่บันทึกล่าสุด ไม่ใช่ราคาที่แก้ล่าสุด
                If Math.Abs(MnRDb.D(hit.Rows(0), "StdMaterial") - mat) < 0.005D Then Continue For
                MnRDb.Exec(
                    "UPDATE Report.dbo.MnR_Tariff " &
                    "   SET StdMaterial = @m, UpdateUser = @u, UpdateDate = GETDATE() " &
                    " WHERE TariffId = @id",
                    "@m", mat, "@u", _user, "@id", id)
                changed += 1
            Else
                ' ชั่วโมงของแถวใหม่ต้องเป็น "ค่าเต็ม" เหมือนทุกแถวในตาราง
                ' แผลแบบเดียวกันขนาดเดียวกันที่ตำแหน่งอื่นมักมีอยู่แล้ว ถามมันก่อน
                ' ถ้าค่าที่คีย์มาเท่ากับค่าเต็มคูณ 0.9 แปลว่าลดมาแล้ว ให้เก็บค่าเต็มแทน
                ' ไม่งั้นแถวใหม่จะกลายเป็นค่าหลังลด แล้วครั้งหน้าถูกลดซ้ำอีกรอบ
                Dim stdH As Decimal = hrs
                Dim note As String = "เก็บจากใบ " & estNo
                Dim peer As Object = MnRDb.Scalar(
                    "SELECT TOP 1 StdHours FROM Report.dbo.MnR_Tariff " &
                    "WHERE EquipKind=@k AND CompCode=@c AND DamageCode=@d AND RepairCode=@r " &
                    "  AND Lenght=@l AND Width=@w AND Qty=@q AND ABS(StdHours * 0.9 - @h) <= 0.015 " &
                    "ORDER BY ISNULL(UpdateDate, CreateDate) DESC, TariffId DESC",
                    "@k", kind, "@c", cmp, "@d", dmg, "@r", rpr,
                    "@l", len, "@w", wid, "@q", qty, "@h", hrs)
                If peer IsNot Nothing AndAlso Not IsDBNull(peer) Then
                    stdH = Convert.ToDecimal(peer, CultureInfo.InvariantCulture)
                    note &= " — คีย์มา " & hrs.ToString("0.00", CultureInfo.InvariantCulture) &
                            " (ลด 10% แล้ว) เก็บเป็นค่าเต็ม " &
                            stdH.ToString("0.00", CultureInfo.InvariantCulture)
                Else
                    note &= " — ยังไม่ได้ทวนว่าชั่วโมงลด 10% แล้วหรือยัง"
                End If

                MnRDb.Exec(
                    "INSERT INTO Report.dbo.MnR_Tariff " &
                    " (EquipKind, OperatorCode, LocationCode, PartName, " &
                    "  CompCode, DamageCode, RepairCode, Lenght, Width, Qty, " &
                    "  StdHours, StdMaterial, SourceCount, Remark, IsActive, CreateUser) " &
                    "VALUES (@k, @o, @loc, @p, @c, @d, @r, @l, @w, @q, @h, @m, 0, @rm, 1, @u)",
                    "@k", kind, "@o", opc, "@loc", loc, "@p", JS(d, "PartName"),
                    "@c", cmp, "@d", dmg, "@r", rpr, "@l", len, "@w", wid, "@q", qty,
                    "@h", stdH, "@m", mat, "@rm", note, "@u", _user)
                added += 1
            End If
        Next

        If added > 0 OrElse changed > 0 Then
            MnRDb.Log("TARIFF", "INFO", opc, estNo, Nothing,
                      "ตารางราคา: แก้ " & changed.ToString() & " รายการ · เพิ่มใหม่ " &
                      added.ToString() & " รายการ", _user, _src)
        End If
    End Sub

    Private Sub TariffDelete()
        Dim id As Integer = Num("id", 0)
        If id <= 0 Then Fail("ไม่ได้ระบุรายการที่จะลบ") : Return
        MnRDb.Exec("DELETE FROM Report.dbo.MnR_Tariff WHERE TariffId = @id", "@id", id)
        MnRDb.Log("TARIFF", "WARN", Nothing, Nothing, Nothing,
                  "ลบราคา id " & id.ToString(), _user, _src)
        Ok(New Dictionary(Of String, Object)(), "ลบแล้ว")
    End Sub

    ' ------------------------------------------------------------------
    '  หาค่าวัสดุของแผลหนึ่ง — หน้าคีย์เรียกหลังกรอกชั่วโมงเสร็จ
    '
    '  ชั่วโมงเป็น "สิ่งที่คนคีย์ระบุ" ไม่ใช่สิ่งที่ระบบเดาให้
    '  เพราะชั่วโมงขึ้นกับว่าบรรทัดนี้ได้ลด 10% หรือไม่ ซึ่งคนคีย์เท่านั้นที่รู้
    '  ระบบจึงรอให้ระบุชั่วโมงก่อน แล้วค่อยหาว่าชั่วโมงนั้นคู่กับค่าวัสดุเท่าไหร่
    '  ไม่ระบุชั่วโมง = ยังไม่ต้องเติมอะไรให้
    '
    '  ชั่วโมงที่คีย์เข้ามาเทียบได้สองแบบ
    '      ตรงกับ StdHours เป๊ะ          = ยังไม่ได้ลด
    '      เท่ากับ StdHours x 0.9        = ลด 10% มาแล้ว
    '  ทั้งสองแบบชี้ไปที่แถวราคาเดียวกัน ค่าวัสดุจึงเท่ากัน (ส่วนลดคิดกับค่าแรง)
    '
    '  มิติอื่นที่ "ตรงบ้างไม่ตรงบ้าง" ได้ คือ ตำแหน่ง ขนาด และจำนวน
    '  ถ้าเขียนเป็นการค้นหลายรอบไล่ลงมาจะได้หลายรอบและพลาดง่ายเวลาเพิ่มมิติ
    '  จึงดึงรอบเดียวแล้วให้ฐานข้อมูลให้คะแนนความเจาะจงแทน
    '
    '    ตำแหน่ง  ตรง (แถวยกเว้น) > ว่าง (แถวทั่วไป)
    '    สายเรือ  ตรง             > ว่าง
    '    ขนาด     ตรง             > รายการเหมาที่ไม่ระบุขนาด
    '    จำนวน    ตรง             > ไม่ตรง (ราคาส่วนใหญ่ไม่ขึ้นกับจำนวน)
    '
    '  เจาะจงเท่ากันหลายแถว = เอา "แถวที่แก้ล่าสุด" ไม่ใช่แถวที่เจอในใบเก่าบ่อยสุด
    '  เพราะราคาที่คนเพิ่งแก้คือราคาที่ใช้จริงวันนี้ ส่วนจำนวนครั้งที่เคยคีย์
    '  เป็นเรื่องของอดีต ยิ่งราคาขึ้น แถวเก่าที่เจอบ่อยยิ่งผิดมากขึ้นเรื่อย ๆ
    '
    '  บอกกลับไปด้วยว่าเจอแบบไหน (match) หน้าจอจะได้บอกคนคีย์ได้ว่า
    '  ราคานี้ตรงเป๊ะหรือใกล้เคียง ไม่ใช่เติมเงียบ ๆ แล้วให้เขาเชื่อไปเลย
    ' ------------------------------------------------------------------
    Private Sub TariffFind()
        Dim kind As String = TariffKind()
        Dim cmp As String = S("comp").Trim().ToUpperInvariant()
        Dim dmg As String = S("damage").Trim().ToUpperInvariant()
        Dim rpr As String = S("repair").Trim().ToUpperInvariant()
        If cmp.Length = 0 OrElse dmg.Length = 0 OrElse rpr.Length = 0 Then
            Ok(New Dictionary(Of String, Object)(), "")
            Return
        End If

        ' ยังไม่ระบุชั่วโมง = ยังไม่ถึงเวลาเติมค่าวัสดุ
        Dim hrs As Decimal = CDec(NumD("hours", 0))
        If hrs <= 0D Then
            Dim dh As New Dictionary(Of String, Object)
            dh("found") = False
            dh("needHours") = True
            Ok(dh, "")
            Return
        End If

        Dim loc As String = S("location").Trim().ToUpperInvariant()
        ' ชื่อพารามิเตอร์ต้องไม่ใช่ "op" — ตัวนั้นเป็นชื่อคำสั่งของ API เอง
        ' ถ้าใช้ชื่อซ้ำ จะอ่านได้เป็น "tariff.find" แล้วหาราคาไม่เจอสักแถว
        Dim opc As String = S("oper").Trim().ToUpperInvariant()
        If opc.Length = 0 Then opc = "ONE"
        Dim len As Decimal = CDec(NumD("length", 0))
        Dim wid As Decimal = CDec(NumD("width", 0))
        Dim qty As Integer = Num("qty", 1)
        If qty < 1 Then qty = 1

        ' เทียบทศนิยมด้วยช่วงแคบ ๆ ไม่ใช่เครื่องหมายเท่ากับ
        ' เพราะ 2.00 x 0.9 ได้ 1.80 พอดีก็จริง แต่ 0.25 x 0.9 ได้ 0.225
        ' ซึ่งคนคีย์จะพิมพ์ 0.23 หรือ 0.22 ก็ได้ ต้องรับทั้งคู่
        Dim dt As DataTable = MnRDb.Query(
            "SELECT TOP 1 TariffId, StdHours, StdMaterial, SourceCount, TariffRef, " &
            "       Lenght, Width, Qty, ISNULL(LocationCode,'') AS LocationCode, " &
            "       CASE WHEN ISNULL(LocationCode,'') = @loc THEN 1 ELSE 0 END AS LocHit, " &
            "       CASE WHEN Lenght = @l AND Width = @w THEN 1 ELSE 0 END AS SizeHit, " &
            "       CASE WHEN Qty = @q THEN 1 ELSE 0 END AS QtyHit, " &
            "       CASE WHEN ABS(StdHours - @h) <= 0.005 THEN 0 ELSE 1 END AS Discounted " &
            "FROM Report.dbo.MnR_Tariff " &
            "WHERE IsActive = 1 AND EquipKind = @k " &
            "  AND CompCode = @c AND DamageCode = @d AND RepairCode = @r " &
            "  AND ISNULL(OperatorCode,'') IN ('', @o) " &
            "  AND ISNULL(LocationCode,'') IN ('', @loc) " &
            "  AND ((Lenght = @l AND Width = @w) OR (Lenght = 0 AND Width = 0)) " &
            "  AND (ABS(StdHours - @h) <= 0.005 OR ABS(StdHours * 0.9 - @h) <= 0.015) " &
            "ORDER BY LocHit DESC, SizeHit DESC, QtyHit DESC, " &
            "         CASE WHEN ABS(StdHours - @h) <= 0.005 THEN 1 ELSE 0 END DESC, " &
            "         CASE WHEN ISNULL(OperatorCode,'') = @o THEN 1 ELSE 0 END DESC, " &
            "         ISNULL(UpdateDate, CreateDate) DESC, TariffId DESC",
            "@k", kind, "@c", cmp, "@d", dmg, "@r", rpr,
            "@o", opc, "@loc", loc, "@l", len, "@w", wid, "@q", qty, "@h", hrs)

        Dim d As New Dictionary(Of String, Object)
        If dt.Rows.Count = 0 Then
            d("found") = False
            Ok(d, "")
            Return
        End If

        Dim r2 As DataRow = dt.Rows(0)

        ' แปลงคะแนนกลับเป็นคำเดียวที่หน้าจอใช้เลือกข้อความบอกผู้ใช้
        '   exact = ตรงทุกอย่าง · size = ขนาดตรงแต่จำนวนไม่ตรง
        '   code  = ใช้ราคาเหมาเพราะไม่มีแถวที่ระบุขนาดนี้
        Dim how As String
        If MnRDb.I(r2, "SizeHit") = 0 Then
            how = "code"
        ElseIf MnRDb.I(r2, "QtyHit") = 0 Then
            how = "size"
        Else
            how = "exact"
        End If

        d("found") = True
        d("match") = how
        ' เจอแถวยกเว้นของตำแหน่งนี้โดยเฉพาะหรือใช้ราคากลาง — คนคีย์ควรรู้
        d("locMatch") = (MnRDb.I(r2, "LocHit") = 1)
        d("location") = MnRDb.S(r2, "LocationCode")
        ' ชั่วโมงที่คีย์มาเป็นค่าหลังลด 10% หรือยัง — บอกไว้ให้หน้าจอยืนยันกับคนคีย์
        d("discounted") = (MnRDb.I(r2, "Discounted") = 1)
        d("tariffId") = MnRDb.I(r2, "TariffId")
        d("hours") = MnRDb.D(r2, "StdHours")
        d("material") = MnRDb.D(r2, "StdMaterial")
        d("sourceCount") = MnRDb.I(r2, "SourceCount")
        d("tariffRef") = MnRDb.S(r2, "TariffRef")
        Ok(d, "")
    End Sub

    ' ========================================================================
    '  ADMIN
    ' ========================================================================
    Private Sub CfgSave()
        Dim b As Dictionary(Of String, Object) = ReadBody()
        If b Is Nothing Then Fail("ต้องส่ง JSON ของค่าตั้ง") : Return
        Dim op As String = JS(b, "OperatorCode").Trim().ToUpperInvariant()
        If op.Length = 0 Then Fail("ไม่ได้ระบุสายเรือ (OperatorCode)") : Return

        Dim exists As Boolean = (MnRDb.Scalar(
            "SELECT 1 FROM Report.dbo.MnR_EdiConfig WHERE OperatorCode = @op", "@op", op) IsNot Nothing)

        Dim cols As String() = {
            "ConfigName", "DepotCode", "LessorCode", "ShopCode", "BaseCurrency", "TariffCode",
            "Transport", "FolderPath", "ArchivePath", "SftpHost", "SftpUser", "SftpRemoteDir",
            "FilePattern", "LineEnding", "FileEncoding", "DefaultUom", "Remark",
            "UploadEmail", "ReportEmail", "AdminEmail", "VendorCode",
            "SmtpHost", "SmtpUser", "SenderEmail", "SenderName",
            "DataMailTo", "MailCc", "SubjectData", "SubjectPhoto"}
        Dim nums As String() = {"LabourRate", "LabourTaxPct", "MaterialTaxPct", "SftpPort", "SmtpPort"}
        Dim bits As String() = {"IsActive", "PadTrailing", "AutoSend", "SendOnApprove", "SmtpSsl"}

        Dim setList As New List(Of String)()
        Dim pars As New List(Of Object)()
        For Each c As String In cols
            If Not b.ContainsKey(c) Then Continue For
            setList.Add(c & " = @" & c)
            pars.Add("@" & c) : pars.Add(JS(b, c))
        Next
        For Each c As String In nums
            If Not b.ContainsKey(c) Then Continue For
            setList.Add(c & " = @" & c)
            pars.Add("@" & c) : pars.Add(JD(b, c))
        Next
        For Each c As String In bits
            If Not b.ContainsKey(c) Then Continue For
            setList.Add(c & " = @" & c)
            pars.Add("@" & c) : pars.Add(If(JBool(b, c), 1, 0))
        Next
        ' เปลี่ยนรหัสผ่าน SFTP เฉพาะเมื่อส่งค่ามาจริง ส่งค่าว่างมาคือ "ไม่เปลี่ยน"
        If b.ContainsKey("SftpPassword") AndAlso JS(b, "SftpPassword").Length > 0 Then
            setList.Add("SftpPassword = @SftpPassword")
            pars.Add("@SftpPassword") : pars.Add(JS(b, "SftpPassword"))
        End If
        ' รหัสผ่านอีเมลก็กติกาเดียวกัน — ส่งค่าว่างมาคือ "ไม่เปลี่ยนของเดิม"
        ' ไม่งั้นทุกครั้งที่กดบันทึกหน้าตั้งค่า รหัสผ่านจะถูกล้างทิ้งโดยไม่มีใครรู้
        If b.ContainsKey("SmtpPassword") AndAlso JS(b, "SmtpPassword").Length > 0 Then
            setList.Add("SmtpPassword = @SmtpPassword")
            pars.Add("@SmtpPassword") : pars.Add(JS(b, "SmtpPassword"))
        End If

        setList.Add("UpdateUser = @UpdateUser")
        pars.Add("@UpdateUser") : pars.Add(_user)
        setList.Add("UpdateDate = GETDATE()")
        pars.Add("@OperatorCode") : pars.Add(op)

        If exists Then
            MnRDb.Exec("UPDATE Report.dbo.MnR_EdiConfig SET " & String.Join(", ", setList.ToArray()) &
                       " WHERE OperatorCode = @OperatorCode", pars.ToArray())
        Else
            MnRDb.Exec("INSERT INTO Report.dbo.MnR_EdiConfig (OperatorCode, ConfigName, CreateUser) " &
                       "VALUES (@OperatorCode, @ConfigName0, @CreateUser)",
                       "@OperatorCode", op, "@ConfigName0", Dflt(JS(b, "ConfigName"), op), "@CreateUser", _user)
            MnRDb.Exec("UPDATE Report.dbo.MnR_EdiConfig SET " & String.Join(", ", setList.ToArray()) &
                       " WHERE OperatorCode = @OperatorCode", pars.ToArray())
        End If

        MnRDb.Log("SAVE", "INFO", op, Nothing, Nothing, "บันทึกค่าตั้ง EDI", _user, _src)
        Dim r As New Dictionary(Of String, Object)
        r("operatorCode") = op
        Ok(r, "บันทึกค่าตั้งของ " & op & " แล้ว")
    End Sub

    ' persist = True เขียนไฟล์จริงและอัปเดตสถานะใบ, False แค่ประกอบให้ดู
    Private Sub EdiBuild(persist As Boolean, isTest As Boolean)
        Dim op As String = Dflt(S("operator"), "ONE").ToUpperInvariant()
        Dim cfg As MnRCfg = MnRCfg.Load(op)
        If cfg.DepotCode.Length = 0 Then
            Fail("ยังไม่ได้ตั้งค่า EDI ของสายเรือ " & op)
            Return
        End If

        Dim nos As New List(Of String)()
        Dim b As Dictionary(Of String, Object) = ReadBody()
        If b IsNot Nothing AndAlso b.ContainsKey("estimateNos") AndAlso b("estimateNos") IsNot Nothing Then
            For Each o As Object In DirectCast(b("estimateNos"), Object())
                Dim v As String = Convert.ToString(o).Trim()
                If v.Length > 0 Then nos.Add(v)
            Next
        End If
        For Each v As String In S("no").Split(","c)
            If v.Trim().Length > 0 Then nos.Add(v.Trim())
        Next

        ' ไม่ระบุใบมา = เอาทุกใบที่อนุมัติแล้วและยังค้างส่ง
        If nos.Count = 0 Then
            Dim dt As DataTable = MnRDb.Query(
                "SELECT TOP 500 EstimateNo FROM Report.dbo.vw_MnR_Monitor " &
                "WHERE OperatorCode = @op AND IsApproved = 1 AND EdiStatus IN ('NEW','QUEUED','REJECT') " &
                "ORDER BY EstimateDate", "@op", op)
            For Each r As DataRow In dt.Rows
                nos.Add(MnRDb.S(r, "EstimateNo"))
            Next
        End If
        If nos.Count = 0 Then Fail("ไม่มีEOR ที่ต้องส่ง") : Return

        Dim recTypes As String() = {"WESTIM", "WESTIMDT"}
        Dim rt As String = S("rec").Trim().ToUpperInvariant()
        If rt.Length > 0 Then recTypes = New String() {rt}

        Dim files As New List(Of Object)()
        Dim allOk As Boolean = True
        For Each t As String In recTypes
            Dim res As MnREdiBuildResult = MnREdiBuilder.Build(t, nos, cfg, isTest)
            If persist Then MnREdiBuilder.Persist(res, cfg, isTest, _user, _src)
            If Not res.Ok Then allOk = False

            Dim f As New Dictionary(Of String, Object)
            f("recordType") = res.RecordType
            f("batchNo") = res.BatchNo
            f("fileName") = res.FileName
            f("filePath") = res.FilePath
            f("lineCount") = res.LineCount
            f("byteCount") = res.ByteCount
            f("recordLength") = MnREdi.Rec(t).RecordLength
            f("errors") = res.Errors
            f("warnings") = res.Warnings
            f("estimates") = res.Estimates
            ' ส่งเนื้อไฟล์กลับไปให้หน้าเว็บโชว์/ดาวน์โหลด จำกัดไว้ 200 บรรทัดกัน response บวม
            f("content") = Head(res.Content, 200)
            f("contentTruncated") = (res.LineCount > 200)
            files.Add(f)
        Next

        Dim d As New Dictionary(Of String, Object)
        d("operatorCode") = op
        d("estimateCount") = nos.Count
        d("persisted") = persist
        d("isTest") = isTest
        d("files") = files
        If allOk Then
            Ok(d, If(persist, "สร้างไฟล์ EDI เรียบร้อย", "ประกอบไฟล์ให้ดูแล้ว (ยังไม่ได้เขียนดิสก์)"))
        Else
            Fail("สร้างไฟล์ไม่ครบ — ดูรายละเอียดใน errors ของแต่ละไฟล์", d)
        End If
    End Sub

    ' ====================================================================
    '  gatein.list — คิวตู้ที่ผ่าน AV แล้ว พร้อมออกไฟล์ GATEIN
    '
    '  เกณฑ์ : Dcms.dbo.ContainerStatusD.AVStatus = 'Y'
    '          วันที่งานเสร็จ = AVDateTime
    '  mode  : NEW (ยังไม่เคยออก · ค่าตั้งต้น) / SENT (ออกแล้ว) / ALL
    ' ====================================================================
    Private Sub GateInList()
        Dim op As String = Dflt(S("operator"), "ONE").ToUpperInvariant()

        Dim f As Object = DateOrNull("from")
        Dim t As Object = DateOrNull("to", True)
        If f Is Nothing Then f = DateTime.Today.AddDays(-30)
        If t Is Nothing Then t = DateTime.Today.AddDays(1)

        Dim mode As String = Dflt(S("mode"), "NEW").ToUpperInvariant()
        Dim q As String = S("q").Trim()

        Dim d As New Dictionary(Of String, Object)
        d("operatorCode") = op
        d("mode") = mode

        ' ระบุเลขตู้มา = ค้นทุกช่วงเวลา (ดูเหตุผลที่ GateInAvList)
        Dim terms As List(Of String) = MnREdiBuilder.SplitSearchTerms(q)
        d("terms") = terms
        d("searchAllTime") = (terms.Count > 0)

        Try
            Dim dt As DataTable = MnREdiBuilder.GateInAvList(
                op, CDate(f), CDate(t), mode, q, 500)
            d("rows") = Rows(dt)
            d("count") = dt.Rows.Count

            ' ตัวนับหัวการ์ด — นับตามคำค้นเดียวกับตาราง ไม่งั้นเลขบนปุ่ม
            ' กับจำนวนแถวที่เห็นจะไม่ตรงกันเวลาค้นหา
            Dim nNew As Integer = MnREdiBuilder.GateInAvList(op, CDate(f), CDate(t), "NEW", q, 0).Rows.Count
            Dim nSent As Integer = MnREdiBuilder.GateInAvList(op, CDate(f), CDate(t), "SENT", q, 0).Rows.Count
            Dim c As New Dictionary(Of String, Object)
            c("NEW") = nNew
            c("SENT") = nSent
            c("ALL") = nNew + nSent
            d("statusCount") = c

            ' ★ วางเลขมา 10 ใบ เจอ 8 — ต้องบอกได้ว่าอีก 2 ใบคือตัวไหน
            '   ไม่งั้นคนต้องไล่กวาดตาเทียบเองทีละบรรทัด ซึ่งพลาดง่ายและเสียเวลา
            '   เทียบกับ "ทุกโหมด" ไม่ใช่เฉพาะโหมดที่ดูอยู่ เพราะตู้ที่หาไม่เจอ
            '   ในโหมด NEW อาจแค่ส่งไปแล้ว ซึ่งคนละเรื่องกับ "ไม่มีตู้นี้"
            If terms.Count > 0 Then
                Dim allDt As DataTable = MnREdiBuilder.GateInAvList(op, CDate(f), CDate(t), "ALL", q, 0)
                Dim miss As New List(Of String)()
                For Each term As String In terms
                    Dim hit As Boolean = False
                    For Each r As DataRow In allDt.Rows
                        If MnRDb.S(r, "ContainerFull").ToUpperInvariant().Contains(term) OrElse
                           MnRDb.S(r, "GateInNo").ToUpperInvariant().Contains(term) Then
                            hit = True
                            Exit For
                        End If
                    Next
                    If Not hit Then miss.Add(term)
                Next
                d("notFound") = miss
            End If
        Catch ex As Exception
            ' ตารางทะเบียนยังไม่ถูกสร้าง = คิวรี่ทั้งก้อนพัง ต้องบอกตรง ๆ ว่าให้รันสคริปต์ไหน
            Fail("อ่านคิว GATEIN ไม่ได้ : " & ex.Message &
                 " — ถ้ายังไม่เคยใช้หน้านี้ ให้รัน Dev/MnR/MnR_GateIn_Schema.sql ก่อน")
            Return
        End Try

        Ok(d, "")
    End Sub

    ' ====================================================================
    '  gatein.preview / gatein.build — ออกไฟล์ GATEIN ของตู้ที่เลือก
    '
    '  POST { "keys": ["W1-2610-0597|TRLU7478489", ...] }
    '  ทุกตู้ที่เลือกรวมอยู่ใน "ไฟล์เดียว" บรรทัดละ 1 ตู้ ตาม GATEINsample.txt
    '
    '  preview = ประกอบให้ดู ไม่เขียนดิสก์ ไม่ลงทะเบียน จึงกดดูซ้ำได้ไม่จำกัด
    '  build   = เขียนไฟล์จริง + ลงทะเบียนกันออกซ้ำ
    ' ====================================================================
    Private Sub GateInBuild(persist As Boolean, isTest As Boolean)
        Dim op As String = Dflt(S("operator"), "ONE").ToUpperInvariant()
        Dim cfg As MnRCfg = MnRCfg.Load(op)
        If cfg.DepotCode.Length = 0 Then
            Fail("ยังไม่ได้ตั้งค่า EDI ของสายเรือ " & op)
            Return
        End If

        Dim keys As New List(Of String)()
        Dim b As Dictionary(Of String, Object) = ReadBody()
        If b IsNot Nothing AndAlso b.ContainsKey("keys") AndAlso b("keys") IsNot Nothing Then
            For Each o As Object In DirectCast(b("keys"), Object())
                Dim v As String = Convert.ToString(o).Trim()
                If v.Length > 0 Then keys.Add(v)
            Next
        End If
        If keys.Count = 0 Then Fail("ยังไม่ได้เลือกตู้") : Return

        Dim res As MnREdiBuildResult = MnREdiBuilder.BuildGateInAv(keys, cfg, isTest)
        If persist AndAlso res.LineCount > 0 Then
            MnREdiBuilder.PersistGateInAv(res, cfg, isTest, _user, _src)
        End If

        Dim f As New Dictionary(Of String, Object)
        f("recordType") = "GATEIN"
        f("batchNo") = res.BatchNo
        f("fileName") = res.FileName
        f("filePath") = res.FilePath
        f("lineCount") = res.LineCount
        f("byteCount") = res.ByteCount
        f("recordLength") = MnREdi.Rec("GATEIN").RecordLength
        f("errors") = res.Errors
        f("warnings") = res.Warnings
        f("containers") = res.Estimates
        f("content") = Head(res.Content, 200)
        f("contentTruncated") = (res.LineCount > 200)

        Dim d As New Dictionary(Of String, Object)
        d("operatorCode") = op
        d("selected") = keys.Count
        d("persisted") = persist
        d("isTest") = isTest
        d("files") = New List(Of Object) From {f}

        ' ★ สำเร็จบางส่วนถือว่าสำเร็จ — เลือกมา 10 ใบ ติดไปแล้ว 2 ใบ
        '   อีก 8 ใบควรได้ไฟล์ ไม่ใช่ล้มทั้งชุดเพราะใบที่ส่งไปแล้ว
        If res.LineCount > 0 Then
            Dim m As String = If(persist, "สร้างไฟล์ GATEIN เรียบร้อย ", "ประกอบไฟล์ให้ดูแล้ว ") &
                              res.LineCount.ToString() & " ตู้"
            If res.Errors.Count > 0 Then m &= " · ข้าม " & res.Errors.Count.ToString() & " ตู้"
            Ok(d, m)
        Else
            Fail("ออกไฟล์ไม่ได้สักตู้ — ดูรายละเอียดใน errors", d)
        End If
    End Sub

    ' ====================================================================
    '  edi.test — เจนไฟล์ทดสอบจากข้อมูลสมมติ
    '  ไม่แตะ EstimateH/EstimateD เลย ใช้ตรวจว่า layout + ค่าตั้ง ถูกต้องก่อนใช้ของจริง
    '  POST { "count": 3, "operator": "ONE", "container": "ONEU3318463", "lines": 2 }
    ' ====================================================================
    Private Sub EdiTest()
        Dim op As String = Dflt(S("operator"), "ONE").ToUpperInvariant()
        Dim b As Dictionary(Of String, Object) = ReadBody()
        If b IsNot Nothing AndAlso b.ContainsKey("operator") Then op = JS(b, "operator").ToUpperInvariant()

        Dim cfg As MnRCfg = MnRCfg.Load(op)
        If cfg.DepotCode.Length = 0 Then Fail("ยังไม่ได้ตั้งค่า EDI ของสายเรือ " & op) : Return

        Dim cnt As Integer = Num("count", 3)
        If b IsNot Nothing AndAlso b.ContainsKey("count") Then cnt = CInt(JD(b, "count"))
        If cnt <= 0 Then cnt = 1
        If cnt > 100 Then cnt = 100

        Dim nLines As Integer = Num("lines", 2)
        If b IsNot Nothing AndAlso b.ContainsKey("lines") Then nLines = CInt(JD(b, "lines"))
        If nLines <= 0 Then nLines = 1
        If nLines > 20 Then nLines = 20

        Dim conSeed As String = Dflt(S("container"), "ONEU3318463").ToUpperInvariant()
        If b IsNot Nothing AndAlso b.ContainsKey("container") Then conSeed = JS(b, "container").ToUpperInvariant()

        Dim now As DateTime = DateTime.Now
        Dim hSb As New StringBuilder()
        Dim dSb As New StringBuilder()
        Dim gSb As New StringBuilder()
        Dim warn As New List(Of String)()
        Dim errs As New List(Of String)()
        Dim nl As String = cfg.NewLine
        Dim hLines As Integer = 0, dLines As Integer = 0, gLines As Integer = 0

        For i As Integer = 1 To cnt
            Dim h As DataTable = FakeHeaderTable()
            Dim hr As DataRow = h.NewRow()
            hr("EstimateNo") = cfg.DepotCode & (90000 + i).ToString("00000", CultureInfo.InvariantCulture)
            hr("GateInNo") = "TEST" & i.ToString("000000", CultureInfo.InvariantCulture)
            hr("ContainerPrefix") = conSeed.Substring(0, Math.Min(4, conSeed.Length))
            hr("ContainerNo") = If(conSeed.Length > 4, conSeed.Substring(4), "1234567")
            hr("OperatorCode") = op
            hr("EstimateDate") = now
            hr("RevisionNo") = "0"
            hr("IsoSizeType") = "2210"
            hr("EquipType") = "RG"
            hr("CategoryCode") = "20x8.5 General"
            hr("BuiltMMYY") = now.AddYears(-8).ToString("MM/yy", CultureInfo.InvariantCulture)
            hr("CscReexam") = "ACEP"
            hr("MaxGrossWeight") = 30480D
            hr("BaseCurrency") = cfg.BaseCurrency
            hr("Rate") = If(cfg.LabourRate > 0D, cfg.LabourRate, 250D)
            hr("LabourTaxPct") = cfg.LabourTaxPct
            hr("MaterialTaxPct") = cfg.MaterialTaxPct
            hr("Party") = "O"
            hr("VesselName") = "TEST VESSEL"
            hr("VoyageNo") = "001E"
            hr("EstimateNote") = "GENERATED BY MnR EDI TEST GENERATOR"
            hr("UnitOfMeasure") = cfg.DefaultUom
            hr("MaterialCode") = "SK"
            ' สมมติว่าซ่อมเสร็จวันถัดจากวันประเมิน — ใช้กับไฟล์ GATEIN
            hr("CompletionDate") = now.AddDays(1)
            h.Rows.Add(hr)

            Dim lines As DataTable = FakeLineTable()
            For k As Integer = 1 To nLines
                Dim dr As DataRow = lines.NewRow()
                dr("SeqNo") = k
                ' รหัสทั้ง 4 ตัวนี้ต้องมีอยู่จริงในรายการ ISO 9897 ของ ONE ไม่งั้นไฟล์ถูกตีกลับ
                '   DB2N = ด้านประตู(D) ครึ่งล่าง(B) ช่วงที่ 2 ช่วงเดียว(N)
                '   DSB  = Door stiffeners-bottom edge
                '   DT   = Dent          IT = Insert
                dr("LocationCode") = "DB2N"
                dr("CompCode") = "DSB"
                dr("DamageCode") = "DT"
                dr("RepairCode") = "IT"
                dr("DamageType") = If(k Mod 2 = 0, "W/T", "DMG")
                dr("Party") = "O"
                dr("RepeatQty") = 1
                dr("Lenght") = 300D
                dr("Width") = 150D
                dr("Height") = 0D
                dr("UnitOfMeasure") = cfg.DefaultUom
                dr("Manhours") = 1.5D
                dr("Material") = 250D
                dr("LineNote") = "TEST LINE " & k.ToString()
                lines.Rows.Add(dr)
            Next

            Try
                Dim hv As Dictionary(Of String, Object) = MnREdiBuilder.HeaderValues(hr, lines, cfg, warn)
                hSb.Append(MnREdi.BuildLine("WESTIM", hv, cfg.PadTrailing)).Append(nl)
                hLines += 1
                For k As Integer = 1 To lines.Rows.Count
                    Dim lv As Dictionary(Of String, Object) =
                        MnREdiBuilder.LineValues(hr, lines.Rows(k - 1), cfg, k, warn)
                    dSb.Append(MnREdi.BuildLine("WESTIMDT", lv, cfg.PadTrailing)).Append(nl)
                    dLines += 1
                Next

                ' GATEIN — 1 ใบ 1 บรรทัด ใช้แจ้งวันซ่อมเสร็จ (คู่มือข้อ 4.4)
                ' และต้องแนบตอนลงทะเบียนบัญชี EDI ด้วย (ข้อ 3)
                Dim gv As Dictionary(Of String, Object) = MnREdiBuilder.GateInValues(hr, cfg, warn)
                gSb.Append(MnREdi.BuildLine("GATEIN", gv, cfg.PadTrailing)).Append(nl)
                gLines += 1
            Catch ex As Exception
                errs.Add("ใบทดสอบที่ " & i.ToString() & ": " & ex.Message)
            End Try
        Next

        MnRDb.Log("TESTGEN", If(errs.Count = 0, "INFO", "ERROR"), op, Nothing, Nothing,
                  "เจนไฟล์ทดสอบ " & cnt.ToString() & " ใบ " & dLines.ToString() & " บรรทัด", _user, _src)

        Dim files As New List(Of Object)()
        files.Add(TestFile("WESTIM", cfg, now, hSb.ToString(), hLines))
        files.Add(TestFile("WESTIMDT", cfg, now, dSb.ToString(), dLines))
        files.Add(TestFile("GATEIN", cfg, now, gSb.ToString(), gLines))

        Dim d As New Dictionary(Of String, Object)
        d("operatorCode") = op
        d("estimateCount") = cnt
        d("linesPerEstimate") = nLines
        d("files") = files
        d("errors") = errs
        d("warnings") = warn
        If errs.Count = 0 Then
            Ok(d, "เจนไฟล์ทดสอบ " & cnt.ToString() & " ใบเรียบร้อย")
        Else
            Fail("เจนไฟล์ทดสอบไม่สำเร็จทั้งหมด", d)
        End If
    End Sub

    ' ========================================================================
    '  mail.preview — บอกว่าถ้าส่งจริงจะส่งจากใคร ไปหาใคร หัวเรื่องว่าอะไร
    '  ไม่ส่งอะไรออกไปทั้งนั้น ใช้ตรวจค่าตั้งก่อนกดส่งจริง
    ' ========================================================================
    Private Sub MailPreview()
        Dim op As String = Dflt(S("operator"), "ONE").ToUpperInvariant()
        Dim cfg As MnRCfg = MnRCfg.Load(op)
        Dim now As DateTime = DateTime.Now

        Dim d As New Dictionary(Of String, Object)
        d("operatorCode") = op
        d("smtpHost") = cfg.SmtpHost
        d("smtpPort") = cfg.SmtpPort
        d("smtpSsl") = cfg.SmtpSsl
        d("smtpUser") = cfg.SmtpUser
        d("hasSmtpPassword") = (cfg.SmtpPassword.Length > 0)
        d("senderEmail") = cfg.SenderEmail
        d("senderName") = cfg.SenderName
        d("uploadEmail") = cfg.UploadEmail
        d("dataMailTo") = Dflt(cfg.DataMailTo, cfg.UploadEmail)
        d("mailCc") = cfg.MailCc
        d("reportEmail") = cfg.ReportEmail

        ' ตัวอย่างหัวเรื่องจริงที่จะออกไป
        d("subjectDataSample") = MnRMail.Subject(cfg.SubjectData, cfg, "WESTIM", "", 0, now)
        d("subjectPhotoSample") = MnRMail.Subject(cfg.SubjectPhoto, cfg, "",
                                                  cfg.DepotCode & "00123", 1, now)
        d("subjectDataPattern") = cfg.SubjectData
        d("subjectPhotoPattern") = cfg.SubjectPhoto

        ' สิ่งที่ยังขาดก่อนส่งได้จริง
        Dim miss As New List(Of String)
        If cfg.SmtpHost.Trim().Length = 0 Then miss.Add("เซิร์ฟเวอร์อีเมล (SMTP Host)")
        If cfg.SenderEmail.Trim().Length = 0 Then miss.Add("อีเมลผู้ส่ง (Sender)")
        If Dflt(cfg.DataMailTo, cfg.UploadEmail).Trim().Length = 0 Then
            miss.Add("อีเมลปลายทางสำหรับไฟล์ EDI")
        End If
        If cfg.DepotCode.Trim().Length = 0 Then miss.Add("รหัสลาน (Depot Code) — ใช้ในหัวเรื่องอีเมลรูป")
        d("missing") = miss
        d("ready") = (miss.Count = 0)

        Ok(d, "")
    End Sub

    ' ========================================================================
    '  mail.test — ส่งอีเมลทดสอบจริง
    '
    '  ส่งหาที่อยู่ที่ระบุมา (ไม่ใช่ของ ONE) เพื่อให้ลองได้โดยไม่รบกวนสายเรือ
    '  แนบไฟล์ตัวอย่างให้ด้วยถ้าสั่ง จะได้เห็นว่าไฟล์แนบไปถึงจริงไหม
    ' ========================================================================
    Private Sub MailTest()
        Dim b As Dictionary(Of String, Object) = ReadBody()
        Dim op As String = Dflt(S("operator"), "ONE").ToUpperInvariant()
        If b IsNot Nothing AndAlso b.ContainsKey("operator") Then op = JS(b, "operator").ToUpperInvariant()
        Dim cfg As MnRCfg = MnRCfg.Load(op)

        Dim toAddr As String = S("to")
        If b IsNot Nothing AndAlso b.ContainsKey("to") Then toAddr = JS(b, "to")
        toAddr = toAddr.Trim()
        If toAddr.Length = 0 Then
            Fail("ใส่อีเมลปลายทางที่จะใช้ทดสอบก่อน")
            Return
        End If

        Dim kind As String = Dflt(S("kind"), "DATA").ToUpperInvariant()
        If b IsNot Nothing AndAlso b.ContainsKey("kind") Then kind = JS(b, "kind").ToUpperInvariant()

        ' ──────────────────────────────────────────────────────────────
        '  เปลี่ยนอีเมลผู้ส่งเฉพาะการส่งครั้งนี้ได้
        '
        '  ใช้ตอนทดลองว่ากล่องไหนส่งผ่าน กล่องไหนโดนปฏิเสธ โดยไม่ต้องแก้ค่าตั้ง
        '  แล้วบันทึกไปมาหลายรอบ — ค่าที่ส่งมาที่นี่ไม่ถูกเขียนลงฐานข้อมูล
        '  (ตอนส่งจริงให้สายเรือยังใช้ค่าจากหน้าตั้งค่าเสมอ)
        ' ──────────────────────────────────────────────────────────────
        Dim fromOvr As String = S("from")
        If b IsNot Nothing AndAlso b.ContainsKey("from") Then fromOvr = JS(b, "from")
        fromOvr = fromOvr.Trim()
        If fromOvr.Length > 0 Then cfg.SenderEmail = fromOvr

        Dim now As DateTime = DateTime.Now
        Dim atts As New List(Of KeyValuePair(Of String, Byte()))
        Dim subj As String

        If kind = "PHOTO" Then
            ' จำลองอีเมลรูป — หัวเรื่องต้องตรงรูปแบบที่ ONE บังคับ
            subj = MnRMail.Subject(cfg.SubjectPhoto, cfg, "", cfg.DepotCode & "00123", 1, now)
        Else
            subj = MnRMail.Subject(cfg.SubjectData, cfg, "WESTIM", "", 0, now)

            ' แนบไฟล์ EDI ตัวอย่างหนึ่งบรรทัด เพื่อพิสูจน์ว่าไฟล์แนบส่งผ่านได้
            Try
                Dim h As DataTable = FakeHeaderTable()
                Dim hr As DataRow = h.NewRow()
                hr("EstimateNo") = cfg.DepotCode & "90001"
                hr("GateInNo") = "MAILTEST"
                hr("ContainerPrefix") = "ONEU"
                hr("ContainerNo") = "3318463"
                hr("OperatorCode") = op
                hr("EstimateDate") = now
                hr("RevisionNo") = "0"
                hr("IsoSizeType") = "2210"
                hr("EquipType") = "RG"
                hr("CategoryCode") = "20x8.5 General"
                hr("BuiltMMYY") = now.AddYears(-8).ToString("MM/yy", CultureInfo.InvariantCulture)
                hr("CscReexam") = "ACEP"
                hr("MaxGrossWeight") = 30480D
                hr("BaseCurrency") = cfg.BaseCurrency
                hr("Rate") = If(cfg.LabourRate > 0D, cfg.LabourRate, 250D)
                hr("LabourTaxPct") = cfg.LabourTaxPct
                hr("MaterialTaxPct") = cfg.MaterialTaxPct
                hr("Party") = "O"
                hr("EstimateNote") = "MAIL TEST"
                hr("UnitOfMeasure") = cfg.DefaultUom
                hr("MaterialCode") = "SK"
                hr("CompletionDate") = now
                h.Rows.Add(hr)

                ' แนบทั้ง WESTIM และ WESTIMDT เหมือนตอนส่งจริง
                ' เดิมแนบแต่ WESTIM ซึ่งพิสูจน์ได้แค่ว่า "ส่งไฟล์ได้" ไม่ได้พิสูจน์ว่า
                ' อีเมลจริงที่มี 2 ไฟล์จะผ่านด้วย (บางเซิร์ฟเวอร์จำกัดจำนวน/ขนาดไฟล์แนบ)
                Dim warn As New List(Of String)()
                Dim lt As DataTable = FakeLineTable()
                Dim lr As DataRow = lt.NewRow()
                lr("SeqNo") = 1
                lr("LocationCode") = "DB2N"
                lr("CompCode") = "DSB"
                lr("DamageCode") = "DT"
                lr("RepairCode") = "IT"
                lr("DamageType") = "DMG"
                lr("Party") = "O"
                lr("RepeatQty") = 1
                lr("Lenght") = 300D
                lr("Width") = 150D
                lr("Height") = 0D
                lr("UnitOfMeasure") = cfg.DefaultUom
                lr("Manhours") = 1.5D
                lr("Material") = 250D
                lr("LineNote") = "MAIL TEST LINE"
                lt.Rows.Add(lr)

                Dim hv As Dictionary(Of String, Object) =
                    MnREdiBuilder.HeaderValues(hr, lt, cfg, warn)
                atts.Add(New KeyValuePair(Of String, Byte())(
                    "TEST_" & cfg.ResolveFileName("WESTIM", now, 1),
                    cfg.Encoding().GetBytes(MnREdi.BuildLine("WESTIM", hv, cfg.PadTrailing) & cfg.NewLine)))

                Dim lv As Dictionary(Of String, Object) =
                    MnREdiBuilder.LineValues(hr, lr, cfg, 1, warn)
                atts.Add(New KeyValuePair(Of String, Byte())(
                    "TEST_" & cfg.ResolveFileName("WESTIMDT", now, 1),
                    cfg.Encoding().GetBytes(MnREdi.BuildLine("WESTIMDT", lv, cfg.PadTrailing) & cfg.NewLine)))
            Catch ex As Exception
                ' แนบไฟล์ไม่ได้ก็ยังส่งอีเมลเปล่าไปให้ ทดสอบการเชื่อมต่อได้อยู่
                MnRDb.Log("MAIL", "WARN", op, Nothing, Nothing,
                          "สร้างไฟล์แนบสำหรับอีเมลทดสอบไม่สำเร็จ: " & ex.Message, _user, _src)
            End Try
        End If

        Dim body As String =
            "อีเมลทดสอบจากระบบ M&R / EOR ของ KRC" & vbCrLf & vbCrLf &
            "สายเรือ      : " & op & vbCrLf &
            "รหัสลาน      : " & cfg.DepotCode & vbCrLf &
            "ผู้ส่ง        : " & cfg.SenderEmail & vbCrLf &
            "หัวเรื่อง     : " & subj & vbCrLf &
            "  (มาจากแบบ : " & If(kind = "PHOTO", cfg.SubjectPhoto, cfg.SubjectData) & ")" & vbCrLf &
            "เวลา         : " & now.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture) & vbCrLf &
            vbCrLf &
            "ถ้าได้รับอีเมลฉบับนี้ แปลว่าการตั้งค่าส่งอีเมลใช้งานได้แล้ว" & vbCrLf &
            "อีเมลฉบับนี้ไม่ได้ส่งให้สายเรือ และไม่กระทบข้อมูลใบประเมินใด ๆ"

        Dim err As String = MnRMail.Send(cfg, toAddr, subj, body, atts)

        Dim d As New Dictionary(Of String, Object)
        d("to") = toAddr
        d("from") = cfg.SenderEmail
        d("subject") = subj
        d("attachmentCount") = atts.Count
        d("smtpHost") = cfg.SmtpHost
        d("smtpPort") = cfg.SmtpPort

        If err.Length = 0 Then
            MnRDb.Log("MAIL", "INFO", op, Nothing, Nothing,
                      "ส่งอีเมลทดสอบถึง " & toAddr & " สำเร็จ", _user, _src)
            Ok(d, "ส่งอีเมลทดสอบถึง " & toAddr & " แล้ว")
        Else
            d("error") = err
            MnRDb.Log("MAIL", "ERROR", op, Nothing, Nothing,
                      "ส่งอีเมลทดสอบถึง " & toAddr & " ไม่สำเร็จ: " & err, _user, _src)
            Fail("ส่งอีเมลไม่สำเร็จ: " & err, d)
        End If
    End Sub
    Private Function TestFile(rt As String, cfg As MnRCfg, stamp As DateTime,
                              content As String, lineCount As Integer) As Dictionary(Of String, Object)
        Dim f As New Dictionary(Of String, Object)
        f("recordType") = rt
        f("fileName") = "TEST_" & cfg.ResolveFileName(rt, stamp, 1)
        f("recordLength") = MnREdi.Rec(rt).RecordLength
        f("lineCount") = lineCount
        f("byteCount") = cfg.Encoding().GetByteCount(content)
        f("content") = Head(content, 200)
        f("contentTruncated") = (lineCount > 200)
        Return f
    End Function

    ' ตารางว่างที่มีคอลัมน์ครบตามที่ MnREdiBuilder ต้องอ่าน ใช้สร้างข้อมูลสมมติ
    Private Function FakeHeaderTable() As DataTable
        Dim t As New DataTable()
        For Each c As String In New String() {
            "EstimateNo", "GateInNo", "ContainerPrefix", "ContainerNo", "OperatorCode",
            "RevisionNo", "IsoSizeType", "EquipType", "CategoryCode", "BuiltMMYY", "CscReexam",
            "BaseCurrency", "Party", "VesselName", "VoyageNo", "EstimateNote", "UnitOfMeasure",
            "OriginalEstimateNo", "Complete", "MaterialCode"}
            t.Columns.Add(c, GetType(String))
        Next
        For Each c As String In New String() {"Rate", "LabourTaxPct", "MaterialTaxPct", "MaxGrossWeight", "OriginalAmount"}
            t.Columns.Add(c, GetType(Decimal))
        Next
        ' CompletionDate = วันซ่อมเสร็จ ใช้สร้าง GATEIN (คู่มือข้อ 4.4)
        For Each c As String In New String() {"EstimateDate", "GateInDate", "OriginalEstimateDate",
                                              "CompletionDate"}
            t.Columns.Add(c, GetType(DateTime))
        Next
        Return t
    End Function

    Private Function FakeLineTable() As DataTable
        Dim t As New DataTable()
        t.Columns.Add("SeqNo", GetType(Integer))
        t.Columns.Add("RepeatQty", GetType(Integer))
        For Each c As String In New String() {
            "LocationCode", "CompCode", "PartCode", "DamageCode", "RepairCode",
            "DamageType", "Party", "UnitOfMeasure", "LineNote"}
            t.Columns.Add(c, GetType(String))
        Next
        For Each c As String In New String() {"Lenght", "Width", "Height", "Manhours", "Material"}
            t.Columns.Add(c, GetType(Decimal))
        Next
        Return t
    End Function

    ' ========================================================================
    '  helper — อ่าน request
    ' ========================================================================
    Private Function S(key As String) As String
        Dim v As String = _ctx.Request(key)
        If v Is Nothing Then Return ""
        Return v
    End Function

    Private Function Num(key As String, dflt As Integer) As Integer
        Dim n As Integer
        If Integer.TryParse(S(key), n) Then Return n
        Return dflt
    End Function

    ' เหมือน Num แต่รับทศนิยม — ขนาดแผลเป็นทศนิยมได้ (เช่น 7.5 ซม.)
    ' บังคับ InvariantCulture เพราะค่ามาจาก query string ซึ่งใช้จุดเสมอ
    ' ถ้าปล่อยตาม culture ของเครื่อง เซิร์ฟเวอร์ที่ตั้งเป็นคอมมาจะอ่าน "7.5" ไม่ออก
    Private Function NumD(key As String, dflt As Double) As Double
        Dim n As Double
        If Double.TryParse(S(key), NumberStyles.Any, CultureInfo.InvariantCulture, n) Then Return n
        Return dflt
    End Function

    Private Function DateOrNull(key As String, Optional endExclusive As Boolean = False) As Object
        Dim s_ As String = S(key).Trim()
        If s_.Length = 0 Then Return Nothing
        Dim d As DateTime
        If Not DateTime.TryParseExact(s_, New String() {"yyyy-MM-dd", "yyyy-MM-dd HH:mm:ss", "dd/MM/yyyy"},
                                      CultureInfo.InvariantCulture, DateTimeStyles.None, d) Then
            If Not DateTime.TryParse(s_, CultureInfo.InvariantCulture, DateTimeStyles.None, d) Then Return Nothing
        End If
        ' ช่วงวันที่ฝั่งปลายรับเป็นวันนั้นทั้งวัน จึงบวก 1 วันแล้วใช้เงื่อนไข < เสมอ
        If endExclusive AndAlso d.TimeOfDay.Ticks = 0 Then d = d.AddDays(1)
        Return d
    End Function

    Private _body As Dictionary(Of String, Object)
    Private _bodyRead As Boolean

    Private Function ReadBody() As Dictionary(Of String, Object)
        If _bodyRead Then Return _body
        _bodyRead = True
        Try
            _ctx.Request.InputStream.Position = 0
            Using sr As New StreamReader(_ctx.Request.InputStream, Encoding.UTF8)
                Dim raw As String = sr.ReadToEnd()
                If raw.Trim().Length = 0 Then Return Nothing
                Dim ser As New JavaScriptSerializer()
                ser.MaxJsonLength = Integer.MaxValue
                _body = TryCast(ser.DeserializeObject(raw), Dictionary(Of String, Object))
            End Using
        Catch
            _body = Nothing
        End Try
        Return _body
    End Function

    Private Shared Function JS(d As Dictionary(Of String, Object), key As String) As String
        If d Is Nothing OrElse Not d.ContainsKey(key) OrElse d(key) Is Nothing Then Return ""
        Return Convert.ToString(d(key)).Trim()
    End Function

    Private Shared Function JD(d As Dictionary(Of String, Object), key As String) As Decimal
        Dim v As Decimal
        If Decimal.TryParse(JS(d, key), NumberStyles.Any, CultureInfo.InvariantCulture, v) Then Return v
        Return 0D
    End Function

    Private Shared Function JBool(d As Dictionary(Of String, Object), key As String) As Boolean
        Dim s_ As String = JS(d, key).ToUpperInvariant()
        Return s_ = "TRUE" OrElse s_ = "1" OrElse s_ = "Y" OrElse s_ = "T"
    End Function

    Private Shared Function JDate(d As Dictionary(Of String, Object), key As String, dflt As DateTime) As DateTime
        Dim v As DateTime
        If DateTime.TryParse(JS(d, key), CultureInfo.InvariantCulture, DateTimeStyles.None, v) Then Return v
        Return dflt
    End Function

    Private Shared Function JDateOrNull(d As Dictionary(Of String, Object), key As String) As Object
        Dim v As DateTime
        If DateTime.TryParse(JS(d, key), CultureInfo.InvariantCulture, DateTimeStyles.None, v) Then Return v
        Return Nothing
    End Function

    Private Shared Function Dflt(v As String, dv As String) As String
        If String.IsNullOrEmpty(v) Then Return dv
        Return v
    End Function

    Private Shared Function Head(s As String, maxLines As Integer) As String
        If String.IsNullOrEmpty(s) Then Return ""
        Dim parts As String() = s.Replace(vbCrLf, vbLf).Split(ControlChars.Lf)
        If parts.Length <= maxLines Then Return s
        Return String.Join(vbCrLf, parts, 0, maxLines)
    End Function

    ' แปลงบรรทัดที่ client ส่งมาเป็น DataTable เพื่อใช้ MnRCalc ตัวเดียวกับที่คำนวณตอนสร้าง EDI
    Private Shared Function LinesToTable(ll As List(Of Dictionary(Of String, Object))) As DataTable
        Dim t As New DataTable()
        t.Columns.Add("Manhours", GetType(Decimal))
        t.Columns.Add("Material", GetType(Decimal))
        t.Columns.Add("RepeatQty", GetType(Integer))
        t.Columns.Add("DamageType", GetType(String))
        For Each d As Dictionary(Of String, Object) In ll
            Dim r As DataRow = t.NewRow()
            r("Manhours") = JD(d, "Manhours")
            r("Material") = JD(d, "Material")
            Dim rep As Integer = CInt(JD(d, "RepeatQty"))
            r("RepeatQty") = If(rep <= 0, 1, rep)
            r("DamageType") = Dflt(JS(d, "DamageType").ToUpperInvariant(), "DMG")
            t.Rows.Add(r)
        Next
        Return t
    End Function

    ' ========================================================================
    '  helper — ตอบกลับ
    ' ========================================================================
    Private Shared Function Row(r As DataRow) As Dictionary(Of String, Object)
        Dim d As New Dictionary(Of String, Object)
        For Each c As DataColumn In r.Table.Columns
            If r.IsNull(c) Then
                d(c.ColumnName) = Nothing
            ElseIf c.DataType Is GetType(DateTime) Then
                d(c.ColumnName) = DirectCast(r(c), DateTime).ToString("yyyy-MM-dd HH:mm:ss")
            ElseIf c.DataType Is GetType(String) Then
                d(c.ColumnName) = Convert.ToString(r(c)).TrimEnd()
            Else
                d(c.ColumnName) = r(c)
            End If
        Next
        Return d
    End Function

    Private Shared Function Rows(t As DataTable) As List(Of Object)
        Dim list As New List(Of Object)()
        If t Is Nothing Then Return list
        For Each r As DataRow In t.Rows
            list.Add(Row(r))
        Next
        Return list
    End Function

    Private Shared Function TotalsObj(t As MnRTotals) As Dictionary(Of String, Object)
        Dim d As New Dictionary(Of String, Object)
        d("hours") = t.Hours
        d("labour") = t.Labour
        d("material") = t.Material
        d("damage") = t.Damage
        d("wearTear") = t.WearTear
        d("improper") = t.Improper
        d("cleaning") = t.Cleaning
        d("labourTax") = t.LabourTax
        d("materialTax") = t.MaterialTax
        d("tax") = t.Tax
        d("subTotal") = t.SubTotal
        d("total") = t.Total
        Return d
    End Function

    Private Sub Ok(data As Object, message As String)
        Write(True, message, data)
    End Sub

    Private Sub Fail(message As String, Optional data As Object = Nothing)
        Write(False, message, data)
    End Sub

    Private Sub Write(success As Boolean, message As String, data As Object)
        Dim d As New Dictionary(Of String, Object)
        d("success") = success
        d("message") = If(message, "")
        d("data") = data
        Dim ser As New JavaScriptSerializer()
        ser.MaxJsonLength = Integer.MaxValue
        _ctx.Response.Write(ser.Serialize(d))
    End Sub

    Public ReadOnly Property IsReusable() As Boolean Implements IHttpHandler.IsReusable
        Get
            Return False
        End Get
    End Property

End Class

Public Class MnRPermissionException : Inherits Exception
    Public Sub New(message As String)
        MyBase.New(message)
    End Sub
End Class
