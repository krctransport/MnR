<%@ Page Language="vb" AutoEventWireup="false" CodeFile="MnR_Config.aspx.vb" Inherits="MnR_Config" %>
    <!DOCTYPE html>
    <html lang="th">

    <head runat="server">
        <meta charset="utf-8" />
    <%-- ไม่มีไอคอน เบราว์เซอร์จะยิงหา /favicon.ico แล้วได้ 404 ทุกครั้งที่เปิดหน้า
         ซึ่งไปปนใน console จนบังข้อผิดพลาดจริงที่ต้องการดู --%>
    <link rel="icon" type="image/svg+xml" href="favicon.svg" />
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
        <meta name="theme-color" content="#0f766e" />
        <title>ตั้งค่าส่ง EDI | M&amp;R | KRC</title>
        <link href="https://fonts.googleapis.com/css2?family=Noto+Sans+Thai:wght@400;500;600;700;800&display=swap"
            rel="stylesheet" />
        <asp:Literal ID="litHeadAssets" runat="server" />
    </head>

    <body>
        <form id="f" runat="server">
            <div class="mnr-shell">

                <div class="mnr-top">
                    <span class="mnr-logo">⚙️</span>
                    <div style="min-width:0">
                        <h1>ตั้งค่าส่งข้อมูล EDI</h1>
                        <div class="sub">รูปแบบไฟล์ ปลายทาง และค่าตั้งต้นของแต่ละสายเรือ</div>
                    </div>
                    <span class="spacer"></span>
                    <select id="op" class="mnr-sel" style="width:auto;min-width:130px"></select>
                </div>

                <nav class="mnr-nav">
                    <a href="MnR_Entry.aspx">✏️ คีย์ EOR</a>
                    <a href="MnR_List.aspx">📋 EOR ทั้งหมด</a>
                    <a href="MnR_Monitor.aspx">📊 Monitor</a>
                    <a href="MnR_GateIn.aspx">🚪 GATEIN</a>
                    <a href="MnR_Tariff.aspx">฿ ตารางราคา</a>
        <a data-krc-only href="MnR_EdiTest.aspx">🧪 เจนไฟล์ทดสอบ</a>
                    <a data-krc-only href="MnR_Config.aspx" aria-current="page">⚙️ ตั้งค่า EDI</a>
                </nav>

                <div id="topMsg"></div>

                <%-- ══════════ รหัสองค์กร ══════════ ค่าพวกนี้ ONE เป็นคนออกให้ ห้ามเดา ถ้าใส่ผิด ONE จะตีกลับทั้งไฟล์
                    --%>
                    <section class="mnr-card">
                        <header>
                            <h2>รหัสองค์กร</h2>
                            <span style="flex:1"></span>
                            <span class="hint">สายเรือเป็นคนออกรหัสให้ ห้ามตั้งเอง</span>
                        </header>
                        <div class="body">
                            <div class="mnr-grid c3">
                                <div class="mnr-f">
                                    <label for="ConfigName">ชื่อชุดค่าตั้ง</label>
                                    <input id="ConfigName" class="mnr-in" type="text" maxlength="100" />
                                </div>
                                <div class="mnr-f">
                                    <label for="DepotCode">รหัสลาน (DPT_TRM) <span class="req">*</span></label>
                                    <input id="DepotCode" class="mnr-in" type="text" maxlength="9"
                                        style="text-transform:uppercase;font-family:var(--mono)"
                                        placeholder="THLCHKRCA" />
                                    <span class="note">9 ตัวอักษร · ใช้เป็นคำนำหน้าเลขที่ EORด้วย</span>
                                </div>
                                <div class="mnr-f">
                                    <label for="LessorCode">รหัสเจ้าของตู้ (LSR_OWNER)</label>
                                    <input id="LessorCode" class="mnr-in" type="text" maxlength="9"
                                        style="text-transform:uppercase;font-family:var(--mono)" placeholder="ONE" />
                                </div>
                                <div class="mnr-f">
                                    <label for="VendorCode">รหัสผู้ขาย (Vendor Code)</label>
                                    <input id="VendorCode" class="mnr-in" type="text" maxlength="4"
                                        style="text-transform:uppercase;font-family:var(--mono)" placeholder="KRCA" />
                                    <span class="note">4 ตัวท้ายของรหัสลาน · ใช้ตั้งหัวเรื่องอีเมลตอนส่งรูป · เว้นว่าง =
                                        ตัดจากรหัสลานให้เอง</span>
                                </div>
                                <div class="mnr-f">
                                    <label for="ShopCode">รหัสอู่ซ่อม</label>
                                    <input id="ShopCode" class="mnr-in" type="text" maxlength="10" />
                                </div>
                                <div class="mnr-f">
                                    <label for="TariffCode">ตารางค่าซ่อมที่อ้างอิง</label>
                                    <input id="TariffCode" class="mnr-in" type="text" maxlength="10"
                                        placeholder="ONE" />
                                </div>
                                <div class="mnr-f">
                                    <label>เปิดใช้งาน</label>
                                    <div class="mnr-seg">
                                        <label><input type="radio" name="IsActive" value="1"
                                                checked /><span>ใช้งาน</span></label>
                                        <label><input type="radio" name="IsActive"
                                                value="0" /><span>ปิดไว้</span></label>
                                    </div>
                                </div>
                            </div>
                        </div>
                    </section>

                    <%-- ══════════ ค่าตั้งต้นเรื่องเงิน ══════════ --%>
                        <section class="mnr-card">
                            <header>
                                <h2>ค่าตั้งต้นเรื่องเงิน</h2>
                                <span style="flex:1"></span>
                                <span class="hint">ใช้เติมให้อัตโนมัติตอนคีย์ใบใหม่</span>
                            </header>
                            <div class="body">
                                <div class="mnr-grid c4">
                                    <div class="mnr-f">
                                        <label for="LabourRate">ค่าแรงต่อชั่วโมง</label>
                                        <input id="LabourRate" class="mnr-in num" type="text" inputmode="decimal" />
                                    </div>
                                    <div class="mnr-f">
                                        <label for="BaseCurrency">สกุลเงิน</label>
                                        <input id="BaseCurrency" class="mnr-in" type="text" maxlength="3"
                                            style="text-transform:uppercase" placeholder="THB" />
                                    </div>
                                    <div class="mnr-f">
                                        <label for="LabourTaxPct">ภาษีค่าแรง %</label>
                                        <input id="LabourTaxPct" class="mnr-in num" type="text" inputmode="decimal" />
                                    </div>
                                    <div class="mnr-f">
                                        <label for="MaterialTaxPct">ภาษีค่าอุปกรณ์ %</label>
                                        <input id="MaterialTaxPct" class="mnr-in num" type="text" inputmode="decimal" />
                                    </div>
                                    <div class="mnr-f">
                                        <label for="DefaultUom">หน่วยวัดตั้งต้น</label>
                                        <select id="DefaultUom" class="mnr-sel">
                                            <option value="MMT">MMT — มิลลิเมตร</option>
                                            <option value="CMT">CMT — เซนติเมตร</option>
                                            <option value="MTR">MTR — เมตร</option>
                                            <option value="INH">INH — นิ้ว</option>
                                            <option value="FOT">FOT — ฟุต</option>
                                        </select>
                                        <span class="note">สเปก EDI รับได้แค่ 5 ค่านี้</span>
                                    </div>
                                </div>
                            </div>
                        </section>

                        <%-- ══════════ ปลายทางและรูปแบบไฟล์ ══════════ --%>
                            <section class="mnr-card">
                                <header>
                                    <h2>ปลายทางและรูปแบบไฟล์</h2>
                                </header>
                                <div class="body">
                                    <div class="mnr-grid c2">
                                        <div class="mnr-f">
                                            <label>ช่องทางส่ง</label>
                                            <div class="mnr-seg">
                                                <label><input type="radio" name="Transport" value="EMAIL"
                                                        checked /><span>อีเมล</span></label>
                                                <label><input type="radio" name="Transport"
                                                        value="FILE" /><span>วางไฟล์</span></label>
                                                <label><input type="radio" name="Transport"
                                                        value="SFTP" /><span>SFTP</span></label>
                                                <label><input type="radio" name="Transport"
                                                        value="BOTH" /><span>ทั้งคู่</span></label>
                                            </div>
                                            <span class="note">
                                                ONE รับไฟล์ทาง<strong>อีเมลเท่านั้น</strong> (คู่มือข้อ 4.1)
                                                ไม่มีช่องทาง SFTP ให้
                                                ระบบจะสร้างไฟล์ให้ดาวน์โหลดไปแนบอีเมล
                                                และวางสำเนาไว้ในโฟลเดอร์ด้านล่างถ้าระบุไว้
                                            </span>
                                        </div>
                                        <div class="mnr-f">
                                            <label for="FileEncoding">การเข้ารหัสอักขระ</label>
                                            <select id="FileEncoding" class="mnr-sel">
                                                <option value="ASCII">ASCII (ที่ ONE กำหนด)</option>
                                                <option value="UTF8">UTF-8 (ไม่มี BOM)</option>
                                            </select>
                                        </div>
                                        <div class="mnr-f span2">
                                            <label for="FolderPath">โฟลเดอร์ที่วางไฟล์</label>
                                            <input id="FolderPath" class="mnr-in" type="text" maxlength="300"
                                                style="font-family:var(--mono);font-size:15px"
                                                placeholder="\\krc-nt1\EIR\EDI\ONE\Out\" />
                                            <span class="note">เว้นว่างได้ — จะไม่เขียนดิสก์
                                                แต่ยังดาวน์โหลดไฟล์จากหน้าเว็บได้</span>
                                        </div>
                                        <div class="mnr-f span2">
                                            <label for="ArchivePath">โฟลเดอร์เก็บสำเนา</label>
                                            <input id="ArchivePath" class="mnr-in" type="text" maxlength="300"
                                                style="font-family:var(--mono);font-size:15px"
                                                placeholder="\\krc-nt1\EIR\EDI\ONE\Archive\" />
                                        </div>
                                        <div class="mnr-f span2">
                                            <label for="FilePattern">รูปแบบชื่อไฟล์</label>
                                            <input id="FilePattern" class="mnr-in" type="text" maxlength="200"
                                                style="font-family:var(--mono);font-size:15px" />
                                            <span class="note">
                                                ใช้ตัวแทนได้: <code>{REC}</code> ชนิดเรคคอร์ด · <code>{DEPOT}</code>
                                                รหัสลาน ·
                                                <code>{yyyy}{MM}{dd}{HH}{mm}{ss}</code> วันเวลา · <code>{SEQ}</code>
                                                เลขลำดับ
                                            </span>
                                            <div class="mnr-msg info" id="nameSample"
                                                style="margin-top:8px;font-family:var(--mono)"></div>
                                        </div>
                                        <div class="mnr-f">
                                            <label>ตัวจบบรรทัด</label>
                                            <div class="mnr-seg">
                                                <label><input type="radio" name="LineEnding" value="CRLF"
                                                        checked /><span>CRLF (Windows)</span></label>
                                                <label><input type="radio" name="LineEnding" value="LF" /><span>LF
                                                        (Unix)</span></label>
                                            </div>
                                        </div>
                                        <div class="mnr-f">
                                            <label>เติมช่องว่างท้ายบรรทัด</label>
                                            <div class="mnr-seg">
                                                <label><input type="radio" name="PadTrailing" value="1"
                                                        checked /><span>เติมให้ครบ</span></label>
                                                <label><input type="radio" name="PadTrailing"
                                                        value="0" /><span>ตัดท้ายทิ้ง</span></label>
                                            </div>
                                            <span class="note">
                                                เติมให้ครบ = ทุกบรรทัดยาวเท่าความยาวเรคคอร์ดเสมอ (WESTIM 1209 · WESTIMDT
                                                386)
                                                ปลอดภัยกว่าถ้าไม่แน่ใจ
                                            </span>
                                        </div>
                                    </div>
                                </div>
                            </section>

                            <%-- ══════════ อีเมลที่ลงทะเบียนกับ SeaOnline ══════════ คู่มือข้อ 3 — ONE
                                ผูกการรับส่งไว้กับอีเมล 3 กล่องนี้ ไฟล์ที่ส่งจากอีเมลอื่นที่ไม่ได้ลงทะเบียน ONE จะไม่รับ
                                --%>
                                <section class="mnr-card">
                                    <header>
                                        <h2>อีเมลที่ลงทะเบียนกับ SeaOnline</h2>
                                        <span style="flex:1"></span>
                                        <span class="hint">ต้องตรงกับที่แจ้ง ONE ไว้</span>
                                    </header>
                                    <div class="body">
                                        <div class="mnr-grid c2">
                                            <div class="mnr-f">
                                                <label for="UploadEmail">Data Upload Email <span
                                                        class="req">*</span></label>
                                                <input id="UploadEmail" class="mnr-in" type="email" maxlength="200"
                                                    autocomplete="off" />
                                                <span class="note">กล่องที่ใช้ <strong>ส่งออก</strong> ไฟล์ EDI
                                                    และรูปความเสียหาย</span>
                                            </div>
                                            <div class="mnr-f">
                                                <label for="ReportEmail">Report Recipients Email</label>
                                                <input id="ReportEmail" class="mnr-in" type="email" maxlength="200"
                                                    autocomplete="off" />
                                                <span class="note">
                                                    กล่องที่ <strong>รับ</strong> รายงาน — ไฟล์ผิดจะได้ error report
                                                    ภายใน 4 ชม.
                                                    และได้รายงานสรุปพร้อมคำสั่งจาก ONE วันละ 2 ครั้ง
                                                </span>
                                            </div>
                                            <div class="mnr-f span2">
                                                <label for="AdminEmail">Administrative Contact Email</label>
                                                <input id="AdminEmail" class="mnr-in" type="email" maxlength="200"
                                                    autocomplete="off" />
                                            </div>
                                        </div>
                                        <div class="mnr-msg info" style="margin-top:14px">
                                            หัวเรื่องอีเมลตอนส่งรูปความเสียหายต้องเป็น
                                            <code>"รหัสผู้ขาย"-"เลขที่ EOR"-"เลขบรรทัด"</code>
                                            <span id="subjSample"
                                                style="font-family:var(--mono);font-weight:800"></span>
                                        </div>
                                    </div>
                                </section>

                                <%-- ══════════ ส่งอีเมล ══════════
                                     ONE รับไฟล์ทางอีเมลอย่างเดียว ส่วนนี้จึงเป็นช่องทางส่งจริง
                                     ไม่ใช่ของสำรอง — SFTP ด้านล่างไม่ได้ใช้กับ ONE --%>
                                <section class="mnr-card">
                                    <header>
                                        <h2>ส่งอีเมล</h2>
                                        <span style="flex:1"></span>
                                        <span class="hint">ช่องทางส่งจริงของ ONE</span>
                                    </header>
                                    <div class="body">

                                        <div class="mnr-msg info">
                                            <div>
                                                <div><strong>ระบบส่งอีเมลกี่ฉบับ และฉบับไหนมีอะไร</strong></div>
                                                <ul style="margin:6px 0 0;padding-left:22px;line-height:1.85">
                                                    <li><strong>ฉบับที่ 1 — ไฟล์ EDI</strong><br />
                                                        แนบ <code>WESTIM…txt</code> + <code>WESTIMDT…txt</code>
                                                        (และ <code>GATEIN…txt</code> ตอนแจ้งวันซ่อมเสร็จ)
                                                        ส่งครั้งเดียวต่อรอบส่ง หลายใบรวมในไฟล์เดียวได้</li>
                                                    <li><strong>ฉบับที่ 2 เป็นต้นไป — รูปความเสียหาย</strong><br />
                                                        <u>หนึ่งฉบับต่อหนึ่งบรรทัดซ่อม</u> แนบ JPG ของบรรทัดนั้น
                                                        หัวเรื่องต้องเป็น
                                                        <code>รหัสผู้ขาย-เลขที่ EOR-เลขบรรทัด</code> เป๊ะ ๆ
                                                        เพราะ ONE ใช้หัวเรื่องจับคู่รูปกับบรรทัด ไม่ได้ดูชื่อไฟล์<br />
                                                        ใบที่มี 3 บรรทัดและมีรูปครบ = ส่งอีเมลรูป 3 ฉบับ</li>
                                                    <li>ทั้งหมดต้องส่งจาก
                                                        <strong>Data Upload Email</strong> ที่ลงทะเบียนไว้
                                                        ส่งจากที่อยู่อื่น ONE จะไม่รับ</li>
                                                </ul>
                                            </div>
                                        </div>

                                        <div class="mnr-grid c4" style="margin-top:14px">
                                            <div class="mnr-f span2">
                                                <label for="SmtpHost">เซิร์ฟเวอร์อีเมล (SMTP Host)</label>
                                                <input id="SmtpHost" class="mnr-in" type="text" maxlength="120"
                                                    placeholder="smtp.office365.com" autocomplete="off" />
                                                <span class="note">เครื่องที่ใช้ส่ง ไม่ใช่ที่อยู่อีเมล</span>
                                            </div>
                                            <div class="mnr-f">
                                                <label for="SmtpPort">พอร์ต</label>
                                                <input id="SmtpPort" class="mnr-in num" type="text"
                                                    inputmode="numeric" placeholder="587" />
                                                <span class="note">587 = STARTTLS · 465 = SSL · 25 = ไม่เข้ารหัส</span>
                                            </div>
                                            <div class="mnr-f">
                                                <label for="SmtpSsl">เข้ารหัส</label>
                                                <select id="SmtpSsl" class="mnr-sel">
                                                    <option value="1">เปิด (แนะนำ)</option>
                                                    <option value="0">ปิด</option>
                                                </select>
                                            </div>

                                            <div class="mnr-f span2">
                                                <label for="SmtpUser">ชื่อผู้ใช้</label>
                                                <input id="SmtpUser" class="mnr-in" type="text" maxlength="200"
                                                    placeholder="edi@krctrans.com" autocomplete="off" />
                                                <span class="note">เว้นว่าง = ใช้สิทธิ์ของเครื่อง (ไม่ยืนยันตัวตน)</span>
                                            </div>
                                            <div class="mnr-f span2">
                                                <label for="SmtpPassword">รหัสผ่าน</label>
                                                <input id="SmtpPassword" class="mnr-in" type="password"
                                                    maxlength="300" autocomplete="new-password"
                                                    placeholder="เว้นว่างไว้ = ไม่เปลี่ยนของเดิม" />
                                                <span class="note" id="smtpPwState"></span>
                                            </div>

                                            <div class="mnr-f span2">
                                                <label for="SenderEmail">อีเมลผู้ส่ง (From)</label>
                                                <input id="SenderEmail" class="mnr-in" type="email" maxlength="200"
                                                    placeholder="edi@krctrans.com" autocomplete="off" />
                                                <span class="note">
                                                    <strong>ต้องตรงกับ Data Upload Email</strong> ที่ลงทะเบียนกับ ONE
                                                    ไม่งั้นอีเมลถูกปฏิเสธทั้งฉบับ
                                                </span>
                                            </div>
                                            <div class="mnr-f span2">
                                                <label for="SenderName">ชื่อผู้ส่งที่แสดง</label>
                                                <input id="SenderName" class="mnr-in" type="text" maxlength="120"
                                                    placeholder="KRC M&amp;R" autocomplete="off" />
                                            </div>

                                            <div class="mnr-f span2">
                                                <label for="DataMailTo">ส่งไฟล์ EDI ไปที่</label>
                                                <input id="DataMailTo" class="mnr-in" type="text" maxlength="300"
                                                    placeholder="onesupport@seaonline.net" autocomplete="off" />
                                                <span class="note">คั่นหลายที่อยู่ด้วยลูกน้ำ · เว้นว่าง = ใช้ Data Upload Email</span>
                                            </div>
                                            <div class="mnr-f span2">
                                                <label for="MailCc">สำเนาถึง (CC)</label>
                                                <input id="MailCc" class="mnr-in" type="text" maxlength="300"
                                                    autocomplete="off" />
                                                <span class="note">เก็บสำเนาไว้ที่กล่องของลานเองก็ได้</span>
                                            </div>

                                            <div class="mnr-f span2">
                                                <label for="SubjectData">หัวเรื่อง — อีเมลไฟล์ EDI</label>
                                                <input id="SubjectData" class="mnr-in" type="text" maxlength="200"
                                                    style="font-family:var(--mono)" autocomplete="off" />
                                                <span class="note">
                                                    ใช้ได้: {REC} {DEPOT} {yyyy} {MM} {dd} {HH} {mm} ·
                                                    คู่มือไม่ได้บังคับรูปแบบของฉบับนี้
                                                </span>
                                            </div>
                                            <div class="mnr-f span2">
                                                <label for="SubjectPhoto">หัวเรื่อง — อีเมลรูป <span class="req">*</span></label>
                                                <input id="SubjectPhoto" class="mnr-in" type="text" maxlength="200"
                                                    style="font-family:var(--mono)" autocomplete="off" />
                                                <span class="note">
                                                    <strong>ห้ามเปลี่ยนรูปแบบ</strong> — ONE บังคับเป็น
                                                    {DEPOT}-{EST}-{LINE} เท่านั้น (ข้อ 4.1)
                                                </span>
                                            </div>
                                        </div>

                                        <%-- ทดสอบส่งจริง ก่อนเอาไปใช้กับสายเรือ --%>
                                        <div class="mnr-sec" style="margin-top:18px">ทดสอบส่งอีเมล</div>
                                        <div class="mnr-grid c4">
                                            <div class="mnr-f span2">
                                                <label for="testFrom">ส่งจาก (ทดสอบครั้งนี้)</label>
                                                <input id="testFrom" class="mnr-in" type="email" maxlength="200"
                                                    placeholder="เว้นว่าง = ใช้อีเมลผู้ส่งที่ตั้งไว้ด้านบน"
                                                    autocomplete="off" />
                                                <span class="note">
                                                    ใช้ลองว่ากล่องไหนส่งผ่าน กล่องไหนโดนปฏิเสธ
                                                    โดยไม่ต้องแก้ค่าตั้งแล้วบันทึกไปมา —
                                                    <strong>ค่านี้ไม่ถูกบันทึก</strong>
                                                </span>
                                            </div>
                                            <div class="mnr-f span2">
                                                <label for="testTo">ส่งทดสอบไปที่</label>
                                                <input id="testTo" class="mnr-in" type="email" maxlength="200"
                                                    placeholder="edi@krctrans.com" autocomplete="off" />
                                                <span class="note">ใส่อีเมลของเราเอง ไม่ต้องส่งหาสายเรือ</span>
                                            </div>
                                            <div class="mnr-f">
                                                <label for="testKind">แบบ</label>
                                                <select id="testKind" class="mnr-sel">
                                                    <option value="DATA">ไฟล์ EDI (แนบไฟล์ตัวอย่าง)</option>
                                                    <option value="PHOTO">รูป (ดูหัวเรื่องตามรูปแบบของ ONE)</option>
                                                </select>
                                            </div>
                                            <div class="mnr-f">
                                                <label>&nbsp;</label>
                                                <button type="button" id="btnMailTest" class="mnr-btn primary">
                                                    ส่งอีเมลทดสอบ
                                                </button>
                                            </div>
                                        </div>
                                        <div id="mailPrev" style="margin-top:12px"></div>
                                    </div>
                                </section>
                                <%-- ══════════ SFTP ══════════ --%>
                                    <section class="mnr-card">
                                        <header>
                                            <h2>SFTP</h2>
                                            <span style="flex:1"></span>
                                            <span class="hint">กรอกไว้ล่วงหน้าได้ ตัวส่งจะมาใช้ภายหลัง</span>
                                        </header>
                                        <div class="body">
                                            <div class="mnr-grid c4">
                                                <div class="mnr-f span2">
                                                    <label for="SftpHost">เครื่องปลายทาง</label>
                                                    <input id="SftpHost" class="mnr-in" type="text" maxlength="120"
                                                        autocomplete="off" />
                                                </div>
                                                <div class="mnr-f">
                                                    <label for="SftpPort">พอร์ต</label>
                                                    <input id="SftpPort" class="mnr-in num" type="text"
                                                        inputmode="numeric" value="22" />
                                                </div>
                                                <div class="mnr-f">
                                                    <label for="SftpUser">ชื่อผู้ใช้</label>
                                                    <input id="SftpUser" class="mnr-in" type="text" maxlength="120"
                                                        autocomplete="off" />
                                                </div>
                                                <div class="mnr-f span2">
                                                    <label for="SftpPassword">รหัสผ่าน</label>
                                                    <input id="SftpPassword" class="mnr-in" type="password"
                                                        maxlength="200" autocomplete="new-password"
                                                        placeholder="เว้นว่าง = ไม่เปลี่ยนรหัสเดิม" />
                                                    <span class="note" id="pwState"></span>
                                                </div>
                                                <div class="mnr-f span2">
                                                    <label for="SftpRemoteDir">โฟลเดอร์ปลายทาง</label>
                                                    <input id="SftpRemoteDir" class="mnr-in" type="text" maxlength="300"
                                                        style="font-family:var(--mono);font-size:15px" />
                                                </div>
                                            </div>
                                        </div>
                                    </section>

                                    <%-- ══════════ รอบการส่ง ══════════ --%>
                                        <section class="mnr-card">
                                            <header>
                                                <h2>รอบการส่ง</h2>
                                            </header>
                                            <div class="body">
                                                <div class="mnr-grid c2">
                                                    <div class="mnr-f">
                                                        <label>ส่งทันทีเมื่ออนุมัติใบ</label>
                                                        <div class="mnr-seg">
                                                            <label><input type="radio" name="SendOnApprove" value="1"
                                                                    checked /><span>ส่งทันที</span></label>
                                                            <label><input type="radio" name="SendOnApprove"
                                                                    value="0" /><span>รอรอบ</span></label>
                                                        </div>
                                                    </div>
                                                    <div class="mnr-f">
                                                        <label>ให้ระบบส่งเองตามรอบ</label>
                                                        <div class="mnr-seg">
                                                            <label><input type="radio" name="AutoSend"
                                                                    value="1" /><span>เปิด</span></label>
                                                            <label><input type="radio" name="AutoSend" value="0"
                                                                    checked /><span>ปิด</span></label>
                                                        </div>
                                                        <span class="note">เปิดไว้เผื่องานตั้งเวลาในอนาคต
                                                            ตอนนี้ยังไม่มีตัวรันตามรอบ</span>
                                                    </div>
                                                    <div class="mnr-f span2">
                                                        <label for="Remark">หมายเหตุ</label>
                                                        <textarea id="Remark" class="mnr-ta"></textarea>
                                                    </div>
                                                </div>
                                            </div>
                                        </section>

                                        <%-- ══════════ โครงสร้างไฟล์ที่ระบบใช้จริง ══════════ อ่านจาก edi-layout.json
                                            ที่ถอดมาจากคู่มือของ ONE
                                            โชว์ไว้ให้ตรวจสอบย้อนได้ว่าระบบเข้าใจสเปกตรงกับคู่มือ --%>
                                            <section class="mnr-card">
                                                <header>
                                                    <h2>โครงสร้างไฟล์ EDI ที่ระบบใช้</h2>
                                                    <span style="flex:1"></span>
                                                    <select id="recSel" class="mnr-sel" style="width:auto">
                                                        <option value="WESTIM">WESTIM — หัว EOR</option>
                                                        <option value="WESTIMDT">WESTIMDT — บรรทัดซ่อม</option>
                                                        <option value="GATEIN">GATEIN — ตู้เข้าลาน</option>
                                                    </select>
                                                </header>
                                                <div class="body">
                                                    <div id="layoutInfo" class="mnr-msg info"></div>
                                                    <div class="mnr-tw" style="max-height:460px;overflow-y:auto">
                                                        <table class="mnr-tb" id="layoutTb">
                                                            <thead>
                                                                <tr>
                                                                    <th>#</th>
                                                                    <th>ฟิลด์</th>
                                                                    <th>ตำแหน่ง</th>
                                                                    <th>กว้าง</th>
                                                                    <th>ชนิด</th>
                                                                    <th>บังคับ</th>
                                                                    <th>คำอธิบาย</th>
                                                                </tr>
                                                            </thead>
                                                            <tbody></tbody>
                                                        </table>
                                                    </div>
                                                </div>
                                            </section>

            </div>

            <div class="mnr-foot">
                <div class="row">
                    <div class="tot">
                        <div class="lbl">ชุดค่าตั้งที่กำลังแก้</div>
                        <div class="val" id="curOp" style="font-size:20px">—</div>
                        <div class="brk" id="curInfo"></div>
                    </div>
                    <button type="button" id="btnReload" class="mnr-btn">↻ โหลดใหม่</button>
                    <button type="button" id="btnSave" class="mnr-btn primary lg">💾 บันทึกค่าตั้ง</button>
                </div>
            </div>

            <asp:Literal ID="litFootAssets" runat="server" />
        </form>
    </body>

    </html>