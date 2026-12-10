<%@ Page Language="vb" AutoEventWireup="false" CodeFile="MnR_List.aspx.vb" Inherits="MnR_List" %>
    <!DOCTYPE html>
    <html lang="th">

    <head runat="server">
        <meta charset="utf-8" />
    <%-- ไม่มีไอคอน เบราว์เซอร์จะยิงหา /favicon.ico แล้วได้ 404 ทุกครั้งที่เปิดหน้า
         ซึ่งไปปนใน console จนบังข้อผิดพลาดจริงที่ต้องการดู --%>
    <link rel="icon" type="image/svg+xml" href="favicon.svg" />
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
        <meta name="theme-color" content="#0f766e" />
        <title>EOR ทั้งหมด | M&amp;R | KRC</title>
        <link href="https://fonts.googleapis.com/css2?family=Noto+Sans+Thai:wght@400;500;600;700;800&display=swap"
            rel="stylesheet" />
        <asp:Literal ID="litHeadAssets" runat="server" />
    </head>

    <body>
        <form id="f" runat="server">
            <div class="mnr-shell">

                <div class="mnr-top">
                    <span class="mnr-logo">📋</span>
                    <div style="min-width:0">
                        <h1>EOR ทั้งหมด</h1>
                        <div class="sub">ค้นด้วยเลขใบ เลขตู้ หรือเลข Gate-In</div>
                    </div>
                    <span class="spacer"></span>
                    <a href="MnR_Entry.aspx" class="mnr-btn primary" style="text-decoration:none">➕ คีย์ใบใหม่</a>
                </div>

                <nav class="mnr-nav">
                    <a href="MnR_Entry.aspx">✏️ คีย์ EOR</a>
                    <a href="MnR_List.aspx" aria-current="page">📋 EOR ทั้งหมด</a>
                    <a href="MnR_Monitor.aspx">📊 Monitor</a>
                    <a href="MnR_GateIn.aspx">🚪 GATEIN</a>
                    <a href="MnR_Tariff.aspx">฿ ตารางราคา</a>
        <a data-krc-only href="MnR_EdiTest.aspx">🧪 เจนไฟล์ทดสอบ</a>
                    <a data-krc-only href="MnR_Config.aspx">⚙️ ตั้งค่า EDI</a>
                </nav>

                <section class="mnr-card">
                    <div class="body">
                        <div class="mnr-grid c4">
                            <div class="mnr-f span2">
                                <label for="q">คำค้น</label>
                                <input id="q" class="mnr-in" type="search" autocomplete="off"
                                    placeholder="เลขใบ / เลขตู้ / เลข Gate-In" />
                            </div>
                            <div class="mnr-f">
                                <label for="st">สถานะ EDI</label>
                                <select id="st" class="mnr-sel">
                                    <option value="">ทุกสถานะ</option>
                                        <%-- ใบร่างคือใบที่คีย์ค้างไว้ ยังกรอกไม่ครบ
                                             ต้องหาเจอง่ายที่สุด เพราะเป็นงานที่ยังไม่จบ --%>
                                        <option value="DRAFT">ร่าง (ยังคีย์ไม่เสร็จ)</option>
                                    <option value="NEW">ยังไม่ส่ง</option>
                                    <option value="QUEUED">รอส่ง</option>
                                    <option value="SENT">ส่งแล้ว</option>
                                    <option value="ACK">ตอบรับแล้ว</option>
                                    <option value="REJECT">ถูกตีกลับ</option>
                                    <option value="HOLD">พักไว้</option>
                                </select>
                            </div>
                            <div class="mnr-f">
                                <label for="op">สายเรือ</label>
                                <select id="op" class="mnr-sel">
                                    <option value="">ทุกสายเรือ</option>
                                </select>
                            </div>
                            <div class="mnr-f">
                                <label for="from">ตั้งแต่วันที่</label>
                                <input id="from" class="mnr-in" type="date" />
                            </div>
                            <div class="mnr-f">
                                <label for="to">ถึงวันที่</label>
                                <input id="to" class="mnr-in" type="date" />
                            </div>
                            <div class="mnr-f span2">
                                <label>&nbsp;</label>
                                <div class="mnr-btns">
                                    <button type="button" id="btnSearch" class="mnr-btn primary">🔍 ค้นหา</button>
                                    <button type="button" id="btnClear" class="mnr-btn ghost">ล้างเงื่อนไข</button>
                                </div>
                            </div>
                        </div>
                    </div>
                </section>

                <div id="topMsg"></div>

                <section class="mnr-card">
                    <header>
                        <h2>ผลการค้นหา</h2>
                        <span style="flex:1"></span>
                        <span class="hint" id="cnt"></span>
                    </header>
                    <div class="body">
                        <%-- คลิกหัวคอลัมน์เพื่อเรียงลำดับ ลูกศรขึ้น/ลง เหมือนหน้ารายงานอื่นในระบบ --%>
                            <div class="mnr-tw">
                                <table class="mnr-tb" id="tb">
                                    <thead>
                                        <tr>
                                            <th data-sort="EstimateNo">Estimate No.</th>
                                            <th data-sort="RevisionNo">Rev</th>
                                            <th data-sort="ContainerNo">Container</th>
                                            <th data-sort="OperatorCode">Operator</th>
                                            <th data-sort="GateInNo">Gate-In</th>
                                            <th data-sort="EstimateDate">Estimate Date</th>
                                            <th data-sort="IsoSizeType">ISO</th>
                                            <th data-sort="LineCount">Lines</th>
                                            <th data-sort="AmtTotal">Amount</th>
                                            <th data-sort="IsApproved">Approved</th>
                                            <th data-sort="EdiStatus">EDI Status</th>
                                            <th data-sort="CreateUser">Created By</th>
                                        </tr>
                                    </thead>
                                    <tbody></tbody>
                                </table>
                            </div>
                    </div>
                </section>

            </div>

            <asp:Literal ID="litFootAssets" runat="server" />
        </form>
    </body>

    </html>