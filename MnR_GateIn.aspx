<%@ Page Language="vb" AutoEventWireup="false" CodeFile="MnR_GateIn.aspx.vb" Inherits="MnR_GateIn" %>
    <!DOCTYPE html>
    <html lang="th">

    <head runat="server">
        <meta charset="utf-8" />
        <link rel="icon" type="image/svg+xml" href="favicon.svg" />
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
        <meta name="theme-color" content="#0f766e" />
        <title>GATEIN · แจ้งตู้พร้อมใช้ | M&amp;R | KRC</title>
        <link href="https://fonts.googleapis.com/css2?family=Noto+Sans+Thai:wght@400;500;600;700;800&display=swap"
            rel="stylesheet" />
        <script src="https://cdn.jsdelivr.net/npm/sweetalert2@11"></script>
        <asp:Literal ID="litHeadAssets" runat="server" />
    </head>

    <body>
        <form id="f" runat="server">
            <div class="mnr-shell">

                <div class="mnr-top">
                    <span class="mnr-logo">🚪</span>
                    <div style="min-width:0">
                        <h1>GATEIN · แจ้งตู้พร้อมใช้</h1>
                        <div class="sub">ตู้ที่ผ่าน AV แล้ว (AVStatus = Y) · วันที่งานเสร็จใช้ AVDateTime</div>
                    </div>
                    <span class="spacer"></span>
                    <button type="button" id="btnReload" class="mnr-btn icon" title="โหลดใหม่">🔄</button>
                </div>

                <nav class="mnr-nav">
                    <a href="MnR_Entry.aspx">✏️ คีย์ EOR</a>
                    <a href="MnR_List.aspx">📋 EOR ทั้งหมด</a>
                    <a href="MnR_Monitor.aspx">📊 Monitor</a>
                    <a href="MnR_GateIn.aspx" aria-current="page">🚪 GATEIN</a>
                    <a href="MnR_Tariff.aspx">฿ ตารางราคา</a>
                    <a data-krc-only href="MnR_EdiTest.aspx">🧪 เจนไฟล์ทดสอบ</a>
                    <a data-krc-only href="MnR_Config.aspx">⚙️ ตั้งค่า EDI</a>
                </nav>

                <section class="mnr-card mnr-filterbar">
                    <div class="body">
                        <label class="fl" for="from">ตั้งแต่</label>
                        <input id="from" class="mnr-in" type="date" />
                        <label class="fl" for="to">ถึง</label>
                        <input id="to" class="mnr-in" type="date" />
                        <div class="mnr-btns">
                            <button type="button" class="mnr-btn" data-range="0">วันนี้</button>
                            <button type="button" class="mnr-btn" data-range="7">7 วัน</button>
                            <button type="button" class="mnr-btn" data-range="30">30 วัน</button>
                            <button type="button" class="mnr-btn" data-range="90">90 วัน</button>
                        </div>
                        <span class="sep"></span>
                        <%-- NEW เป็นค่าตั้งต้นเพราะเป็นงานจริงที่ต้องลงมือ SENT ไว้ย้อนดูว่าตู้ไหนส่งไปแล้วกับ batch
                            ไหน --%>
                            <div class="mnr-btns" id="modeBtns">
                                <button type="button" class="mnr-btn" data-mode="NEW">ยังไม่ส่ง <b></b></button>
                                <button type="button" class="mnr-btn" data-mode="SENT">ส่งแล้ว <b></b></button>
                                <button type="button" class="mnr-btn" data-mode="ALL">ทั้งหมด <b></b></button>
                            </div>
                            <span class="sep grow"></span>
                            <%-- วางได้ทีละหลายเลข คั่นด้วย , หรือเว้นวรรค
                                 พอมีคำค้น ระบบจะข้ามช่วงวันที่ให้เอง ไม่งั้นวางเลขมาแล้ว
                                 ไม่เจอเพราะตู้ผ่าน AV นอกช่วงที่เลือกไว้ --%>
                            <input id="q" class="mnr-in" type="search"
                                placeholder="เลขตู้ / Gate-In — วางหลายตู้ได้ คั่นด้วย , หรือเว้นวรรค"
                                style="min-width:330px;flex:1 1 330px" />
                            <button type="button" id="btnQClear" class="mnr-btn" style="display:none">✕ ล้างคำค้น</button>
                    </div>
                    <%-- แถบผลการค้น : ขึ้นเฉพาะตอนค้นหา บอกว่าค้นทุกช่วงเวลาและเลขไหนไม่เจอ --%>
                    <div id="qInfo" style="display:none;padding:0 14px 12px"></div>
                </section>

                <div id="topMsg"></div>

                <section class="mnr-card">
                    <header>
                        <h2>คิวตู้พร้อมออก GATEIN</h2>
                        <span class="hint" id="gnCount">0 ตู้</span>
                        <span style="flex:1"></span>
                        <button type="button" id="btnPreview" class="mnr-btn" disabled>👁 ดูไฟล์ก่อน</button>
                        <button type="button" id="btnBuild" class="mnr-btn primary" disabled>⚡
                            สร้างไฟล์จากที่เลือก</button>
                    </header>
                    <div class="body">
                        <div class="mnr-tw">
                            <table class="mnr-tb" id="gnTb">
                                <thead>
                                    <tr>
                                        <th style="width:34px"><input type="checkbox" id="chkAll"
                                                style="width:22px;height:22px" /></th>
                                        <th>เลขตู้</th>
                                        <th>Gate-In</th>
                                        <th>สายเรือ</th>
                                        <th>ขนาด/ชนิด</th>
                                        <th>เกรด</th>
                                        <th>AV เมื่อ</th>
                                        <th>เลขใบประเมิน</th>
                                        <th>สถานะ</th>
                                        <%-- ช่องสุดท้ายกินพื้นที่ที่เหลือ ไม่ให้คอลัมน์ข้อมูลถูกยืดจนอ่านยาก --%>
                                            <th></th>
                                    </tr>
                                </thead>
                                <tbody></tbody>
                            </table>
                        </div>
                    </div>
                </section>

                <div id="buildOut"></div>

            </div>

            <asp:Literal ID="litFootAssets" runat="server" />
        </form>
    </body>

    </html>