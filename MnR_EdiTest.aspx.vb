Imports System
Imports System.IO
Imports System.Web.UI

' หน้าเจนไฟล์ EDI สำหรับทดสอบ — ข้อมูลทุกอย่างไหลผ่าน api_mnr.ashx
' (op=edi.test ใช้ข้อมูลสมมติ / op=edi.preview ใช้ใบประเมินจริงแต่ไม่เขียนดิสก์)
' code-behind ทำแค่กันคนที่ไม่ได้ login และออกเลขเวอร์ชันไฟล์ css/js
' ดูเหตุผลที่ AssetVer ถูกเขียนซ้ำทุกหน้าได้ที่ MnR_Entry.aspx.vb
Partial Class MnR_EdiTest
    Inherits Page

    Protected Sub Page_Load(sender As Object, e As EventArgs) Handles Me.Load
        If Session("Username") Is Nothing OrElse
           Convert.ToString(Session("Username")).Trim().Length = 0 Then
            Response.Redirect("~/LoginSub.aspx?rt=" & Server.UrlEncode(Request.RawUrl), False)
            Context.ApplicationInstance.CompleteRequest()
        End If
        ' สร้าง tag ของ css/js ที่นี่ ไม่ฝัง <%= %> ไว้ในแอตทริบิวต์ของ .aspx
        ' เพราะตัว auto-format ของ IDE แทรกช่องว่างเข้าไปในสตริงทุกครั้งที่บันทึก
        ' แล้วเลขเวอร์ชันจะเพี้ยนเงียบ ๆ (cache ไม่ล้าง ผู้ใช้ไม่เห็นของใหม่)
        litHeadAssets.Text = AssetCss("MnR.css")
        litFootAssets.Text = AssetJs("MnR.js") & AssetJs("MnR_EdiTest.js")
    End Sub

    Protected Function AssetVer(name As String) As String
        Try
            Dim p As String = Server.MapPath(name)
            If File.Exists(p) Then Return File.GetLastWriteTimeUtc(p).Ticks.ToString()
        Catch
        End Try
        Return "1"
    End Function

    ' คืน tag เต็มพร้อมเลขเวอร์ชัน ให้ Page_Load เอาไปใส่ Literal
    Protected Function AssetCss(name As String) As String
        Return "<link rel=""stylesheet"" href=""" & name & "?v=" & AssetVer(name) & """ />"
    End Function

    Protected Function AssetJs(name As String) As String
        Return "<script src=""" & name & "?v=" & AssetVer(name) & """></script>" & vbCrLf
    End Function

End Class