' ============================================================================
'  MnRCore.vb — แกนกลางของระบบ M&R (EOR)
'  ใช้ร่วมกันโดยทุกหน้าในโฟลเดอร์นี้ ด้วย  <%@ Assembly Src="MnRCore.vb" %>
'  (รูปแบบเดียวกับ EvalCommon.vb ที่ใช้อยู่แล้วในโปรเจกต์นี้)
'
'  เนื้อหา
'    MnRDb    — ต่อฐานข้อมูล / query / log   (ใช้ db_dcmsConnectionString ตัวเดียวกับหน้าอื่น
'                แล้วอ้าง cross-database ด้วยชื่อสามส่วน Report.dbo.xxx เหมือนโค้ดเดิม)
'    MnRCode  — รหัสมาตรฐาน CEDEX จาก Report.dbo.MnR_Code
'    MnRCfg   — ค่าตั้งการส่ง EDI จาก Report.dbo.MnR_EdiConfig
'    MnREdi   — อ่าน edi-layout.json แล้วประกอบบรรทัด fixed-width ของ ONE
'    MnRCalc  — คำนวณยอดใบประเมิน (ค่าแรง/ค่าของ/ภาษี/แยกตามสาเหตุ)
'    MnRAuth  — ตรวจ API key
' ============================================================================
Imports System
Imports System.Collections.Generic
Imports System.Data
Imports System.Data.SqlClient
Imports System.Configuration
Imports System.Globalization
Imports System.IO
Imports System.Text
Imports System.Web
Imports System.Web.Caching
Imports System.Web.Script.Serialization

' ============================================================================
'  MnRDb
' ============================================================================
Public NotInheritable Class MnRDb

    Private Sub New()
    End Sub

    Public Shared ReadOnly Property ConnString() As String
        Get
            Return ConfigurationManager.ConnectionStrings("db_dcmsConnectionString").ConnectionString
        End Get
    End Property

    Public Shared Function Conn() As SqlConnection
        Return New SqlConnection(ConnString)
    End Function

    ' pairs รับเป็นคู่สลับกัน: ชื่อพารามิเตอร์, ค่า, ชื่อ, ค่า, ...
    ' Nothing -> DBNull เท่านั้น
    '
    ' ⚠ ห้ามแปลงสตริงว่าง ("") เป็น DBNull
    '   เคยทำแบบนั้นเพราะคิดว่าเก็บ NULL สวยกว่าเก็บ '' แต่มันพังเงียบ ๆ ทุกคิวรี่
    '   ที่ใช้รูปแบบ "ไม่ส่งค่ามา = ไม่กรอง" ซึ่งมีอยู่เกือบทุกหน้าในระบบนี้:
    '       WHERE (@gin = '' OR RTRIM(c.GateInNo) = @gin)
    '   ถ้า @gin เป็น NULL เงื่อนไขจะได้ NULL ไม่ใช่ True แถวทั้งหมดถูกกรองทิ้ง
    '   อาการคือ "ค้นไม่เจอ" ทั้งที่ข้อมูลมีอยู่จริง และไม่มี error ให้เห็นเลย
    '   (วัดแล้ว: ส่ง '' ได้ 1 แถว / ส่ง DBNull ได้ 0 แถว จากข้อมูลชุดเดียวกัน)
    '   กระทบ lookup, estimate.list, logs, codes
    '
    '   ผลข้างเคียงที่ยอมรับได้: ช่องข้อความที่คนคีย์เว้นว่าง จะถูกเก็บเป็น ''
    '   แทน NULL ซึ่งตรงกับตารางเดิมของระบบที่เป็น char และเก็บ '' อยู่แล้ว
    '   และทุกที่ที่อ่านค่าก็ผ่าน MnRDb.S() / ISNULL() ซึ่งรับได้ทั้งสองแบบ
    Public Shared Sub Bind(cmd As SqlCommand, ParamArray pairs As Object())
        If pairs Is Nothing Then Return
        Dim i As Integer = 0
        While i + 1 < pairs.Length
            Dim name As String = Convert.ToString(pairs(i))
            If Not name.StartsWith("@") Then name = "@" & name
            Dim v As Object = pairs(i + 1)
            If v Is Nothing Then v = DBNull.Value
            cmd.Parameters.AddWithValue(name, v)
            i += 2
        End While
    End Sub

    Public Shared Function Query(sql As String, ParamArray pairs As Object()) As DataTable
        Dim dt As New DataTable()
        Using cn As SqlConnection = Conn()
            Using cmd As New SqlCommand(sql, cn)
                cmd.CommandTimeout = 90
                Bind(cmd, pairs)
                cn.Open()
                Using rd As SqlDataReader = cmd.ExecuteReader()
                    dt.Load(rd)
                End Using
            End Using
        End Using
        Return dt
    End Function

    Public Shared Function Scalar(sql As String, ParamArray pairs As Object()) As Object
        Using cn As SqlConnection = Conn()
            Using cmd As New SqlCommand(sql, cn)
                cmd.CommandTimeout = 90
                Bind(cmd, pairs)
                cn.Open()
                Return cmd.ExecuteScalar()
            End Using
        End Using
    End Function

    Public Shared Function Exec(sql As String, ParamArray pairs As Object()) As Integer
        Using cn As SqlConnection = Conn()
            Using cmd As New SqlCommand(sql, cn)
                cmd.CommandTimeout = 90
                Bind(cmd, pairs)
                cn.Open()
                Return cmd.ExecuteNonQuery()
            End Using
        End Using
    End Function

    ' เลขรันแบบกันคนคีย์พร้อมกัน: UPDATE แถวเดียวแล้วคืนค่าใหม่ออกมาใน statement เดียว
    Public Shared Function NextRunNo(runKey As String) As Integer
        Const sql As String =
            "DECLARE @o TABLE (n int); " &
            "UPDATE Report.dbo.MnR_Running SET LastNo = LastNo + 1, UpdateDate = GETDATE() " &
            "  OUTPUT inserted.LastNo INTO @o WHERE RunKey = @k; " &
            "IF NOT EXISTS (SELECT 1 FROM @o) BEGIN " &
            "  INSERT INTO Report.dbo.MnR_Running (RunKey, LastNo, UpdateDate) VALUES (@k, 1, GETDATE()); " &
            "  INSERT INTO @o (n) VALUES (1); END " &
            "SELECT TOP 1 n FROM @o;"
        Dim o As Object = Scalar(sql, "@k", runKey)
        If o Is Nothing OrElse o Is DBNull.Value Then Return 0
        Return Convert.ToInt32(o)
    End Function

    ' เขียน log — ห่อ Try ไว้ทั้งก้อน เพราะ log ล้มเหลวไม่ควรทำให้งานหลักล้ม
    Public Shared Sub Log(action As String, level As String, operatorCode As String,
                          estimateNo As String, batchNo As String, message As String,
                          byUser As String, sourceApp As String)
        Try
            Const sql As String =
                "INSERT INTO Report.dbo.MnR_EdiLog " &
                " (Level, Action, OperatorCode, EstimateNo, BatchNo, Message, ByUser, SourceApp) " &
                "VALUES (@lv, @ac, @op, @es, @ba, @ms, @us, @sa)"
            Exec(sql,
                 "@lv", If(String.IsNullOrEmpty(level), "INFO", level),
                 "@ac", action,
                 "@op", operatorCode,
                 "@es", estimateNo,
                 "@ba", batchNo,
                 "@ms", Trunc(message, 2000),
                 "@us", byUser,
                 "@sa", sourceApp)
        Catch
            ' ตั้งใจกลืน — ดูรายละเอียดจาก Windows Event Log ของ IIS แทนถ้า log ตารางนี้พัง
        End Try
    End Sub

    Public Shared Function Trunc(s As String, n As Integer) As String
        If s Is Nothing Then Return Nothing
        If s.Length <= n Then Return s
        Return s.Substring(0, n)
    End Function

    Public Shared Function S(row As DataRow, col As String) As String
        If row Is Nothing OrElse Not row.Table.Columns.Contains(col) Then Return ""
        If row.IsNull(col) Then Return ""
        Return Convert.ToString(row(col)).Trim()
    End Function

    Public Shared Function D(row As DataRow, col As String) As Decimal
        If row Is Nothing OrElse Not row.Table.Columns.Contains(col) Then Return 0D
        If row.IsNull(col) Then Return 0D
        Dim v As Decimal
        If Decimal.TryParse(Convert.ToString(row(col)), NumberStyles.Any, CultureInfo.InvariantCulture, v) Then Return v
        Return 0D
    End Function

    Public Shared Function I(row As DataRow, col As String) As Integer
        Return CInt(Math.Round(D(row, col)))
    End Function

End Class

' ============================================================================
'  MnRCode — รหัส CEDEX
' ============================================================================
Public NotInheritable Class MnRCode

    Private Sub New()
    End Sub

    ' CodeKind ที่ใช้: LOC ตำแหน่ง, CMP ชิ้นส่วน, DMG ลักษณะเสียหาย,
    '                  RPR วิธีซ่อม, TYP ประเภทสาเหตุ, UOM หน่วยวัด
    Public Shared Function List(kind As String, operatorCode As String) As DataTable
        ' PartName / CategoryName มีค่าเฉพาะ CodeKind = 'CMP'
        ' หน้าคีย์เอา PartName ไปทำตัวเลือกชั้นแรก (ชิ้นส่วนมี 809 รหัส เลื่อนหาไม่ไหว
        ' เลือก Part ก่อนเหลือ 5-111 รหัส) และใช้ CategoryName กรองตามชนิดตู้
        Const sql As String =
            "SELECT RTRIM(Code) AS Code, NameEn, NameTh, StdHours, StdMaterial, " &
            "       ISNULL(PartName,'') AS PartName, ISNULL(CategoryName,'') AS CategoryName " &
            "FROM Report.dbo.MnR_Code " &
            "WHERE CodeKind = @k AND IsActive = 1 " &
            "  AND (OperatorCode IS NULL OR LTRIM(RTRIM(OperatorCode)) = '' OR OperatorCode = @op) " &
            "ORDER BY ISNULL(SortNo, 9999), Code"
        Return MnRDb.Query(sql, "@k", kind, "@op", If(operatorCode, ""))
    End Function

    Public Shared Function Exists(kind As String, code As String) As Boolean
        If String.IsNullOrEmpty(code) Then Return False
        Dim o As Object = MnRDb.Scalar(
            "SELECT 1 FROM Report.dbo.MnR_Code WHERE CodeKind = @k AND Code = @c AND IsActive = 1",
            "@k", kind, "@c", code.Trim())
        Return o IsNot Nothing AndAlso o IsNot DBNull.Value
    End Function

End Class

' ============================================================================
'  MnRCfg — ค่าตั้งการส่ง EDI
' ============================================================================
Public Class MnRCfg

    Public Property OperatorCode As String = ""
    Public Property ConfigName As String = ""
    Public Property DepotCode As String = ""
    Public Property LessorCode As String = ""
    Public Property ShopCode As String = ""
    Public Property BaseCurrency As String = "THB"
    Public Property LabourRate As Decimal = 0D
    Public Property LabourTaxPct As Decimal = 7D
    Public Property MaterialTaxPct As Decimal = 7D
    Public Property DefaultUom As String = "MMT"
    Public Property TariffCode As String = ""
    ' ---- ส่งอีเมล ----
    ' ONE รับไฟล์ทางอีเมลอย่างเดียว และต้องส่งจากที่อยู่ที่ลงทะเบียนไว้เท่านั้น
    Public Property SmtpHost As String = ""
    Public Property SmtpPort As Integer = 587
    Public Property SmtpUser As String = ""
    Public Property SmtpPassword As String = ""
    Public Property SmtpSsl As Boolean = True
    Public Property SenderEmail As String = ""
    Public Property SenderName As String = ""
    Public Property DataMailTo As String = ""
    Public Property MailCc As String = ""
    Public Property SubjectData As String = "ONE EDI Registration {DEPOT}"
    Public Property SubjectPhoto As String = "{DEPOT}-{EST}-{LINE}"
    Public Property Transport As String = "FILE"
    Public Property FolderPath As String = ""
    Public Property ArchivePath As String = ""
    ' ONE_EDI_GUIDE_v101 ข้อ 4.1 กำหนดว่าชื่อไฟล์ต้องเป็น WESTIM***.*** / WESTIMDT***.*** /
    ' GATEIN***.*** คือต้อง "ขึ้นต้น" ด้วยชื่อเรคคอร์ด รูปแบบตั้งต้นนี้จึงเอา {REC} ไว้หน้าสุด
    Public Property FilePattern As String = "{REC}_{DEPOT}_{yyyy}{MM}{dd}{HH}{mm}{ss}.txt"
    Public Property LineEnding As String = "CRLF"
    Public Property FileEncoding As String = "ASCII"
    Public Property PadTrailing As Boolean = True
    Public Property AutoSend As Boolean = False
    Public Property SendOnApprove As Boolean = True
    Public Property IsActive As Boolean = True

    ' อีเมลที่ลงทะเบียนไว้กับ SeaOnline (ONE_EDI_GUIDE_v101 ข้อ 3)
    ' ไฟล์ EDI ต้องส่งออกจาก UploadEmail เท่านั้น ส่งจากอีเมลอื่น ONE ไม่รับ
    Public Property UploadEmail As String = ""
    Public Property ReportEmail As String = ""
    Public Property AdminEmail As String = ""
    ' รหัสผู้ขาย 4 ตัวอักษรท้ายของ depot code (เช่น THLCHKRCA -> KRCA)
    ' ใช้ตั้งหัวเรื่องอีเมลตอนส่งรูป: "vendorCode"-"estimateNo"-"lineNo"
    Public Property VendorCode As String = ""

    ' หัวเรื่องอีเมลสำหรับส่งรูปความเสียหาย (ONE_EDI_GUIDE_v101 ข้อ 4.1 ข้อย่อย 3)
    ' ตัวอย่างในคู่มือ: AABBBXYZA-100323-1
    Public Function PhotoMailSubject(estimateNo As String, lineNo As Integer) As String
        Dim v As String = VendorCode
        If v.Length = 0 Then v = DepotCode
        Return v & "-" & If(estimateNo, "") & "-" & lineNo.ToString(CultureInfo.InvariantCulture)
    End Function

    Public Shared Function Load(operatorCode As String) As MnRCfg
        Dim c As New MnRCfg()
        c.OperatorCode = If(operatorCode, "").Trim().ToUpperInvariant()
        Dim dt As DataTable = MnRDb.Query(
            "SELECT TOP 1 * FROM Report.dbo.MnR_EdiConfig WHERE OperatorCode = @op", "@op", c.OperatorCode)
        If dt.Rows.Count = 0 Then Return c

        Dim r As DataRow = dt.Rows(0)
        c.ConfigName     = MnRDb.S(r, "ConfigName")
        c.DepotCode      = MnRDb.S(r, "DepotCode")
        c.LessorCode     = MnRDb.S(r, "LessorCode")
        c.ShopCode       = MnRDb.S(r, "ShopCode")
        c.BaseCurrency   = Dflt(MnRDb.S(r, "BaseCurrency"), "THB")
        c.LabourRate     = MnRDb.D(r, "LabourRate")
        c.LabourTaxPct   = MnRDb.D(r, "LabourTaxPct")
        c.MaterialTaxPct = MnRDb.D(r, "MaterialTaxPct")
        c.DefaultUom     = Dflt(MnRDb.S(r, "DefaultUom"), "MMT")
        c.TariffCode     = MnRDb.S(r, "TariffCode")
        c.Transport      = Dflt(MnRDb.S(r, "Transport"), "FILE")
        c.FolderPath     = MnRDb.S(r, "FolderPath")
        c.ArchivePath    = MnRDb.S(r, "ArchivePath")
        c.FilePattern    = Dflt(MnRDb.S(r, "FilePattern"), c.FilePattern)
        c.LineEnding     = Dflt(MnRDb.S(r, "LineEnding"), "CRLF")
        c.FileEncoding   = Dflt(MnRDb.S(r, "FileEncoding"), "ASCII")
        c.PadTrailing    = Flag(r, "PadTrailing", True)
        c.AutoSend       = Flag(r, "AutoSend", False)
        c.SendOnApprove  = Flag(r, "SendOnApprove", True)
        c.IsActive       = Flag(r, "IsActive", True)
        c.UploadEmail    = MnRDb.S(r, "UploadEmail")
        c.ReportEmail    = MnRDb.S(r, "ReportEmail")
        c.AdminEmail     = MnRDb.S(r, "AdminEmail")
        ' ไม่ได้ตั้งไว้ ให้เดาจาก 4 ตัวท้ายของรหัสลาน ซึ่งเป็นรหัสผู้ขายตามโครงสร้าง
        ' AABBB + XYZA (AA ประเทศ, BBB เมือง, XYZA รหัสผู้ขาย)
        c.VendorCode     = MnRDb.S(r, "VendorCode")
        If c.VendorCode.Length = 0 AndAlso c.DepotCode.Length >= 4 Then
            c.VendorCode = c.DepotCode.Substring(c.DepotCode.Length - 4)
        End If
        ' ค่าอีเมล — ใส่ค่าตั้งต้นที่ปลอดภัยเมื่อยังไม่ได้ตั้ง
        c.SmtpHost = MnRDb.S(r, "SmtpHost")
        c.SmtpPort = MnRDb.I(r, "SmtpPort")
        If c.SmtpPort <= 0 Then c.SmtpPort = 587
        c.SmtpUser = MnRDb.S(r, "SmtpUser")
        c.SmtpPassword = MnRDb.S(r, "SmtpPassword")
        c.SmtpSsl = Flag(r, "SmtpSsl", True)
        c.SenderEmail = MnRDb.S(r, "SenderEmail")
        c.SenderName = Dflt(MnRDb.S(r, "SenderName"), "KRC M&R")
        c.DataMailTo = MnRDb.S(r, "DataMailTo")
        c.MailCc = MnRDb.S(r, "MailCc")
        c.SubjectData = Dflt(MnRDb.S(r, "SubjectData"), "ONE EDI Registration {DEPOT}")
        c.SubjectPhoto = Dflt(MnRDb.S(r, "SubjectPhoto"), "{DEPOT}-{EST}-{LINE}")
        Return c
    End Function

    Private Shared Function Dflt(v As String, d As String) As String
        If String.IsNullOrEmpty(v) Then Return d
        Return v
    End Function

    Private Shared Function Flag(r As DataRow, col As String, d As Boolean) As Boolean
        If Not r.Table.Columns.Contains(col) OrElse r.IsNull(col) Then Return d
        Return Convert.ToBoolean(r(col))
    End Function

    Public Property NewLine As String
        Get
            If String.Equals(LineEnding, "LF", StringComparison.OrdinalIgnoreCase) Then Return vbLf
            Return vbCrLf
        End Get
        Set(value As String)
            LineEnding = If(value = vbLf, "LF", "CRLF")
        End Set
    End Property

    Public Function Encoding() As Encoding
        If String.Equals(FileEncoding, "UTF8", StringComparison.OrdinalIgnoreCase) Then
            Return New UTF8Encoding(False)
        End If
        Return System.Text.Encoding.ASCII
    End Function

    ' แทน token ในรูปแบบชื่อไฟล์: {REC} {DEPOT} {yyyy} {MM} {dd} {HH} {mm} {ss} {SEQ}
    Public Function ResolveFileName(recordType As String, stamp As DateTime, seq As Integer) As String
        Dim s As String = FilePattern
        s = s.Replace("{REC}", recordType)
        s = s.Replace("{DEPOT}", DepotCode)
        s = s.Replace("{yyyy}", stamp.ToString("yyyy", CultureInfo.InvariantCulture))
        s = s.Replace("{MM}", stamp.ToString("MM", CultureInfo.InvariantCulture))
        s = s.Replace("{dd}", stamp.ToString("dd", CultureInfo.InvariantCulture))
        s = s.Replace("{HH}", stamp.ToString("HH", CultureInfo.InvariantCulture))
        s = s.Replace("{mm}", stamp.ToString("mm", CultureInfo.InvariantCulture))
        s = s.Replace("{ss}", stamp.ToString("ss", CultureInfo.InvariantCulture))
        s = s.Replace("{SEQ}", seq.ToString("00000", CultureInfo.InvariantCulture))
        Return s
    End Function

End Class

' ============================================================================
'  MnREdi — ประกอบบรรทัด fixed-width ตาม edi-layout.json
'  layout ถอดมาจาก ONE EDI FOR REPAIR ESTIMATE APP1 V107.pdf (Appendix I)
'  ตรวจแล้วว่าตำแหน่งทุกฟิลด์เรียงต่อกันไม่มีช่องว่าง และความยาว WESTIMDT = 386
'  ตรงกับไฟล์ตัวอย่าง WESTIMDTsample.txt ทุกตัวอักษร
' ============================================================================
Public Class MnREdiField
    Public Property No As Integer
    Public Property Name As String
    Public Property Pos As Integer          ' เริ่มนับที่ 1
    Public Property Width As Integer
    Public Property Dec As Integer
    Public Property Typ As String           ' C อักขระ / N ตัวเลข / D วันที่ / L T-F
    Public Property Mou As String           ' M บังคับ / O ไม่บังคับ / U ไม่ใช้
    Public Property Desc As String
End Class

Public Class MnREdiRecord
    Public Property Name As String
    Public Property RecordLength As Integer
    Public Property Fields As New List(Of MnREdiField)()

    Private _byName As Dictionary(Of String, MnREdiField)

    Public Function Field(name As String) As MnREdiField
        If _byName Is Nothing Then
            _byName = New Dictionary(Of String, MnREdiField)(StringComparer.OrdinalIgnoreCase)
            For Each f As MnREdiField In Fields
                If Not _byName.ContainsKey(f.Name) Then _byName.Add(f.Name, f)
            Next
        End If
        Dim r As MnREdiField = Nothing
        _byName.TryGetValue(name, r)
        Return r
    End Function
End Class

Public NotInheritable Class MnREdi

    Private Sub New()
    End Sub

    Public Const LayoutVirtualPath As String = "~/Dev/MnR/edi-layout.json"
    Private Const CacheKey As String = "MnREdi.Layout.v1"

    ' ฟิลด์ตัวเลขที่ไฟล์ตัวอย่างเติมศูนย์หน้าแทนช่องว่าง (ที่เหลือชิดขวาเติมช่องว่าง)
    Private Shared ReadOnly ZeroPad As String() = {"WESTIMDT.SCALE"}

    Public Shared Function Layout() As Dictionary(Of String, MnREdiRecord)
        Dim ctx As HttpContext = HttpContext.Current
        If ctx IsNot Nothing Then
            Dim hit As Object = ctx.Cache(CacheKey)
            ' ⚠ ต้องใช้ TryCast ไม่ใช่ DirectCast
            '   ไฟล์ที่โหลดด้วย <%@ Assembly Src %> ถูกคอมไพล์เป็น assembly ที่สร้างตอนรัน
            '   พอแก้ไฟล์ ASP.NET สร้าง assembly ใหม่ แต่ของที่ค้างอยู่ใน Cache
            '   ยังเป็นชนิดของ assembly เก่า ชื่อคลาสเหมือนกันเป๊ะแต่คนละชนิดในสายตา CLR
            '   DirectCast จะพังด้วยข้อความที่อ่านแล้วงง:
            '     "Dictionary`2[String,MnREdiRecord] cannot be cast to
            '      Dictionary`2[String,MnREdiRecord]"
            '   TryCast คืน Nothing แทนที่จะโยน error แล้วเราสร้างใหม่จากไฟล์ จบเรื่อง
            Dim cached As Dictionary(Of String, MnREdiRecord) =
                TryCast(hit, Dictionary(Of String, MnREdiRecord))
            If cached IsNot Nothing Then Return cached
            If hit IsNot Nothing Then ctx.Cache.Remove(CacheKey)
        End If

        Dim path As String = HttpContext.Current.Server.MapPath(LayoutVirtualPath)
        Dim json As String = IO.File.ReadAllText(path, System.Text.Encoding.UTF8)
        Dim ser As New JavaScriptSerializer()
        ser.MaxJsonLength = Integer.MaxValue
        Dim root As Dictionary(Of String, Object) =
            DirectCast(ser.DeserializeObject(json), Dictionary(Of String, Object))

        Dim result As New Dictionary(Of String, MnREdiRecord)(StringComparer.OrdinalIgnoreCase)
        Dim recs As Dictionary(Of String, Object) =
            DirectCast(root("records"), Dictionary(Of String, Object))

        For Each kv As KeyValuePair(Of String, Object) In recs
            Dim d As Dictionary(Of String, Object) = DirectCast(kv.Value, Dictionary(Of String, Object))
            Dim rec As New MnREdiRecord()
            rec.Name = kv.Key
            rec.RecordLength = Convert.ToInt32(d("recordLength"))
            For Each o As Object In DirectCast(d("fields"), Object())
                Dim fd As Dictionary(Of String, Object) = DirectCast(o, Dictionary(Of String, Object))
                Dim f As New MnREdiField()
                f.No    = Convert.ToInt32(fd("no"))
                f.Name  = Convert.ToString(fd("name"))
                f.Pos   = Convert.ToInt32(fd("pos"))
                f.Width = Convert.ToInt32(fd("width"))
                f.Dec   = Convert.ToInt32(fd("dec"))
                f.Typ   = Convert.ToString(fd("type"))
                f.Mou   = Convert.ToString(fd("mou"))
                f.Desc  = Convert.ToString(fd("desc"))
                rec.Fields.Add(f)
            Next
            result.Add(kv.Key, rec)
        Next

        If ctx IsNot Nothing Then
            ctx.Cache.Insert(CacheKey, result, New CacheDependency(path),
                             Caching.Cache.NoAbsoluteExpiration, TimeSpan.FromHours(12),
                             CacheItemPriority.Normal, Nothing)
        End If
        Return result
    End Function

    Public Shared Function Rec(recordType As String) As MnREdiRecord
        Dim all As Dictionary(Of String, MnREdiRecord) = Layout()
        Dim r As MnREdiRecord = Nothing
        If Not all.TryGetValue(recordType, r) Then
            Throw New ArgumentException("ไม่รู้จักเรคคอร์ด EDI ชนิด '" & recordType & "'")
        End If
        Return r
    End Function

    ' ------------------------------------------------------------------
    '  จัดค่าหนึ่งค่าให้พอดีช่องของมัน
    '    C  ชิดซ้าย เติมช่องว่างท้าย ยาวเกินตัดท้าย
    '    N  ชิดขวา เติมช่องว่างหน้า (ยกเว้นที่อยู่ใน ZeroPad ให้เติมศูนย์)
    '       ค่าว่างของฟิลด์บังคับ = 0 ตามที่สเปกระบุ Default=0
    '    D  YYYYMMDD ว่างได้ถ้าไม่ใช่ฟิลด์บังคับ
    '    L  T / F
    ' ------------------------------------------------------------------
    Public Shared Function FormatField(recName As String, f As MnREdiField, value As Object) As String
        Dim w As Integer = f.Width
        Dim typ As String = If(f.Typ, "C").ToUpperInvariant()

        Select Case typ

            Case "N"
                Dim dv As Decimal = 0D
                Dim blank As Boolean = (value Is Nothing OrElse value Is DBNull.Value _
                                        OrElse Convert.ToString(value).Trim().Length = 0)
                If Not blank Then
                    If Not Decimal.TryParse(Convert.ToString(value), NumberStyles.Any,
                                            CultureInfo.InvariantCulture, dv) Then dv = 0D
                End If
                ' ฟิลด์ไม่บังคับและไม่มีค่า ปล่อยว่างไว้ (ตรงตามไฟล์ตัวอย่าง เช่น SUPPLYTIREAMT)
                If blank AndAlso String.Equals(f.Mou, "U", StringComparison.OrdinalIgnoreCase) _
                           AndAlso Not IsZeroPad(recName, f) Then
                    Return New String(" "c, w)
                End If
                Dim s As String = dv.ToString("F" & f.Dec.ToString(CultureInfo.InvariantCulture),
                                              CultureInfo.InvariantCulture)
                If s.Length > w Then
                    ' ยาวเกินช่อง — ตัดหน้าทิ้งจะได้เลขผิดความหมาย จึงโยน error ให้คนแก้ข้อมูลต้นทาง
                    Throw New InvalidOperationException(
                        "ค่า " & s & " ยาวเกินช่อง " & recName & "." & f.Name & " (" & w.ToString() & " ตัวอักษร)")
                End If
                If IsZeroPad(recName, f) Then Return s.PadLeft(w, "0"c)
                Return s.PadLeft(w, " "c)

            Case "D"
                If value Is Nothing OrElse value Is DBNull.Value Then Return New String(" "c, w)
                Dim dt As DateTime
                If TypeOf value Is DateTime Then
                    dt = DirectCast(value, DateTime)
                ElseIf Not DateTime.TryParse(Convert.ToString(value), CultureInfo.InvariantCulture,
                                             DateTimeStyles.None, dt) Then
                    Return New String(" "c, w)
                End If
                Return dt.ToString("yyyyMMdd", CultureInfo.InvariantCulture).PadRight(w).Substring(0, w)

            Case "L"
                Dim b As Boolean = False
                If value IsNot Nothing AndAlso value IsNot DBNull.Value Then
                    Dim sv As String = Convert.ToString(value).Trim().ToUpperInvariant()
                    b = (sv = "T" OrElse sv = "TRUE" OrElse sv = "Y" OrElse sv = "1")
                End If
                Return If(b, "T", "F").PadRight(w).Substring(0, w)

            Case Else   ' C
                Dim s As String = If(value Is Nothing OrElse value Is DBNull.Value, "", Convert.ToString(value))
                ' EDI ของ ONE เป็น ASCII — อักขระไทยจะกลายเป็น ? จึงกรองทิ้งที่ต้นทางให้เห็นชัด
                s = Ascii(s)
                If s.Length > w Then s = s.Substring(0, w)
                Return s.PadRight(w, " "c)

        End Select
    End Function

    Private Shared Function IsZeroPad(recName As String, f As MnREdiField) As Boolean
        Dim key As String = recName & "." & f.Name
        For Each z As String In ZeroPad
            If String.Equals(z, key, StringComparison.OrdinalIgnoreCase) Then Return True
        Next
        Return False
    End Function

    ' แทนอักขระที่ ASCII ไม่มีด้วยช่องว่าง เพื่อไม่ให้ความยาวบรรทัดเพี้ยน
    Public Shared Function Ascii(s As String) As String
        If String.IsNullOrEmpty(s) Then Return ""
        Dim sb As New StringBuilder(s.Length)
        For Each ch As Char In s
            If AscW(ch) >= 32 AndAlso AscW(ch) <= 126 Then
                sb.Append(ch)
            Else
                sb.Append(" "c)
            End If
        Next
        Return sb.ToString()
    End Function

    ' ------------------------------------------------------------------
    '  ประกอบบรรทัดเดียว
    '  values คีย์คือชื่อฟิลด์ตามสเปก (เช่น "TRNSXN") ฟิลด์ที่ไม่ส่งมาจะถูกเติมค่าว่าง
    '  padTrailing = False จะตัดช่องว่างท้ายบรรทัดทิ้ง (ไฟล์ตัวอย่างของ ONE บางไฟล์ตัดท้าย)
    ' ------------------------------------------------------------------
    Public Shared Function BuildLine(recordType As String,
                                     values As IDictionary(Of String, Object),
                                     padTrailing As Boolean) As String
        ' ห้ามตั้งชื่อตัวแปรนี้ว่า rec — VB ไม่สนตัวพิมพ์ใหญ่เล็ก จะไปชนกับฟังก์ชัน Rec()
        ' แล้วคอมไพเลอร์จะเข้าใจว่าเรากำลัง index ตัวแปร (BC30367)
        Dim layoutRec As MnREdiRecord = Rec(recordType)
        Dim sb As New StringBuilder(layoutRec.RecordLength)

        For Each f As MnREdiField In layoutRec.Fields
            ' ยืนยันว่าตำแหน่งที่กำลังจะเขียนตรงกับที่สเปกบอก — กัน layout เพี้ยนแบบเงียบ ๆ
            If sb.Length + 1 <> f.Pos Then
                Throw New InvalidOperationException(
                    "ตำแหน่งฟิลด์ไม่ตรงสเปกที่ " & recordType & "." & f.Name &
                    " คาด " & f.Pos.ToString() & " แต่กำลังจะเขียนที่ " & (sb.Length + 1).ToString())
            End If
            Dim v As Object = Nothing
            If values IsNot Nothing Then values.TryGetValue(f.Name, v)
            sb.Append(FormatField(recordType, f, v))
        Next

        Dim line As String = sb.ToString()
        If line.Length <> layoutRec.RecordLength Then
            Throw New InvalidOperationException(
                "ความยาวบรรทัด " & recordType & " ได้ " & line.Length.ToString() &
                " ตัวอักษร แต่สเปกกำหนด " & layoutRec.RecordLength.ToString())
        End If
        If Not padTrailing Then line = line.TrimEnd()
        Return line
    End Function

    ' ตรวจว่าค่าที่เตรียมไว้ครบฟิลด์บังคับหรือยัง คืนรายการชื่อฟิลด์ที่ยังขาด
    Public Shared Function MissingMandatory(recordType As String,
                                            values As IDictionary(Of String, Object)) As List(Of String)
        Dim miss As New List(Of String)()
        For Each f As MnREdiField In Rec(recordType).Fields
            If Not String.Equals(f.Mou, "M", StringComparison.OrdinalIgnoreCase) Then Continue For
            ' ฟิลด์ตัวเลขบังคับมี Default=0 อยู่แล้ว ไม่ถือว่าขาด
            If String.Equals(f.Typ, "N", StringComparison.OrdinalIgnoreCase) Then Continue For
            Dim v As Object = Nothing
            If values IsNot Nothing Then values.TryGetValue(f.Name, v)
            If v Is Nothing OrElse v Is DBNull.Value OrElse Convert.ToString(v).Trim().Length = 0 Then
                miss.Add(f.Name)
            End If
        Next
        Return miss
    End Function

End Class

' ============================================================================
'  MnRCalc — คำนวณยอด
'  ค่าแรงบรรทัด = ชั่วโมง x จำนวนซ้ำ x เรทต่อชั่วโมง
'  ค่าของบรรทัด = ค่าอุปกรณ์ที่คีย์ไว้ x จำนวนซ้ำ
'  ยอดแยกตามสาเหตุใช้ EstimateD.DamageType (DM / WT / IM / CL)
' ============================================================================
Public Class MnRTotals
    Public Property Hours As Decimal
    Public Property Labour As Decimal
    Public Property Material As Decimal
    Public Property Damage As Decimal
    Public Property WearTear As Decimal
    Public Property Improper As Decimal
    Public Property Cleaning As Decimal
    Public Property LabourTax As Decimal
    Public Property MaterialTax As Decimal

    Public ReadOnly Property Tax As Decimal
        Get
            Return LabourTax + MaterialTax
        End Get
    End Property

    Public ReadOnly Property SubTotal As Decimal
        Get
            Return Labour + Material
        End Get
    End Property

    ' ⚠ ยอดรวมของใบประเมิน "ไม่บวกภาษี"
    '
    '   ตรวจกับใบจริงของ ONE (THLCHKRC5-102640) แล้ว:
    '     หัวใบตั้ง Labour Tax% = 7 และ Material Tax% = 0
    '     แถวสรุปออกมาเป็น  Labour 60 · Material 150 · Tax 0 · Total 210
    '   คือ 7% ไม่ถูกนำมาคิดในใบประเมินเลย Total = Labour + Material เท่านั้น
    '
    '   แปลว่าเปอร์เซ็นต์ภาษีที่หัวใบเป็นค่าตั้งไว้สำหรับตอนออกใบแจ้งหนี้
    '   ไม่ใช่ตอนประเมินราคา ใบประเมินจึงต้องส่งยอดก่อนภาษีให้สายเรืออนุมัติ
    '
    '   ค่า LabourTax / MaterialTax ยังคำนวณและเก็บไว้ เผื่อขั้นตอนวางบิลต้องใช้
    '   แต่ไม่เอามารวมใน Total
    Public ReadOnly Property Total As Decimal
        Get
            Return SubTotal
        End Get
    End Property
End Class

Public NotInheritable Class MnRCalc

    Private Sub New()
    End Sub

    Public Shared Function Round2(v As Decimal) As Decimal
        Return Math.Round(v, 2, MidpointRounding.AwayFromZero)
    End Function

    ' lines ต้องมีคอลัมน์ Manhours, RepeatQty, Material, DamageType
    Public Shared Function Totals(lines As DataTable, rate As Decimal,
                                  labourTaxPct As Decimal, materialTaxPct As Decimal) As MnRTotals
        Dim t As New MnRTotals()
        If lines Is Nothing Then Return t

        For Each r As DataRow In lines.Rows
            ' ⚠ Repeat ไม่เข้าสูตรคิดเงิน
            '   เดิมคูณ Repeat เข้าไปทั้งค่าแรงและค่าของ ซึ่งไม่ตรงกับ SeaOnline ของ ONE
            '   ตรวจกับใบจริง THLCHKRC5-102640 แล้ว:
            '     แถว 2  Hour 0.25  Repeat 14  Rate 80  →  ONE ออก Labour = 20
            '     ถ้าคูณ Repeat จะได้ 280 ซึ่งผิดไป 14 เท่า
            '     Material ก็เหมือนกัน — ช่อง Material คือยอดรวมของบรรทัดนั้นอยู่แล้ว
            '   Repeat เป็นจำนวนครั้งที่พบความเสียหายแบบเดียวกัน ใช้รายงานอย่างเดียว
            '   คนคีย์เป็นคนรวมชั่วโมง/ค่าของทั้งหมดมาใส่เองตั้งแต่ต้น
            '     Labour   = Manhours * Rate
            '     Material = Material (ตามที่คีย์)
            Dim hrs As Decimal = MnRDb.D(r, "Manhours")
            Dim lab As Decimal = Round2(hrs * rate)
            Dim mat As Decimal = Round2(MnRDb.D(r, "Material"))

            t.Hours += hrs
            t.Labour += lab
            t.Material += mat

            ' รหัสตามที่ ONE แสดงบนหน้าจอจริง DMG / W/T / I/R / CLE
            ' รับรหัสชุดเก่าที่เคยใช้ (DM/WT/IM/CL) ไว้ด้วย เผื่อมีใบที่คีย์ไว้ก่อนเปลี่ยน
            Select Case MnRDb.S(r, "DamageType").ToUpperInvariant()
                Case "W/T", "WT" : t.WearTear += lab + mat
                Case "I/R", "IM", "IR" : t.Improper += lab + mat
                Case "CLE", "CL" : t.Cleaning += lab + mat
                Case Else : t.Damage += lab + mat      ' DMG หรือไม่ระบุ นับเป็นความเสียหาย
            End Select
        Next

        t.Hours       = Round2(t.Hours)
        t.Labour      = Round2(t.Labour)
        t.Material    = Round2(t.Material)
        t.Damage      = Round2(t.Damage)
        t.WearTear    = Round2(t.WearTear)
        t.Improper    = Round2(t.Improper)
        t.Cleaning    = Round2(t.Cleaning)
        t.LabourTax   = Round2(t.Labour * labourTaxPct / 100D)
        t.MaterialTax = Round2(t.Material * materialTaxPct / 100D)
        Return t
    End Function

End Class

' ============================================================================
'  MnRAuth — ตรวจ API key
'  รับได้ทั้ง appSettings "MnRApiKey" (key เดียวใช้ทั้งระบบ)
'  และตาราง Report.dbo.MnR_ApiKey (แยก key ต่อผู้เรียก มี scope)
' ============================================================================
Public Class MnRAuthResult
    Public Property Ok As Boolean
    Public Property ClientName As String = ""
    Public Property Scope As String = ""

    Public Function Allows(need As String) As Boolean
        If Not Ok Then Return False
        Select Case need.ToUpperInvariant()
            Case "READ"  : Return True
            Case "WRITE" : Return Scope = "WRITE" OrElse Scope = "ADMIN"
            Case "ADMIN" : Return Scope = "ADMIN"
        End Select
        Return False
    End Function
End Class

' ============================================================================
'  MnRMail — ส่งอีเมลตามกติกาของ ONE
'
'  ONE_EDI_GUIDE_v101
'    ข้อ 4.1 (2)  ไฟล์ EDI : แนบไฟล์ ส่งจาก "Data Upload Email Address" ที่ลงทะเบียน
'    ข้อ 4.1 (3)  รูป      : แนบ JPG ส่งจากอีเมลเดียวกัน
'                            หัวเรื่องต้องเป็น "รหัสผู้ขาย"-"เลขใบประเมิน"-"เลขบรรทัด"
'                            เช่น AABBBXYZA-100323-1
'
'  ⚠ หัวเรื่องของอีเมลรูปเป็นตัวบอกว่ารูปเป็นของใบไหนบรรทัดไหน ไม่ใช่ชื่อไฟล์
'    ผิดรูปแบบ = ระบบของ ONE จับคู่รูปกับใบไม่ได้ ต่อให้รูปถูกต้องทุกใบ
'    และอีเมลหนึ่งฉบับ = หนึ่งบรรทัดซ่อม จะรวมรูปหลายบรรทัดในฉบับเดียวไม่ได้
' ============================================================================
Public NotInheritable Class MnRMail

    Private Sub New()
    End Sub

    ' แทน token ในรูปแบบหัวเรื่อง
    '   {DEPOT} รหัสผู้ขาย/ลาน   {EST} เลขใบประเมิน   {LINE} เลขบรรทัด
    '   {REC} ชนิดเรคคอร์ด       {yyyy} {MM} {dd} {HH} {mm} วันเวลา
    Public Shared Function Subject(pattern As String, cfg As MnRCfg,
                                   rec As String, estNo As String, lineNo As Integer,
                                   stamp As DateTime) As String
        Dim s As String = If(pattern, "")
        s = s.Replace("{DEPOT}", cfg.DepotCode)
        s = s.Replace("{REC}", If(rec, ""))
        s = s.Replace("{EST}", If(estNo, ""))
        s = s.Replace("{LINE}", If(lineNo > 0, lineNo.ToString(CultureInfo.InvariantCulture), ""))
        s = s.Replace("{yyyy}", stamp.ToString("yyyy", CultureInfo.InvariantCulture))
        s = s.Replace("{MM}", stamp.ToString("MM", CultureInfo.InvariantCulture))
        s = s.Replace("{dd}", stamp.ToString("dd", CultureInfo.InvariantCulture))
        s = s.Replace("{HH}", stamp.ToString("HH", CultureInfo.InvariantCulture))
        s = s.Replace("{mm}", stamp.ToString("mm", CultureInfo.InvariantCulture))
        Return s.Trim()
    End Function

    ' แยกที่อยู่ที่คั่นด้วย , หรือ ; เป็นรายการ
    Public Shared Function SplitAddr(raw As String) As List(Of String)
        Dim outp As New List(Of String)
        For Each one As String In (raw & "").Split(","c, ";"c)
            Dim a As String = one.Trim()
            If a.Length > 0 AndAlso Not outp.Contains(a) Then outp.Add(a)
        Next
        Return outp
    End Function

    ' ========================================================================
    '  ส่งอีเมลหนึ่งฉบับ
    '  attachments: ชื่อไฟล์ -> เนื้อไฟล์ (byte)
    '  คืนข้อความว่าง = สำเร็จ, ไม่ว่าง = เหตุผลที่ล้มเหลว
    ' ========================================================================
    Public Shared Function Send(cfg As MnRCfg, toList As String, subject As String,
                                body As String,
                                attachments As List(Of KeyValuePair(Of String, Byte()))) As String
        If cfg.SmtpHost.Trim().Length = 0 Then
            Return "ยังไม่ได้ตั้งเซิร์ฟเวอร์อีเมล (SMTP Host) ที่หน้า ""ตั้งค่า EDI"""
        End If
        If cfg.SenderEmail.Trim().Length = 0 Then
            Return "ยังไม่ได้ตั้งอีเมลผู้ส่ง (Sender) ที่หน้า ""ตั้งค่า EDI"""
        End If

        Dim rcpt As List(Of String) = SplitAddr(toList)
        If rcpt.Count = 0 Then Return "ไม่ได้ระบุอีเมลปลายทาง"

        Dim created As New List(Of IO.Stream)
        Try
            Using msg As New Net.Mail.MailMessage()
                msg.From = New Net.Mail.MailAddress(cfg.SenderEmail.Trim(),
                                                    Dflt(cfg.SenderName, "KRC M&R"))
                For Each a As String In rcpt
                    msg.To.Add(a)
                Next
                For Each a As String In SplitAddr(cfg.MailCc)
                    msg.CC.Add(a)
                Next

                msg.Subject = If(subject, "")
                msg.Body = If(body, "")
                msg.BodyEncoding = Encoding.UTF8
                msg.SubjectEncoding = Encoding.UTF8

                If attachments IsNot Nothing Then
                    For Each kv As KeyValuePair(Of String, Byte()) In attachments
                        Dim ms As New IO.MemoryStream(kv.Value)
                        created.Add(ms)
                        msg.Attachments.Add(New Net.Mail.Attachment(ms, kv.Key))
                    Next
                End If

                Using cl As New Net.Mail.SmtpClient(cfg.SmtpHost.Trim(), cfg.SmtpPort)
                    cl.EnableSsl = cfg.SmtpSsl
                    cl.Timeout = 60000
                    cl.DeliveryMethod = Net.Mail.SmtpDeliveryMethod.Network

                    ' มีรหัสผ่านแต่ไม่ได้กรอกชื่อผู้ใช้ = ใช้อีเมลผู้ส่งเป็นชื่อผู้ใช้
                    ' เกือบทุกผู้ให้บริการ (Gmail, Microsoft 365) ใช้อีเมลเต็มเป็น username อยู่แล้ว
                    ' เดิมถ้าเว้นช่องนี้ว่าง โค้ดจะข้ามการยืนยันตัวตนไปเลยทั้งที่มีรหัสผ่านอยู่
                    ' แล้วได้ "Authentication Required" กลับมา ซึ่งชี้ไปผิดทาง
                    Dim user As String = cfg.SmtpUser.Trim()
                    If user.Length = 0 AndAlso cfg.SmtpPassword.Length > 0 Then
                        user = cfg.SenderEmail.Trim()
                    End If

                    If user.Length > 0 Then
                        cl.UseDefaultCredentials = False
                        cl.Credentials = New Net.NetworkCredential(user, cfg.SmtpPassword)
                    End If
                    cl.Send(msg)
                End Using
            End Using
            Return ""
        Catch ex As Exception
            ' ข้อความของ SmtpException มักซ่อนสาเหตุจริงไว้ใน InnerException
            ' เช่น "Unable to connect" ที่จริงคือ DNS หาไม่เจอ หรือพอร์ตถูกบล็อก
            Dim m As String = ex.Message
            If ex.InnerException IsNot Nothing Then m &= " — " & ex.InnerException.Message
            Return m
        Finally
            For Each s As IO.Stream In created
                Try : s.Dispose() : Catch : End Try
            Next
        End Try
    End Function

    Private Shared Function Dflt(v As String, d As String) As String
        Return If(String.IsNullOrWhiteSpace(v), d, v.Trim())
    End Function

End Class
Public NotInheritable Class MnRAuth

    Private Sub New()
    End Sub

    Public Shared Function Check(sentKey As String) As MnRAuthResult
        Dim res As New MnRAuthResult()
        If String.IsNullOrEmpty(sentKey) Then Return res

        ' 1) key กลางจาก web.config — ได้สิทธิ์ ADMIN
        Dim cfgKey As String = ConfigurationManager.AppSettings("MnRApiKey")
        If Not String.IsNullOrEmpty(cfgKey) AndAlso FixedEquals(sentKey, cfgKey) Then
            res.Ok = True
            res.ClientName = "web.config"
            res.Scope = "ADMIN"
            Return res
        End If

        ' 2) key รายผู้เรียกจากตาราง
        Try
            Dim dt As DataTable = MnRDb.Query(
                "SELECT TOP 1 ClientName, Scope FROM Report.dbo.MnR_ApiKey " &
                "WHERE ApiKey = @k AND IsActive = 1", "@k", sentKey)
            If dt.Rows.Count = 1 Then
                res.Ok = True
                res.ClientName = MnRDb.S(dt.Rows(0), "ClientName")
                res.Scope = MnRDb.S(dt.Rows(0), "Scope").ToUpperInvariant()
                MnRDb.Exec("UPDATE Report.dbo.MnR_ApiKey SET LastUsed = GETDATE() WHERE ApiKey = @k", "@k", sentKey)
            End If
        Catch
            ' ตารางยังไม่ได้ติดตั้ง — ถือว่าไม่ผ่าน ไม่ใช่ปล่อยผ่าน
        End Try
        Return res
    End Function

    ' เทียบแบบใช้เวลาคงที่ กัน timing attack (แนวเดียวกับ Dev\APIn8n\insertPaymentScan.ashx)
    Private Shared Function FixedEquals(a As String, b As String) As Boolean
        Dim x As Byte() = System.Text.Encoding.UTF8.GetBytes(a)
        Dim y As Byte() = System.Text.Encoding.UTF8.GetBytes(b)
        Dim diff As Integer = x.Length Xor y.Length
        For i As Integer = 0 To Math.Min(x.Length, y.Length) - 1
            diff = diff Or (CInt(x(i)) Xor CInt(y(i)))
        Next
        Return diff = 0
    End Function

End Class

' ############################################################################
' #  ส่วนที่ 2 — ตัวสร้างไฟล์ EDI (เดิมอยู่ไฟล์ MnREdiBuilder.vb)
' #
' #  ⚠ ต้องอยู่ไฟล์เดียวกับ MnRDb/MnREdi/MnRCalc ห้ามแยกออกไป
' #    ASP.NET Web Site คอมไพล์ไฟล์ที่โหลดด้วย <%@ Assembly Src %> แต่ละไฟล์เป็น
' #    assembly แยกกัน คลาสข้ามไฟล์จึงมองกันไม่เห็น ได้ BC30451 'MnRDb' is not declared
' ############################################################################
' ============================================================================
'  MnREdiBuilder.vb — แปลงใบประเมินใน Report.dbo.EstimateH/EstimateD
'                     ให้เป็นเรคคอร์ด EDI ของสายเรือ ONE แล้วเขียนเป็นไฟล์
'
'  โครงสร้างไฟล์ที่ ONE ใช้ (Appendix I, APP1 v1.07)
'    WESTIM    1 บรรทัด = 1 ใบประเมิน (หัวใบ)   ความยาว 1209 ตัวอักษร
'    WESTIMDT  1 บรรทัด = 1 บรรทัดซ่อม          ความยาว  386 ตัวอักษร
'    GATEIN    1 บรรทัด = 1 ครั้งที่ตู้เข้าลาน   ความยาว 1384 ตัวอักษร
'
'  เรื่องที่ต้องรู้ก่อนอ่านโค้ด
'    * เลขใบประเมินในช่อง TRNSXN กว้าง 14 ตัวอักษร = DepotCode(9) + เลขรัน(5)
'      เช่น THLCHKRC5 + 10271  ไฟล์ตัวอย่างของ ONE ก็เป็นรูปนี้ (AABBBXYZA29338)
'    * ยอดเงินที่หัวใบแยกเป็นกลุ่มตามผู้รับผิดชอบ (PTY_RSPONS ของแต่ละบรรทัด)
'        O = Owner เจ้าของตู้/สายเรือ    U = User ผู้เช่า
'        I = Insurance ประกัน           D = Depot ลานตู้
'        S = Surveyor/Supplier          X = อื่น ๆ
'      บรรทัดซ่อมแต่ละบรรทัดถูกบวกเข้ากลุ่มของตัวเอง เช่น Party = 'O'
'      จะไปรวมที่ O_LABOR / O_MATERIAL / O_TAX / O_TOTAL
'    * หมายเหตุใบประเมินถูกหั่นเป็นท่อนละ 70 ตัวอักษร ลง NOTE1 / NOTE2 / NOTE3
' ============================================================================

Public Class MnREdiBuildResult
    Public Property Ok As Boolean
    Public Property BatchNo As String = ""
    Public Property FileName As String = ""
    Public Property FilePath As String = ""
    Public Property RecordType As String = ""
    Public Property Content As String = ""
    Public Property LineCount As Integer
    Public Property ByteCount As Integer
    Public Property Estimates As New List(Of String)()
    Public Property Errors As New List(Of String)()
    Public Property Warnings As New List(Of String)()
End Class

Public NotInheritable Class MnREdiBuilder

    Private Sub New()
    End Sub

    Private Shared ReadOnly Parties As String() = {"U", "I", "O", "D", "S", "X"}

    ' ====================================================================
    '  โหลดใบประเมิน 1 ใบ (หัว + บรรทัด)
    ' ====================================================================
    Public Shared Function LoadHeader(estimateNo As String) As DataRow
        Dim dt As DataTable = MnRDb.Query(
            "SELECT TOP 1 * FROM Report.dbo.EstimateH WHERE RTRIM(EstimateNo) = @e", "@e", estimateNo.Trim())
        If dt.Rows.Count = 0 Then Return Nothing
        Return dt.Rows(0)
    End Function

    Public Shared Function LoadLines(estimateNo As String) As DataTable
        Return MnRDb.Query(
            "SELECT * FROM Report.dbo.EstimateD WHERE RTRIM(EstimateNo) = @e ORDER BY SeqNo", "@e", estimateNo.Trim())
    End Function

    ' ====================================================================
    '  เลขใบประเมินใหม่ — DepotCode(9) + เลขรัน 5 หลัก ให้พอดีช่อง TRNSXN
    '  เลขรันแยกถังตาม depot + ปี เพื่อให้เริ่มใหม่ทุกปีได้โดยไม่ชนกัน
    ' ====================================================================
    Public Shared Function NewEstimateNo(cfg As MnRCfg, stamp As DateTime) As String
        Dim depot As String = MnREdi.Ascii(If(cfg.DepotCode, "")).Trim().ToUpperInvariant()
        If depot.Length = 0 Then Throw New InvalidOperationException(
            "ยังไม่ได้ตั้ง DepotCode ของสายเรือ " & cfg.OperatorCode & " ที่หน้า MnR_Config.aspx")
        If depot.Length > 9 Then depot = depot.Substring(0, 9)

        Dim runKey As String = "EST:" & depot & ":" & stamp.ToString("yyyy", CultureInfo.InvariantCulture)
        Dim n As Integer = MnRDb.NextRunNo(runKey)
        ' วนกลับที่ 1 เมื่อเกิน 99999 — ช่อง TRNSXN รับได้แค่ 5 หลัก
        If n > 99999 Then
            MnRDb.Exec("UPDATE Report.dbo.MnR_Running SET LastNo = 1 WHERE RunKey = @k", "@k", runKey)
            n = 1
        End If
        Return depot & n.ToString("00000", CultureInfo.InvariantCulture)
    End Function

    Public Shared Function NewBatchNo(recordType As String, stamp As DateTime) As String
        Dim runKey As String = "BAT:" & stamp.ToString("yyyyMMdd", CultureInfo.InvariantCulture)
        Dim n As Integer = MnRDb.NextRunNo(runKey)
        Return recordType & "-" & stamp.ToString("yyyyMMdd", CultureInfo.InvariantCulture) &
               "-" & n.ToString("0000", CultureInfo.InvariantCulture)
    End Function

    ' ====================================================================
    '  แยกเลขตู้เป็น prefix / number / check digit ตามช่อง UNIT_ID_A/N/C
    '  ฐานข้อมูลเก็บ ContainerNo ไว้ 7 หลัก (รวมเช็คดิจิต) บ้าง 6 หลักบ้าง
    ' ====================================================================
    Public Shared Sub SplitUnit(prefix As String, number As String,
                                ByRef idA As String, ByRef idN As String, ByRef idC As String)
        idA = MnREdi.Ascii(If(prefix, "")).Trim().ToUpperInvariant()
        Dim num As String = MnREdi.Ascii(If(number, "")).Trim()
        If num.Length >= 7 Then
            idN = num.Substring(0, 6)
            idC = num.Substring(6, 1)
        Else
            idN = num
            idC = ""
        End If
    End Sub

    ' ====================================================================
    '  หัวใบ -> WESTIM
    ' ====================================================================
    Public Shared Function HeaderValues(h As DataRow, lines As DataTable, cfg As MnRCfg,
                                        warnings As List(Of String)) As Dictionary(Of String, Object)
        Dim v As New Dictionary(Of String, Object)(StringComparer.OrdinalIgnoreCase)

        Dim estNo As String = MnRDb.S(h, "EstimateNo")
        Dim rate As Decimal = MnRDb.D(h, "Rate")
        If rate <= 0D Then rate = cfg.LabourRate
        If rate <= 0D Then warnings.Add("ใบ " & estNo & " ไม่มีเรทค่าแรง ยอดค่าแรงจะเป็น 0")

        Dim lTax As Decimal = MnRDb.D(h, "LabourTaxPct")
        If lTax <= 0D Then lTax = cfg.LabourTaxPct
        Dim mTax As Decimal = MnRDb.D(h, "MaterialTaxPct")
        If mTax <= 0D Then mTax = cfg.MaterialTaxPct

        Dim idA As String = "", idN As String = "", idC As String = ""
        SplitUnit(MnRDb.S(h, "ContainerPrefix"), MnRDb.S(h, "ContainerNo"), idA, idN, idC)

        Dim estDate As Object = DateVal(h, "EstimateDate")
        Dim origDate As Object = DateVal(h, "OriginalEstimateDate")
        ' O_ESTIM_DATE เป็นฟิลด์บังคับ — ใบที่ไม่ใช่ใบแก้ไข ใช้วันที่ของตัวเองไปเลย
        If origDate Is Nothing Then origDate = estDate

        ' ---- บล็อกฟิลด์สถานะ/ธง ที่ ONE ให้ส่ง F ไว้เป็นค่าตั้งต้น ----
        v("COMPLETE")   = Flag(h, "Complete")
        v("SENT_EIR")   = False
        v("REC_EIR")    = False
        v("EXPORTED")   = False
        v("IMPORTED")   = False

        ' ---- ตัวใบประเมิน ----
        v("TRNSXN")     = estNo
        v("PTY_RSPONS") = Dflt(MnRDb.S(h, "Party"), "O")
        v("REVISION")   = Dflt(MnRDb.S(h, "RevisionNo"), "0")
        v("ESTIM_DATE") = estDate
        v("UNIT_ID_A")  = idA
        v("UNIT_ID_N")  = idN
        v("UNIT_ID_C")  = idC
        v("REFERENCE")  = MnRDb.S(h, "GateInNo")

        ' ---- ตัวตู้ ----
        v("EQUIP_TYPE") = Dflt(MnRDb.S(h, "EquipType"), "RG")
        v("EQUIP_CODE") = MnRDb.S(h, "IsoSizeType")
        v("EQUIP_DESC") = MnRDb.S(h, "CategoryCode")
        v("MANU_DATE")  = MnRDb.S(h, "BuiltMMYY")
        v("CSC_REEXAM") = Dflt(MnRDb.S(h, "CscReexam"), "ACEP")
        v("CONDITION")  = "D"

        ' ---- ลาน / เวลาตู้เข้า ----
        v("TERM_LOCA")  = cfg.DepotCode
        v("DPT_TRM")    = cfg.DepotCode
        v("LSR_OWNER")  = Dflt(cfg.LessorCode, cfg.OperatorCode)
        Dim gi As Object = DateVal(h, "GateInDate")
        v("TERM_DATE")  = gi
        If TypeOf gi Is DateTime Then
            v("TERM_TIME") = DirectCast(gi, DateTime).ToString("HH:mm", CultureInfo.InvariantCulture)
        End If
        v("EIR_NUM")    = MnRDb.S(h, "GateInNo")

        ' ---- เรือ / เที่ยวเรือ ส่งไปในช่อง ADVICE ตามตัวอย่าง ONE/JAYA153 ----
        Dim vessel As String = MnRDb.S(h, "VesselName")
        Dim voy As String = MnRDb.S(h, "VoyageNo")
        If vessel.Length > 0 OrElse voy.Length > 0 Then
            v("ADVICE") = (Dflt(cfg.LessorCode, cfg.OperatorCode) & "/" & vessel & voy)
        End If

        ' ---- เงิน ----
        v("BAS_CURR")   = Dflt(MnRDb.S(h, "BaseCurrency"), cfg.BaseCurrency)
        v("LABOR_RATE") = rate
        v("TAX_RATE")   = lTax
        Dim mgw As Decimal = MnRDb.D(h, "MaxGrossWeight")
        If mgw > 0D Then
            v("WEIGHT")  = Math.Round(mgw, 0)
            v("MEASURE") = "MGW"
            v("UNITS")   = Dflt(MnRDb.S(h, "UnitOfMeasure"), cfg.DefaultUom)
        End If

        ' ---- ยอดแยกตามผู้รับผิดชอบ ----
        Dim grand As Decimal = 0D
        For Each p As String In Parties
            Dim t As MnRTotals = PartyTotals(lines, p, rate, lTax, mTax)
            If t.Total = 0D AndAlso t.SubTotal = 0D Then Continue For
            v(p & "_LABOR")    = t.Labour
            v(p & "_MATERIAL") = t.Material
            v(p & "_TAX")      = t.Tax
            v(p & "_TOTAL")    = t.Total
            grand += t.Total
        Next
        v("EST_TOTAL") = MnRCalc.Round2(grand)

        ' ---- ใบเดิม (กรณีเป็นใบแก้ไข) ----
        v("O_ESTIM_DATE") = origDate
        Dim origAmt As Decimal = MnRDb.D(h, "OriginalAmount")
        If origAmt > 0D Then v("AUTH_AMT") = origAmt
        v("AUTH_NUM") = MnRDb.S(h, "OriginalEstimateNo")

        ' ---- หมายเหตุ หั่นท่อนละ 70 ลง NOTE1/2/3 ----
        Dim note As String = MnREdi.Ascii(MnRDb.S(h, "EstimateNote"))
        v("NOTE1") = Chunk(note, 0)
        v("NOTE2") = Chunk(note, 1)
        v("NOTE3") = Chunk(note, 2)
        If note.Length > 210 Then
            warnings.Add("ใบ " & estNo & " หมายเหตุยาวเกิน 210 ตัวอักษร ส่วนเกินจะไม่ถูกส่ง")
        End If

        Return v
    End Function

    ' ====================================================================
    '  บรรทัดซ่อม -> WESTIMDT
    ' ====================================================================
    Public Shared Function LineValues(h As DataRow, d As DataRow, cfg As MnRCfg,
                                      lineNo As Integer, warnings As List(Of String)) As Dictionary(Of String, Object)
        Dim v As New Dictionary(Of String, Object)(StringComparer.OrdinalIgnoreCase)

        Dim estNo As String = MnRDb.S(h, "EstimateNo")
        Dim rate As Decimal = MnRDb.D(h, "Rate")
        If rate <= 0D Then rate = cfg.LabourRate

        Dim idA As String = "", idN As String = "", idC As String = ""
        SplitUnit(MnRDb.S(h, "ContainerPrefix"), MnRDb.S(h, "ContainerNo"), idA, idN, idC)

        Dim rep As Integer = MnRDb.I(d, "RepeatQty")
        If rep <= 0 Then rep = 1

        Dim len As Decimal = MnRDb.D(d, "Lenght")       ' ชื่อคอลัมน์สะกดแบบนี้ในตารางเดิม
        Dim wid As Decimal = MnRDb.D(d, "Width")
        Dim uom As String = MnRDb.S(d, "UnitOfMeasure")
        ' สเปกบังคับ UNITS เมื่อ LENGTH>0 หรือ WIDTH>0 — เติมค่าตั้งต้นให้แทนที่จะปล่อยไฟล์เสีย
        If (len > 0D OrElse wid > 0D) AndAlso uom.Length = 0 Then
            uom = cfg.DefaultUom
            warnings.Add("ใบ " & estNo & " บรรทัด " & lineNo.ToString() &
                         " ไม่ได้ระบุหน่วยวัด ใช้ค่าตั้งต้น " & uom)
        End If

        v("EXPORTED")   = False
        v("IMPORTED")   = False
        v("TRNSXN")     = estNo
        v("REVISION")   = Dflt(MnRDb.S(h, "RevisionNo"), "0")
        v("ESTIM_DATE") = DateVal(h, "EstimateDate")
        v("UNIT_ID_A")  = idA
        v("UNIT_ID_N")  = idN
        v("UNIT_ID_C")  = idC
        v("REFERENCE")  = MnRDb.S(d, "LineNote")

        v("LABOR_RATE") = rate
        v("LINE")       = lineNo.ToString(CultureInfo.InvariantCulture).PadLeft(2)
        v("REPAIR")     = MnRDb.S(d, "RepairCode")
        v("REPEATS")    = rep
        v("DAMAGE")     = MnRDb.S(d, "DamageCode")
        v("COMPONENT")  = MnRDb.S(d, "CompCode")
        v("LOCATION")   = MnRDb.S(d, "LocationCode")

        v("LENGTH")     = len
        v("WIDTH")      = wid
        v("HEIGHT")     = MnRDb.D(d, "Height")
        v("UNITS")      = uom
        v("HOURS")      = MnRDb.D(d, "Manhours")
        v("MAT_COST")   = MnRDb.D(d, "Material")
        v("PTY_RSPONS") = Dflt(MnRDb.S(d, "Party"), "O")
        v("TAX_RULE")   = "N"
        v("DMGREPDESC") = MnRDb.S(d, "LineNote")

        Return v
    End Function

    ' ====================================================================
    '  ตรวจใบประเมินก่อนส่ง — คืนรายการปัญหา ว่างคือผ่าน
    '  ตรวจทั้งฟิลด์บังคับของ EDI และรหัส CEDEX ว่ามีในตารางรหัสจริง
    ' ====================================================================
    ' ========================================================================
    '  GATEIN — แจ้งวันที่ซ่อมเสร็จ
    '
    '  คู่มือ ONE_EDI_GUIDE_v101 ข้อ 4.4 "Procedure for update repair completion
    '  date" : ส่งไฟล์ GATEIN***.*** ทางอีเมลเดียวกับที่ส่งใบประเมิน
    '  และข้อ 3 ยังบังคับให้แนบไฟล์ตัวอย่าง GATEIN ตอนลงทะเบียนบัญชี EDI ด้วย
    '
    '  ช่องบังคับมี 8 ช่อง (จาก 90 ช่อง — ที่เหลือสเปกระบุว่า Unused)
    '      TRNSXN     เลข EIR          = เลข Gate-In ของตู้ใบนั้น
    '      UNIT_ID_A/N/C               = เลขตู้แยกเป็น prefix / เลข / เช็คดิจิต
    '      CONDITION  ข้อความสภาพตู้
    '      EIR_DATE   วันที่ของ EIR
    '      LSR_OWNER  รหัสเจ้าของตู้     = รหัสสายเรือ
    '      DPT_TRM    รหัสลาน
    '
    '  CONDITION = "C" เสมอ
    '    สเปกเขียนว่าเป็น "text description" ตอนแรกจึงใส่ "REPAIRED"
    '    แต่ไฟล์ตัวอย่าง GATEINsample.txt ของ ONE ใช้ "C" ตัวเดียว และ
    '    ผู้ใช้ยืนยันแล้วว่าระบบปลายทางรับรูปแบบนี้ — ช่องนี้อยู่ติดกับ
    '    EQUIP_CODE (pos 120 กว้าง 4) พอดี เวลาเปิดไฟล์ดิบจึงเห็นติดกัน
    '    เป็น "4510C" / "2210C" ซึ่งคือสองช่องแยกกัน ไม่ใช่ค่าเดียว
    '
    '  ⚠ ข้อที่ยังตีความเอง ต้องยืนยันกับ ONE ก่อนส่งจริง
    '    สเปก GATEIN ไม่มีช่องชื่อ "completion date" โดยตรง แต่ข้อ 4.4 บอกว่า
    '    ใช้เรคคอร์ดนี้แจ้งวันซ่อมเสร็จ จึงใส่วันซ่อมเสร็จลง EIR_DATE
    '    ถ้า ONE ตีกลับ ให้ถามว่าต้องการวันซ่อมเสร็จที่ช่องไหน
    ' ========================================================================
    Public Shared Function GateInValues(h As DataRow, cfg As MnRCfg,
                                        warnings As List(Of String)) As Dictionary(Of String, Object)
        Dim v As New Dictionary(Of String, Object)(StringComparer.OrdinalIgnoreCase)

        Dim estNo As String = MnRDb.S(h, "EstimateNo")
        Dim idA As String = "", idN As String = "", idC As String = ""
        SplitUnit(MnRDb.S(h, "ContainerPrefix"), MnRDb.S(h, "ContainerNo"), idA, idN, idC)

        v("EXPORTED") = False
        v("IMPORTED") = False

        ' เลข EIR = เลข Gate-In ไม่มีก็ถอยไปใช้เลขใบประเมิน เพื่อให้ ONE ยังจับคู่ได้
        Dim eir As String = MnRDb.S(h, "GateInNo")
        If eir.Length = 0 Then
            eir = estNo
            warnings.Add("ใบ " & estNo & " ไม่มีเลข Gate-In ใช้เลขใบประเมินแทนในช่อง TRNSXN")
        End If
        v("TRNSXN") = eir

        v("UNIT_ID_A") = idA
        v("UNIT_ID_N") = idN
        v("UNIT_ID_C") = idC

        v("EQUIP_TYPE") = "CON"
        v("EQUIP_CODE") = MnRDb.S(h, "IsoSizeType")
        v("CONDITION") = "C"

        ' วันที่ซ่อมเสร็จ ไม่มีก็ใช้วันที่ใบประเมิน แล้วเตือนไว้
        Dim cd As Object = DateVal(h, "CompletionDate")
        If cd Is Nothing Then
            cd = DateVal(h, "EstimateDate")
            warnings.Add("ใบ " & estNo & " ยังไม่ได้ใส่วันที่ซ่อมเสร็จ (Completion Date) " &
                         "ใช้วันที่ใบประเมินแทน")
        End If
        v("EIR_DATE") = cd

        v("REFERENCE") = eir
        v("MANU_DATE") = MnRDb.S(h, "BuiltMMYY")
        v("MATERIAL") = MnRDb.S(h, "MaterialCode")
        v("CSC_REEXAM") = MnRDb.S(h, "CscReexam")

        Dim mgw As Decimal = MnRDb.D(h, "MaxGrossWeight")
        If mgw > 0D Then
            v("WEIGHT") = mgw
            v("MEASURE") = "MGW"
            v("UNITS") = "KGM"
        End If

        v("LSR_OWNER") = cfg.LessorCode
        v("SSL_LSE") = cfg.OperatorCode
        v("DPT_TRM") = cfg.DepotCode
        v("REVISION") = MnRDb.S(h, "RevisionNo")
        v("VESSEL_NAME") = MnRDb.S(h, "VesselName")
        v("VOYAGE_NUM") = MnRDb.S(h, "VoyageNo")

        Return v
    End Function
    Public Shared Function Validate(estimateNo As String) As List(Of String)
        Dim errs As New List(Of String)()
        Dim h As DataRow = LoadHeader(estimateNo)
        If h Is Nothing Then
            errs.Add("ไม่พบใบประเมินเลข " & estimateNo)
            Return errs
        End If

        Dim op As String = MnRDb.S(h, "OperatorCode")
        Dim cfg As MnRCfg = MnRCfg.Load(op)
        If cfg.DepotCode.Length = 0 Then
            errs.Add("ยังไม่ได้ตั้งค่า EDI ของสายเรือ " & op & " (ไม่มี DepotCode)")
        End If

        Dim lines As DataTable = LoadLines(estimateNo)
        If lines.Rows.Count = 0 Then errs.Add("ใบประเมินยังไม่มีบรรทัดซ่อม")

        Dim warn As New List(Of String)()
        Try
            Dim hv As Dictionary(Of String, Object) = HeaderValues(h, lines, cfg, warn)
            For Each m As String In MnREdi.MissingMandatory("WESTIM", hv)
                errs.Add("หัวใบขาดค่าที่ EDI บังคับ: " & m & " (" & FieldDesc("WESTIM", m) & ")")
            Next
            MnREdi.BuildLine("WESTIM", hv, True)
        Catch ex As Exception
            errs.Add("หัวใบ: " & ex.Message)
        End Try

        Dim i As Integer = 0
        For Each d As DataRow In lines.Rows
            i += 1
            Try
                Dim lv As Dictionary(Of String, Object) = LineValues(h, d, cfg, i, warn)
                For Each m As String In MnREdi.MissingMandatory("WESTIMDT", lv)
                    errs.Add("บรรทัด " & i.ToString() & " ขาดค่าที่ EDI บังคับ: " & m &
                             " (" & FieldDesc("WESTIMDT", m) & ")")
                Next
                MnREdi.BuildLine("WESTIMDT", lv, True)
            Catch ex As Exception
                errs.Add("บรรทัด " & i.ToString() & ": " & ex.Message)
            End Try

            ' รหัสต้องมีอยู่จริงในตารางรหัส ไม่งั้น ONE จะตีกลับทั้งไฟล์
            CheckCode(errs, i, "RPR", MnRDb.S(d, "RepairCode"), "วิธีซ่อม")
            CheckCode(errs, i, "DMG", MnRDb.S(d, "DamageCode"), "ลักษณะเสียหาย")
            CheckCode(errs, i, "CMP", MnRDb.S(d, "CompCode"), "ชิ้นส่วน")
            CheckLocation(errs, i, MnRDb.S(d, "LocationCode"))
            Dim uom As String = MnRDb.S(d, "UnitOfMeasure")
            If uom.Length > 0 Then CheckCode(errs, i, "UOM", uom, "หน่วยวัด")
        Next

        Return errs
    End Function

    ' รหัสตำแหน่งตรวจตาม "โครงสร้าง" ไม่ใช่ตรวจว่ามีในรายการ
    ' เพราะสเปก (Appendix II) ให้ประกอบขึ้นเอง 4 ตัวอักษร ไม่ได้ให้เป็นรายการรหัส
    '   ตัวที่ 1  ด้าน            R L T B F D U X I E
    '   ตัวที่ 2  ส่วนของด้านนั้น  H T B G L R X
    '   ตัวที่ 3  ช่วงแรก          1-9 หรือ 0 (ช่วงที่สิบ) หรือ X
    '   ตัวที่ 4  ช่วงสุดท้าย      เลขช่วง หรือ N เมื่อเสียหายช่วงเดียว หรือ X
    ' ยกเว้นรหัสรวบยอด IXXX / EXXX / XXXX ที่สเปกกำหนดไว้ตายตัว
    Private Shared ReadOnly LocFaces As String = "RLTBFDUXIE"
    Private Shared ReadOnly LocParts As String = "HTBGLRX"

    Private Shared Sub CheckLocation(errs As List(Of String), lineNo As Integer, code As String)
        Dim c As String = If(code, "").Trim().ToUpperInvariant()
        If c.Length = 0 Then
            errs.Add("บรรทัด " & lineNo.ToString() & ": ยังไม่ได้ระบุรหัสตำแหน่ง")
            Return
        End If
        If c = "IXXX" OrElse c = "EXXX" OrElse c = "XXXX" Then Return
        If c.Length <> 4 Then
            errs.Add("บรรทัด " & lineNo.ToString() & ": รหัสตำแหน่ง '" & c &
                     "' ต้องยาว 4 ตัวอักษร (ด้าน + ส่วน + ช่วงแรก + ช่วงสุดท้าย)")
            Return
        End If
        If LocFaces.IndexOf(c.Substring(0, 1)) < 0 Then
            errs.Add("บรรทัด " & lineNo.ToString() & ": รหัสตำแหน่ง '" & c &
                     "' ตัวที่ 1 ต้องเป็นด้านของตู้ (" & LocFaces & ")")
        End If
        If LocParts.IndexOf(c.Substring(1, 1)) < 0 Then
            errs.Add("บรรทัด " & lineNo.ToString() & ": รหัสตำแหน่ง '" & c &
                     "' ตัวที่ 2 ต้องเป็นส่วนของด้านนั้น (" & LocParts & ")")
        End If
        Dim s1 As String = c.Substring(2, 1)
        If Not Char.IsDigit(s1(0)) AndAlso s1 <> "X" Then
            errs.Add("บรรทัด " & lineNo.ToString() & ": รหัสตำแหน่ง '" & c &
                     "' ตัวที่ 3 ต้องเป็นเลขช่วง (0-9) หรือ X")
        End If
        Dim s2 As String = c.Substring(3, 1)
        If Not Char.IsDigit(s2(0)) AndAlso s2 <> "N" AndAlso s2 <> "X" Then
            errs.Add("บรรทัด " & lineNo.ToString() & ": รหัสตำแหน่ง '" & c &
                     "' ตัวที่ 4 ต้องเป็นเลขช่วงสุดท้าย หรือ N (เสียหายช่วงเดียว)")
        End If
    End Sub

    Private Shared Sub CheckCode(errs As List(Of String), lineNo As Integer,
                                 kind As String, code As String, label As String)
        If code.Length = 0 Then Return
        If Not MnRCode.Exists(kind, code) Then
            errs.Add("บรรทัด " & lineNo.ToString() & ": รหัส" & label & " '" & code & "' ไม่มีในตารางรหัส")
        End If
    End Sub

    Private Shared Function FieldDesc(recType As String, name As String) As String
        Try
            Dim f As MnREdiField = MnREdi.Rec(recType).Field(name)
            If f Is Nothing Then Return ""
            Return f.Desc
        Catch
            Return ""
        End Try
    End Function

    ' ====================================================================
    '  สร้างเนื้อไฟล์ EDI จากรายการใบประเมิน
    '  recordType = WESTIM เอาแต่หัวใบ / WESTIMDT เอาแต่บรรทัดซ่อม
    '  ONE รับเป็น 2 ไฟล์แยกกัน จึงเรียกฟังก์ชันนี้ 2 ครั้ง
    ' ====================================================================
    Public Shared Function Build(recordType As String, estimateNos As IEnumerable(Of String),
                                 cfg As MnRCfg, isTest As Boolean) As MnREdiBuildResult
        Dim res As New MnREdiBuildResult()
        res.RecordType = recordType
        Dim sb As New StringBuilder()
        Dim nl As String = cfg.NewLine

        For Each estNo As String In estimateNos
            Dim h As DataRow = LoadHeader(estNo)
            If h Is Nothing Then
                res.Errors.Add("ไม่พบใบประเมินเลข " & estNo)
                Continue For
            End If
            Dim lines As DataTable = LoadLines(estNo)

            Try
                If String.Equals(recordType, "WESTIM", StringComparison.OrdinalIgnoreCase) Then
                    Dim hv As Dictionary(Of String, Object) = HeaderValues(h, lines, cfg, res.Warnings)
                    sb.Append(MnREdi.BuildLine("WESTIM", hv, cfg.PadTrailing)).Append(nl)
                    res.LineCount += 1
                ElseIf String.Equals(recordType, "GATEIN", StringComparison.OrdinalIgnoreCase) Then
                    ' 1 ใบ = 1 บรรทัด เหมือน WESTIM (แจ้งวันซ่อมเสร็จของตู้ใบนั้น)
                    Dim gv As Dictionary(Of String, Object) = GateInValues(h, cfg, res.Warnings)
                    sb.Append(MnREdi.BuildLine("GATEIN", gv, cfg.PadTrailing)).Append(nl)
                    res.LineCount += 1
                Else
                    Dim i As Integer = 0
                    For Each d As DataRow In lines.Rows
                        i += 1
                        Dim lv As Dictionary(Of String, Object) = LineValues(h, d, cfg, i, res.Warnings)
                        sb.Append(MnREdi.BuildLine("WESTIMDT", lv, cfg.PadTrailing)).Append(nl)
                        res.LineCount += 1
                    Next
                End If
                res.Estimates.Add(MnRDb.S(h, "EstimateNo"))
            Catch ex As Exception
                res.Errors.Add("ใบ " & estNo & ": " & ex.Message)
            End Try
        Next

        res.Content = sb.ToString()
        res.ByteCount = cfg.Encoding().GetByteCount(res.Content)
        res.Ok = (res.Errors.Count = 0 AndAlso res.LineCount > 0)

        Dim stamp As DateTime = DateTime.Now
        res.BatchNo = NewBatchNo(recordType, stamp)
        res.FileName = cfg.ResolveFileName(recordType, stamp, 1)
        Return res
    End Function

    ' ====================================================================
    '  เขียนไฟล์ลงโฟลเดอร์ที่ตั้งไว้ + บันทึก batch + log
    '  ไฟล์ test (isTest = True) ไม่แตะสถานะ EDI ของใบประเมิน
    ' ====================================================================
    Public Shared Sub Persist(res As MnREdiBuildResult, cfg As MnRCfg, isTest As Boolean,
                              byUser As String, sourceApp As String)
        Dim status As String = "BUILT"
        Dim msg As String = ""

        ' ---- เขียนไฟล์ ----
        If cfg.FolderPath.Length > 0 Then
            Try
                If Not Directory.Exists(cfg.FolderPath) Then Directory.CreateDirectory(cfg.FolderPath)
                res.FilePath = Path.Combine(cfg.FolderPath, res.FileName)
                File.WriteAllText(res.FilePath, res.Content, cfg.Encoding())
            Catch ex As Exception
                status = "FAILED"
                msg = "เขียนไฟล์ไม่สำเร็จ: " & ex.Message
                res.Errors.Add(msg)
                res.FilePath = ""
            End Try
        Else
            msg = "ไม่ได้ตั้ง FolderPath — สร้างเนื้อไฟล์ไว้ให้ดาวน์โหลดเท่านั้น ไม่ได้เขียนลงดิสก์"
            res.Warnings.Add(msg)
        End If

        ' ---- บันทึก batch ----
        MnRDb.Exec(
            "INSERT INTO Report.dbo.MnR_EdiBatch " &
            " (BatchNo, OperatorCode, RecordType, FileName, FilePath, LineCount, ByteCount, " &
            "  IsTest, Status, Message, Checksum, BuildUser) " &
            "VALUES (@b, @op, @rt, @fn, @fp, @lc, @bc, @it, @st, @ms, @ck, @us)",
            "@b", res.BatchNo, "@op", cfg.OperatorCode, "@rt", res.RecordType,
            "@fn", res.FileName, "@fp", res.FilePath,
            "@lc", res.LineCount, "@bc", res.ByteCount,
            "@it", If(isTest, 1, 0), "@st", status,
            "@ms", MnRDb.Trunc(msg, 1000), "@ck", Sha256(res.Content), "@us", byUser)

        Dim n As Integer = 0
        For Each e As String In res.Estimates
            n += 1
            MnRDb.Exec(
                "INSERT INTO Report.dbo.MnR_EdiBatchItem (BatchNo, EstimateNo, ItemNo) VALUES (@b, @e, @n)",
                "@b", res.BatchNo, "@e", e, "@n", n)
        Next

        ' ---- อัปเดตสถานะใบประเมิน (ของจริงเท่านั้น) ----
        If Not isTest AndAlso status = "BUILT" Then
            For Each e As String In res.Estimates
                MnRDb.Exec(
                    "UPDATE Report.dbo.EstimateH " &
                    "SET EdiStatus = 'SENT', EdiBatchNo = @b, EdiSentDate = GETDATE(), EdiMessage = NULL " &
                    "WHERE RTRIM(EstimateNo) = @e", "@b", res.BatchNo, "@e", e)
            Next
        End If

        MnRDb.Log(If(isTest, "TESTGEN", "BUILD"),
                  If(status = "BUILT", "INFO", "ERROR"),
                  cfg.OperatorCode, Nothing, res.BatchNo,
                  res.RecordType & " " & res.LineCount.ToString() & " บรรทัด " &
                  res.ByteCount.ToString() & " ไบต์ " & res.FileName &
                  If(msg.Length > 0, " | " & msg, ""),
                  byUser, sourceApp)
    End Sub

    ' ####################################################################
    '  GATEIN จากตู้ที่ผ่าน AV  (แยกจาก GATEIN ที่ออกตามใบประเมิน)
    '  ────────────────────────────────────────────────────────────────────
    '  โจทย์ : ตู้ที่ Dcms.dbo.ContainerStatusD.AVStatus = 'Y'
    '          ใช้ AVDateTime เป็น "วันที่งานเสร็จ" แล้วออกไฟล์ GATEIN
    '          เลือกได้หลายตู้ รวมอยู่ในไฟล์เดียว และห้ามออกซ้ำตู้เดิม
    '
    '  ★ ทำไมไม่ใช้ MnREdiBuilder.Build เดิม
    '    ตัวเดิมเดินจาก "ใบประเมิน" (EstimateH) ซึ่งมีเฉพาะตู้ที่เข้าซ่อม
    '    ส่วนงานนี้เดินจาก "สถานะตู้ในลาน" ตู้ที่ผ่าน AV โดยไม่มีใบประเมิน
    '    ก็ต้องส่งได้ สองเส้นทางนี้จึงคนละตัวตั้งต้น แต่ใช้ GateInValues
    '    และ MnREdi.BuildLine ตัวเดียวกัน — รูปแบบไฟล์จึงเหมือนกันเป๊ะ
    '
    '  ★ กันออกซ้ำ
    '    Report.dbo.MnR_EdiGateIn มี PRIMARY KEY (GateInNo, ContainerNo)
    '    กันที่ชั้นฐานข้อมูล ไม่ใช่แค่ชั้นหน้าจอ — สองคนกดพร้อมกันคนละจอ
    '    ก็ยังซ้ำไม่ได้ เพราะคนที่สองจะ insert ไม่ผ่าน
    '    (ดู MnR_GateIn_Schema.sql สำหรับคำสั่งสร้างตาราง)
    ' ####################################################################

    ' คีย์ของตู้ 1 ใบในงานนี้ = เลข Gate-In + เลขตู้เต็ม
    Public Shared Function GateInKey(gateInNo As String, containerNo As String) As String
        Return Convert.ToString(gateInNo).Trim().ToUpperInvariant() & "|" &
               Convert.ToString(containerNo).Trim().ToUpperInvariant()
    End Function

    ' --------------------------------------------------------------------
    '  คอลัมน์ที่ GateInValues อ่าน — ตั้งชื่อ alias ให้ตรงกันเป๊ะ
    '  จะได้ส่ง DataRow เข้าไปตรง ๆ โดยไม่ต้องเขียน mapping ซ้ำอีกชุด
    '
    '  ⚠ ข้าม database (Dcms กับ Report) ต้องใส่ COLLATE DATABASE_DEFAULT
    '    ทุกการเทียบสตริง ไม่งั้นได้ Msg 468 collation conflict
    '    (ปัญหาเดียวกับที่ DefectDetailSelect ในแดชบอร์ด CableTieLock เจอ)
    ' --------------------------------------------------------------------
    ' {TOP} ถูกแทนด้วย "TOP n" หรือสตริงว่าง
    ' ★ ใช้ placeholder ไม่ใช่ Replace(" SELECT ", ...) เพราะข้างในมี
    '   "SELECT TOP 1 e.EstimateNo" ของ OUTER APPLY อยู่ด้วย จะโดนแทนไปด้วย
    '   แล้วได้ "SELECT TOP 500 TOP 1" ซึ่งพังเงียบ ๆ ตอนรันเท่านั้น
    Private Const GATEIN_AV_SELECT As String =
        " SELECT {TOP} " &
        "   RTRIM(ISNULL(c.GateInNo,''))                                   AS GateInNo, " &
        "   RTRIM(ISNULL(c.ContainerPrefix,''))                            AS ContainerPrefix, " &
        "   RTRIM(ISNULL(c.ContainerNo,''))                                AS ContainerNo, " &
        "   RTRIM(ISNULL(c.ContainerPrefix,'')) + RTRIM(ISNULL(c.ContainerNo,'')) AS ContainerFull, " &
        "   RTRIM(ISNULL(c.OperatorCode,''))                               AS OperatorCode, " &
        "   RTRIM(ISNULL(c.ContainerSize,'')) + RTRIM(ISNULL(c.ContainerType,'')) AS SizeType, " &
        "   RTRIM(ISNULL(c.ContainerGrade,''))                             AS Grade, " &
        "   CONVERT(varchar(19), c.GateInDate, 120)                        AS GateInDate, " &
        "   d.AVDateTime                                                   AS CompletionDate, " &
        "   d.AVDateTime                                                   AS EstimateDate, " &
        "   CONVERT(varchar(19), d.AVDateTime, 120)                        AS AvDateText, " &
        "   RTRIM(ISNULL(est.EstimateNo,''))                               AS EstimateNo, " &
        "   RTRIM(ISNULL(est.IsoSizeType,''))                              AS IsoSizeType, " &
        "   RTRIM(ISNULL(est.BuiltMMYY,''))                                AS BuiltMMYY, " &
        "   RTRIM(ISNULL(est.MaterialCode,''))                             AS MaterialCode, " &
        "   RTRIM(ISNULL(est.CscReexam,''))                                AS CscReexam, " &
        "   ISNULL(est.MaxGrossWeight,0)                                   AS MaxGrossWeight, " &
        "   RTRIM(ISNULL(est.RevisionNo,''))                               AS RevisionNo, " &
        "   RTRIM(ISNULL(est.VesselName,''))                               AS VesselName, " &
        "   RTRIM(ISNULL(est.VoyageNo,''))                                 AS VoyageNo, " &
        "   RTRIM(ISNULL(sent.BatchNo,''))                                 AS SentBatchNo, " &
        "   CONVERT(varchar(19), sent.SentDate, 120)                       AS SentDate, " &
        "   RTRIM(ISNULL(sent.SentUser,''))                                AS SentUser " &
        " FROM Dcms.dbo.ContainerStatusD d WITH (NOLOCK) " &
        " JOIN Dcms.dbo.Containers c WITH (NOLOCK) " &
        "      ON c.GateInNo = d.GateInNo " &
        "     AND c.ContainerPrefix = d.ContainerPrefix " &
        "     AND c.ContainerNo = d.ContainerNo " &
        " OUTER APPLY ( " &
        "   SELECT TOP 1 e.EstimateNo, e.IsoSizeType, e.BuiltMMYY, e.MaterialCode, " &
        "          e.CscReexam, e.MaxGrossWeight, e.RevisionNo, e.VesselName, e.VoyageNo " &
        "   FROM Report.dbo.EstimateH e WITH (NOLOCK) " &
        "   WHERE RTRIM(e.GateInNo) COLLATE DATABASE_DEFAULT = " &
        "         RTRIM(ISNULL(c.GateInNo,'')) COLLATE DATABASE_DEFAULT " &
        "     AND RTRIM(e.ContainerPrefix) COLLATE DATABASE_DEFAULT = " &
        "         RTRIM(ISNULL(c.ContainerPrefix,'')) COLLATE DATABASE_DEFAULT " &
        "     AND RTRIM(e.ContainerNo) COLLATE DATABASE_DEFAULT = " &
        "         RTRIM(ISNULL(c.ContainerNo,'')) COLLATE DATABASE_DEFAULT " &
        "   ORDER BY e.EstimateDate DESC ) est " &
        " LEFT JOIN Report.dbo.MnR_EdiGateIn sent WITH (NOLOCK) " &
        "      ON RTRIM(sent.GateInNo) COLLATE DATABASE_DEFAULT = " &
        "         RTRIM(ISNULL(c.GateInNo,'')) COLLATE DATABASE_DEFAULT " &
        "     AND RTRIM(sent.ContainerNo) COLLATE DATABASE_DEFAULT = " &
        "         (RTRIM(ISNULL(c.ContainerPrefix,'')) + RTRIM(ISNULL(c.ContainerNo,''))) " &
        "         COLLATE DATABASE_DEFAULT "

    ' --------------------------------------------------------------------
    '  แตกคำค้นเป็นรายการเลขตู้ / เลข Gate-In
    '
    '  คนทำงานจริงก๊อปเลขตู้มาทีละหลายใบจาก Excel หรือไลน์ ซึ่งติดมาได้ทั้ง
    '  คอมมา เว้นวรรค ขึ้นบรรทัดใหม่ แท็บ หรือ "และ/and" คั่น
    '  จึงตัดด้วยตัวคั่นทุกแบบ แล้วค่อยทิ้งคำเชื่อมทิ้งไป
    '  คืนรายการที่ไม่ซ้ำ ตามลำดับที่พิมพ์มา (ลำดับสำคัญตอนรายงานว่าอันไหนไม่เจอ)
    ' --------------------------------------------------------------------
    Public Shared Function SplitSearchTerms(q As String) As List(Of String)
        Dim outp As New List(Of String)()
        Dim seen As New HashSet(Of String)(StringComparer.OrdinalIgnoreCase)
        If q Is Nothing Then Return outp

        Dim seps As Char() = {","c, ";"c, "|"c, "/"c, " "c, ControlChars.Tab,
                              ControlChars.Cr, ControlChars.Lf}
        For Each raw As String In q.Split(seps, StringSplitOptions.RemoveEmptyEntries)
            Dim v As String = raw.Trim().ToUpperInvariant()
            ' คำเชื่อมที่ติดมาจากการก๊อป ไม่ใช่เลขตู้
            If v = "AND" OrElse v = "OR" OrElse v = "และ" Then Continue For
            If v.Length = 0 Then Continue For
            If seen.Add(v) Then outp.Add(v)
            If outp.Count >= 300 Then Exit For
        Next
        Return outp
    End Function

    ' --------------------------------------------------------------------
    '  คิวตู้ที่พร้อมออก GATEIN
    '    op        : รหัสสายเรือ ("" = ทุกสายเรือ)
    '    f / t     : ช่วง AVDateTime  (t เป็นขอบบนแบบไม่รวม)
    '    mode      : "NEW" ยังไม่เคยออก / "SENT" ออกไปแล้ว / "ALL" ทั้งหมด
    '    q         : เลขตู้ / เลข Gate-In หลายตัวก็ได้ คั่นด้วย , หรือเว้นวรรค
    '
    '  ★ พอมีคำค้น จะ "ไม่กรองช่วงวันที่"
    '    คนวางเลขตู้มา 3 ใบแล้วไม่เจอเพราะตู้ผ่าน AV เมื่อ 40 วันก่อน
    '    คือพฤติกรรมที่ผิดความคาดหมายและไล่หาสาเหตุยากมาก
    '    ระบุเลขตู้มาแล้ว = รู้อยู่แล้วว่าหาตัวไหน ช่วงวันที่จึงไม่ควรมาขวาง
    ' --------------------------------------------------------------------
    Public Shared Function GateInAvList(op As String, f As DateTime, t As DateTime,
                                        mode As String, q As String,
                                        topN As Integer) As DataTable
        Dim terms As List(Of String) = SplitSearchTerms(q)

        Dim where As String =
            " WHERE RTRIM(ISNULL(d.AVStatus,'')) = 'Y' " &
            "   AND d.AVDateTime IS NOT NULL "

        Dim pars As New List(Of Object)()

        If terms.Count = 0 Then
            where &= " AND d.AVDateTime >= @f AND d.AVDateTime < @t "
            pars.Add("@f") : pars.Add(f)
            pars.Add("@t") : pars.Add(t)
        End If

        If op.Trim().Length > 0 Then
            where &= " AND RTRIM(ISNULL(c.OperatorCode,'')) COLLATE DATABASE_DEFAULT = " &
                     "     @op COLLATE DATABASE_DEFAULT "
            pars.Add("@op") : pars.Add(op.Trim())
        End If

        Dim m As String = Convert.ToString(mode).Trim().ToUpperInvariant()
        If m = "SENT" Then
            where &= " AND sent.BatchNo IS NOT NULL "
        ElseIf m <> "ALL" Then
            where &= " AND sent.BatchNo IS NULL "
        End If

        If terms.Count > 0 Then
            ' OR ทีละเลข — พารามิเตอร์แยกตัว ไม่ต่อสตริงค่าเข้าไปใน SQL
            Dim ors As New List(Of String)()
            For i As Integer = 0 To terms.Count - 1
                Dim p As String = "@q" & i.ToString(CultureInfo.InvariantCulture)
                ors.Add(" (RTRIM(ISNULL(c.ContainerPrefix,'')) + RTRIM(ISNULL(c.ContainerNo,''))) " &
                        "   COLLATE DATABASE_DEFAULT LIKE " & p & " COLLATE DATABASE_DEFAULT " &
                        " OR RTRIM(ISNULL(c.GateInNo,'')) COLLATE DATABASE_DEFAULT " &
                        "   LIKE " & p & " COLLATE DATABASE_DEFAULT ")
                pars.Add(p) : pars.Add("%" & terms(i) & "%")
            Next
            where &= " AND ( " & String.Join(" OR ", ors.ToArray()) & " ) "
        End If

        Dim top As String = ""
        If topN > 0 Then top = " TOP " & topN.ToString(CultureInfo.InvariantCulture) & " "

        Dim sql As String = GATEIN_AV_SELECT.Replace("{TOP}", top) &
                            where & " ORDER BY d.AVDateTime DESC "
        Return MnRDb.Query(sql, pars.ToArray())
    End Function

    ' อ่านตู้ทีละใบตามคีย์ — ใช้ตอนประกอบไฟล์ (ไม่กรองว่าเคยส่งหรือยัง
    ' เพราะการตัดสินว่าซ้ำหรือไม่ทำที่ BuildGateInAv ซึ่งรายงานเหตุผลกลับไปได้)
    Private Shared Function GateInAvRow(gateInNo As String, containerFull As String) As DataRow
        Dim sql As String = GATEIN_AV_SELECT.Replace("{TOP}", "") &
            " WHERE RTRIM(ISNULL(d.AVStatus,'')) = 'Y' " &
            "   AND RTRIM(ISNULL(c.GateInNo,'')) COLLATE DATABASE_DEFAULT = " &
            "       @g COLLATE DATABASE_DEFAULT " &
            "   AND (RTRIM(ISNULL(c.ContainerPrefix,'')) + RTRIM(ISNULL(c.ContainerNo,''))) " &
            "       COLLATE DATABASE_DEFAULT = @c COLLATE DATABASE_DEFAULT " &
            " ORDER BY d.AVDateTime DESC "
        Dim dt As DataTable = MnRDb.Query(sql, "@g", gateInNo.Trim(), "@c", containerFull.Trim().ToUpperInvariant())
        If dt Is Nothing OrElse dt.Rows.Count = 0 Then Return Nothing
        Return dt.Rows(0)
    End Function

    ' --------------------------------------------------------------------
    '  ประกอบไฟล์ GATEIN จากรายการตู้ (หลายตู้ = หลายบรรทัดในไฟล์เดียว)
    '  keys : "GateInNo|ContainerFull" ต่อ 1 ตู้
    ' --------------------------------------------------------------------
    Public Shared Function BuildGateInAv(keys As IEnumerable(Of String), cfg As MnRCfg,
                                         isTest As Boolean) As MnREdiBuildResult
        Dim res As New MnREdiBuildResult()
        res.RecordType = "GATEIN"
        Dim sb As New StringBuilder()
        Dim nl As String = cfg.NewLine

        ' ตู้ที่ออกไฟล์ไปแล้ว — อ่านทีเดียวแล้วเช็คในหน่วยความจำ
        ' ไม่ยิงคิวรี่ต่อ 1 ตู้ เพราะเลือกทีเดียวได้เป็นร้อยใบ
        Dim already As New HashSet(Of String)(StringComparer.OrdinalIgnoreCase)
        Try
            Dim dtS As DataTable = MnRDb.Query(
                "SELECT GateInNo, ContainerNo FROM Report.dbo.MnR_EdiGateIn WITH (NOLOCK)")
            If dtS IsNot Nothing Then
                For Each r As DataRow In dtS.Rows
                    already.Add(GateInKey(MnRDb.S(r, "GateInNo"), MnRDb.S(r, "ContainerNo")))
                Next
            End If
        Catch ex As Exception
            res.Errors.Add("อ่านตาราง MnR_EdiGateIn ไม่ได้ (ยังไม่ได้สร้างตาราง?) : " & ex.Message)
            Return res
        End Try

        Dim seen As New HashSet(Of String)(StringComparer.OrdinalIgnoreCase)

        For Each k As String In keys
            Dim parts As String() = Convert.ToString(k).Split("|"c)
            If parts.Length < 2 Then
                res.Errors.Add("คีย์ไม่ถูกต้อง : " & Convert.ToString(k))
                Continue For
            End If
            Dim gin As String = parts(0).Trim()
            Dim con As String = parts(1).Trim().ToUpperInvariant()
            Dim key As String = GateInKey(gin, con)

            ' เลือกตู้เดิมซ้ำในครั้งเดียวกัน = ข้ามเงียบ ๆ ไม่ใช่ error
            If Not seen.Add(key) Then Continue For

            If already.Contains(key) Then
                res.Errors.Add(con & " (" & gin & ") ออกไฟล์ GATEIN ไปแล้ว ส่งซ้ำไม่ได้")
                Continue For
            End If

            Dim h As DataRow = GateInAvRow(gin, con)
            If h Is Nothing Then
                res.Errors.Add(con & " (" & gin & ") ไม่พบตู้ที่สถานะ AVStatus = 'Y'")
                Continue For
            End If

            Try
                Dim gv As Dictionary(Of String, Object) = GateInValues(h, cfg, res.Warnings)
                sb.Append(MnREdi.BuildLine("GATEIN", gv, cfg.PadTrailing)).Append(nl)
                res.LineCount += 1
                res.Estimates.Add(key)
            Catch ex As Exception
                res.Errors.Add(con & " (" & gin & ") : " & ex.Message)
            End Try
        Next

        res.Content = sb.ToString()
        res.ByteCount = cfg.Encoding().GetByteCount(res.Content)
        res.Ok = (res.Errors.Count = 0 AndAlso res.LineCount > 0)

        Dim stamp As DateTime = DateTime.Now
        res.BatchNo = NewBatchNo("GATEIN", stamp)
        res.FileName = cfg.ResolveFileName("GATEIN", stamp, 1)
        Return res
    End Function

    ' --------------------------------------------------------------------
    '  เขียนไฟล์ + บันทึก batch + ลงทะเบียนตู้ว่าออกไฟล์แล้ว
    '
    '  ★ ไฟล์ทดสอบ (isTest) ไม่ลงทะเบียน — ไม่งั้นลองเล่นครั้งเดียวแล้ว
    '    ตู้จริงจะส่งไม่ได้ตลอดไป
    '  ★ ลงทะเบียนเฉพาะตอนเขียนไฟล์สำเร็จเท่านั้น (status = BUILT)
    '    เขียนไฟล์ไม่ผ่านแล้วไปกันไม่ให้ส่งซ้ำ = ตู้ค้างถาวรโดยไม่มีไฟล์ถึงสายเรือ
    ' --------------------------------------------------------------------
    Public Shared Sub PersistGateInAv(res As MnREdiBuildResult, cfg As MnRCfg, isTest As Boolean,
                                      byUser As String, sourceApp As String)
        Dim status As String = "BUILT"
        Dim msg As String = ""

        If cfg.FolderPath.Length > 0 Then
            Try
                If Not Directory.Exists(cfg.FolderPath) Then Directory.CreateDirectory(cfg.FolderPath)
                res.FilePath = Path.Combine(cfg.FolderPath, res.FileName)
                File.WriteAllText(res.FilePath, res.Content, cfg.Encoding())
            Catch ex As Exception
                status = "FAILED"
                msg = "เขียนไฟล์ไม่สำเร็จ: " & ex.Message
                res.Errors.Add(msg)
                res.FilePath = ""
            End Try
        Else
            msg = "ไม่ได้ตั้ง FolderPath — สร้างเนื้อไฟล์ไว้ให้ดาวน์โหลดเท่านั้น ไม่ได้เขียนลงดิสก์"
            res.Warnings.Add(msg)
        End If

        MnRDb.Exec(
            "INSERT INTO Report.dbo.MnR_EdiBatch " &
            " (BatchNo, OperatorCode, RecordType, FileName, FilePath, LineCount, ByteCount, " &
            "  IsTest, Status, Message, Checksum, BuildUser) " &
            "VALUES (@b, @op, 'GATEIN', @fn, @fp, @lc, @bc, @it, @st, @ms, @ck, @us)",
            "@b", res.BatchNo, "@op", cfg.OperatorCode,
            "@fn", res.FileName, "@fp", res.FilePath,
            "@lc", res.LineCount, "@bc", res.ByteCount,
            "@it", If(isTest, 1, 0), "@st", status,
            "@ms", MnRDb.Trunc(msg, 1000), "@ck", Sha256(res.Content), "@us", byUser)

        If Not isTest AndAlso status = "BUILT" Then
            For Each key As String In res.Estimates
                Dim p As String() = key.Split("|"c)
                If p.Length < 2 Then Continue For
                Try
                    MnRDb.Exec(
                        "INSERT INTO Report.dbo.MnR_EdiGateIn " &
                        " (GateInNo, ContainerNo, OperatorCode, BatchNo, SentUser) " &
                        "VALUES (@g, @c, @op, @b, @u)",
                        "@g", p(0), "@c", p(1), "@op", cfg.OperatorCode,
                        "@b", res.BatchNo, "@u", byUser)
                Catch ex As Exception
                    ' ชน PK = มีคนอื่นออกไฟล์ตู้นี้ไปพร้อมกัน บอกไว้ไม่ต้องล้มทั้งชุด
                    res.Warnings.Add(p(1) & " (" & p(0) & ") ถูกลงทะเบียนไปแล้วโดยคนอื่น")
                End Try
            Next
        End If

        MnRDb.Log(If(isTest, "TESTGEN", "BUILD"),
                  If(status = "BUILT", "INFO", "ERROR"),
                  cfg.OperatorCode, Nothing, res.BatchNo,
                  "GATEIN(AV) " & res.LineCount.ToString() & " บรรทัด " &
                  res.ByteCount.ToString() & " ไบต์ " & res.FileName &
                  If(msg.Length > 0, " | " & msg, ""),
                  byUser, sourceApp)
    End Sub

    ' ====================================================================
    '  helper
    ' ====================================================================
    Private Shared Function PartyTotals(lines As DataTable, party As String, rate As Decimal,
                                        lTax As Decimal, mTax As Decimal) As MnRTotals
        If lines Is Nothing Then Return New MnRTotals()
        Dim sub_ As DataTable = lines.Clone()
        For Each r As DataRow In lines.Rows
            Dim p As String = MnRDb.S(r, "Party").ToUpperInvariant()
            If p.Length = 0 Then p = "O"
            If p = party Then sub_.ImportRow(r)
        Next
        Return MnRCalc.Totals(sub_, rate, lTax, mTax)
    End Function

    Private Shared Function Chunk(s As String, index As Integer) As String
        If String.IsNullOrEmpty(s) Then Return ""
        Dim start As Integer = index * 70
        If start >= s.Length Then Return ""
        Return s.Substring(start, Math.Min(70, s.Length - start))
    End Function

    Private Shared Function Dflt(v As String, d As String) As String
        If String.IsNullOrEmpty(v) Then Return d
        Return v
    End Function

    Private Shared Function DateVal(r As DataRow, col As String) As Object
        If r Is Nothing OrElse Not r.Table.Columns.Contains(col) OrElse r.IsNull(col) Then Return Nothing
        Dim dt As DateTime
        If TypeOf r(col) Is DateTime Then Return DirectCast(r(col), DateTime)
        If DateTime.TryParse(Convert.ToString(r(col)), CultureInfo.InvariantCulture, DateTimeStyles.None, dt) Then Return dt
        Return Nothing
    End Function

    Private Shared Function Flag(r As DataRow, col As String) As Boolean
        Dim s As String = MnRDb.S(r, col).ToUpperInvariant()
        Return s = "Y" OrElse s = "T" OrElse s = "1" OrElse s = "TRUE"
    End Function

    Private Shared Function Sha256(s As String) As String
        Using h As System.Security.Cryptography.SHA256 = System.Security.Cryptography.SHA256.Create()
            Dim b As Byte() = h.ComputeHash(Encoding.UTF8.GetBytes(If(s, "")))
            Dim sb As New StringBuilder(64)
            For Each x As Byte In b
                sb.Append(x.ToString("x2", CultureInfo.InvariantCulture))
            Next
            Return sb.ToString()
        End Using
    End Function

End Class
