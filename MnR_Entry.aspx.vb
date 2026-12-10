Imports System
Imports System.IO
Imports System.Web
Imports System.Web.UI

' ============================================================================
'  MnR_Entry.aspx.vb
'  หน้านี้ไม่แตะฐานข้อมูลเลย — ข้อมูลทุกอย่างไหลผ่าน api_mnr.ashx ทางฝั่ง JS
'  code-behind มีหน้าที่แค่ 2 อย่าง
'    1) กันคนที่ยังไม่ login
'    2) ออกเลขเวอร์ชันไฟล์ css/js จากเวลาแก้ไขไฟล์ ให้เบราว์เซอร์โหลดของใหม่
'       (เคยเจอปัญหาแก้ js แล้วผู้ใช้ไม่เห็นของใหม่ เพราะ cache ค้าง)
'
'  AssetVer ถูกเขียนซ้ำในทุกหน้าของโฟลเดอร์นี้โดยตั้งใจ — โปรเจกต์นี้เป็น Web Site
'  ไม่ใช่ Web Application คลาสที่โหลดด้วย <%@ Assembly Src %> (MnRCore.vb) จึงใช้
'  ร่วมกับไฟล์ CodeFile ไม่ได้ และการย้ายไป App_Code จะขัดคำสั่งที่ให้เก็บทุกอย่าง
'  ไว้ในโฟลเดอร์ MnR เท่านั้น
' ============================================================================
Partial Class MnR_Entry
    Inherits Page

    Protected Sub Page_Load(sender As Object, e As EventArgs) Handles Me.Load
        If Session("Username") Is Nothing OrElse
           Convert.ToString(Session("Username")).Trim().Length = 0 Then
            Response.Redirect("~/LoginSub.aspx?rt=" & Server.UrlEncode(Request.RawUrl), False)
            Context.ApplicationInstance.CompleteRequest()
            Return
        End If
        ' สร้าง tag ของ css/js ที่นี่ ไม่ฝัง <%= %> ไว้ในแอตทริบิวต์ของ .aspx
        ' เพราะตัว auto-format ของ IDE แทรกช่องว่างเข้าไปในสตริงทุกครั้งที่บันทึก
        ' แล้วเลขเวอร์ชันจะเพี้ยนเงียบ ๆ (cache ไม่ล้าง ผู้ใช้ไม่เห็นของใหม่)
        litHeadAssets.Text = AssetCss("MnR.css")
        ' MnR_Slip.js ต้องมาก่อน MnR_Entry.js — ตัวหลังเรียก M.slip ตอนผูกปุ่ม
        litFootAssets.Text = AssetJs("MnR.js") & AssetJs("MnR_Slip.js") &
                             AssetJs("MnR_Rules.js") & AssetJs("MnR_Entry.js")
    End Sub

    ' ใช้เวลาแก้ไขไฟล์เป็นเลขเวอร์ชัน — ไฟล์เปลี่ยนเมื่อไหร่ URL เปลี่ยนตาม
    ' ต้องเป็น Server.MapPath(name) ไม่ใช่ Server.MapPath("~/" & name)
    ' เพราะ "~/" จะชี้ไป root ของเว็บ ไม่ใช่โฟลเดอร์ของหน้านี้ แล้วจะได้ "1" ตลอด
    Protected Function AssetVer(name As String) As String
        Try
            Dim p As String = Server.MapPath(name)
            If File.Exists(p) Then
                Return File.GetLastWriteTimeUtc(p).Ticks.ToString()
            End If
        Catch
        End Try
        Return "1"
    End Function

    Protected ReadOnly Property CurrentUser() As String
        Get
            Return Convert.ToString(Session("Username")).Trim()
        End Get
    End Property

    ' คืน tag เต็มพร้อมเลขเวอร์ชัน ให้ Page_Load เอาไปใส่ Literal
    Protected Function AssetCss(name As String) As String
        Return "<link rel=""stylesheet"" href=""" & name & "?v=" & AssetVer(name) & """ />"
    End Function

    Protected Function AssetJs(name As String) As String
        Return "<script src=""" & name & "?v=" & AssetVer(name) & """></script>" & vbCrLf
    End Function

End Class