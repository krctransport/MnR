<%@ Page Language="vb" AutoEventWireup="false" CodeFile="MnR_Monitor.aspx.vb" Inherits="MnR_Monitor" %>
    <!DOCTYPE html>
    <html lang="th">

    <head runat="server">
        <meta charset="utf-8" />
    <%-- ไม่มีไอคอน เบราว์เซอร์จะยิงหา /favicon.ico แล้วได้ 404 ทุกครั้งที่เปิดหน้า
         ซึ่งไปปนใน console จนบังข้อผิดพลาดจริงที่ต้องการดู --%>
    <link rel="icon" type="image/svg+xml" href="favicon.svg" />
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
        <meta name="theme-color" content="#0f766e" />
        <title>Monitor EDI | M&amp;R | KRC</title>
        <link href="https://fonts.googleapis.com/css2?family=Noto+Sans+Thai:wght@400;500;600;700;800&display=swap"
            rel="stylesheet" />
        <asp:Literal ID="litHeadAssets" runat="server" />
    </head>

    <body>
        <form id="f" runat="server">
            <div class="mnr-shell">

                <div class="mnr-top">
                    <span class="mnr-logo">📊</span>
                    <div style="min-width:0">
                        <h1>Monitor การส่ง EDI</h1>
                        <div class="sub">คิวค้างส่ง · ไฟล์ที่สร้าง · ปัญหาที่ต้องแก้</div>
                    </div>
                    <span class="spacer"></span>
                    <button type="button" id="btnReload" class="mnr-btn icon" title="โหลดใหม่">🔄</button>
                </div>

                <nav class="mnr-nav">
                    <a href="MnR_Entry.aspx">✏️ คีย์ EOR</a>
                    <a href="MnR_List.aspx">📋 EOR ทั้งหมด</a>
                    <a href="MnR_Monitor.aspx" aria-current="page">📊 Monitor</a>
                    <a href="MnR_GateIn.aspx">🚪 GATEIN</a>
                    <a href="MnR_Tariff.aspx">฿ ตารางราคา</a>
                    <a data-krc-only href="MnR_EdiTest.aspx">🧪 เจนไฟล์ทดสอบ</a>
                    <a data-krc-only href="MnR_Config.aspx">⚙️ ตั้งค่า EDI</a>
                </nav>

                <%-- ช่วงวันที่ — มีปุ่มสำเร็จรูปเพราะคนเปิดหน้านี้มักดู "วันนี้" กับ "30 วัน" เป็นหลัก --%>
                    <%-- ตัวกรองยุบเหลือแถบเดียว — เดิมกินความสูงไป 3 แถว
                         ทั้งที่เป็นแค่ตัวเลือกช่วงวันที่ ไม่ใช่เนื้อหาหลักของหน้า
                         ป้ายกำกับย้ายมาอยู่หน้าช่องในบรรทัดเดียวกัน --%>
                    <section class="mnr-card mnr-filterbar">
                        <div class="body">
                            <label class="fl" for="from">ตั้งแต่</label>
                            <input id="from" class="mnr-in" type="date" />
                            <label class="fl" for="to">ถึง</label>
                            <input id="to" class="mnr-in" type="date" />
                            <span class="sep"></span>
                            <div class="mnr-btns">
                                <button type="button" class="mnr-btn" data-range="0">วันนี้</button>
                                <button type="button" class="mnr-btn" data-range="7">7 วัน</button>
                                <button type="button" class="mnr-btn" data-range="30">30 วัน</button>
                                <button type="button" class="mnr-btn" data-range="90">90 วัน</button>
                            </div>

                            <%-- เลือกสถานะ — ตารางด้านล่างแสดงตู้ตามสถานะนี้ตัดกับช่วงวันที่
                                 เป็นปุ่มไม่ใช่ dropdown เพราะมีแค่ 4 ตัวเลือกและต้องเห็น
                                 จำนวนของแต่ละสถานะพร้อมกัน ไม่ต้องกดเปิดดู --%>
                            <span class="sep"></span>
                            <div class="mnr-btns" id="stBtns">
                                <button type="button" class="mnr-btn" data-st="PENDING">ค้างส่ง <b></b></button>
                                <button type="button" class="mnr-btn" data-st="SENT">ส่งแล้ว <b></b></button>
                                <button type="button" class="mnr-btn" data-st="DRAFT">ร่าง <b></b></button>
                                <button type="button" class="mnr-btn" data-st="ALL">ทั้งหมด <b></b></button>
                            </div>

                            <%-- เลือกผู้รับเหมา — เห็นเฉพาะคนของ KRC
                                 เป็น dropdown ที่มี checkbox เลือกได้หลายราย
                                 ไม่ใช้ <select multiple> เพราะบนมือถือกดเลือก
                                 หลายตัวพร้อมกันแทบไม่ได้ และมองไม่เห็นว่าเลือกอะไรไว้ --%>
                            <span class="sep grow"></span>
                            <div class="mnr-multi mnr-hide" id="subPick" data-krc-only>
                                <button type="button" class="mnr-btn" id="subBtn"
                                        aria-haspopup="true" aria-expanded="false">
                                    ผู้รับเหมา: <b id="subBtnTx">ทั้งหมด</b> <span class="cv">⌄</span>
                                </button>
                                <div class="pop" id="subPop" role="menu">
                                    <div class="hd">
                                        <button type="button" class="lnk" data-sub-all>เลือกทั้งหมด</button>
                                        <button type="button" class="lnk" data-sub-none>ล้าง</button>
                                    </div>
                                    <div class="list" id="subList"></div>
                                </div>
                            </div>
                        </div>
                    </section>

                    <div id="topMsg"></div>

                    <div class="mnr-kpis" id="kpis"></div>

                    <%-- ══════════ คิวค้างส่ง ══════════ แถวที่สำคัญที่สุดของหน้านี้ — ใบที่อนุมัติแล้วแต่ยังไม่ออก EDI
                        เลือกแล้วกดสร้างไฟล์ได้จากที่นี่เลย ไม่ต้องไปหน้าอื่น --%>
                        <section class="mnr-card">
                            <header>
                                <h2 id="pendTitle">คิวค้างส่ง EDI</h2>
                                <span class="hint" id="pendHint"></span>
                                <span style="flex:1"></span>
                                <%-- ค้นหาด้วยเลขตู้แบบไม่ต้องครบ พิมพ์ 4 ตัวท้ายก็เจอ
                                     ค้นที่เลขใบได้ด้วยเพราะบางคนจำเลขใบแทนเลขตู้ --%>
                                <input id="q" class="mnr-in" type="search"
                                       placeholder="ค้นหาเลขตู้ / เลขใบ"
                                       style="max-width:220px" />
                                <%-- ยืนยันใบร่างหลายใบพร้อมกัน ขึ้นเฉพาะตอนดูสถานะร่าง --%>
                                <button type="button" id="btnConfirm" class="mnr-btn primary mnr-hide" disabled>
                                    ✔ ยืนยันส่ง EDI
                                </button>
                                <%-- อนุมัติให้ซับลงมือซ่อม — เห็นเฉพาะหัวหน้างานของ KRC
                                     คนละเรื่องกับการอนุมัติส่ง EDI --%>
                                <button type="button" id="btnApproveRepair"
                                        class="mnr-btn ok mnr-hide" disabled>
                                    🔨 อนุมัติให้ซ่อม
                                </button>
                                <button type="button" id="btnBuild" class="mnr-btn primary" disabled>
                                    ⚡ สร้างไฟล์จากที่เลือก
                                </button>
                            </header>
                            <div class="body">
                                <div class="mnr-tw">
                                    <table class="mnr-tb" id="pendTb">
                                        <thead>
                                            <tr>
                                                <th style="width:44px"><input type="checkbox" id="chkAll"
                                                        style="width:22px;height:22px" /></th>
                                                <%-- data-sort = ชื่อคอลัมน์ในข้อมูล คลิกหัวเพื่อเรียง
                                                     เรียงฝั่งเบราว์เซอร์ ข้อมูลโหลดมาแล้วจึงสลับได้ทันที
                                                     ไม่ต้องรอ API รอบใหม่ --%>
                                                <th data-sort="EstimateNo">Estimate No.</th>
                                                <th data-sort="ContainerNo">Container</th>
                                                <th data-sort="OperatorCode">Operator</th>
                                                <%-- ผู้รับเหมาเจ้าของใบ — คนของ KRC ที่ดูทุกรายต้องแยกออกว่า
                                                     แถวไหนของใคร ไม่งั้นกรองแล้วก็ยังไม่รู้ว่ากำลังดูของใคร --%>
                                                <th data-sort="SubCode">Sub</th>
                                                <th data-sort="EstimateDate">Estimate Date</th>
                                                <th data-sort="LineCount" class="n">Lines</th>
                                                <th data-sort="AmtTotal" class="n">Amount</th>
                                                <th data-sort="EdiStatus">Status</th>
                                                <%-- อนุมัติซ่อม: ใครอนุมัติ เมื่อไหร่ — ต้องตอบได้เสมอ
                                                     เพราะเป็นการอนุมัติให้ใช้เงิน --%>
                                                <th data-sort="RepairApproved">อนุมัติซ่อม</th>
                                                <th data-sort="EdiMessage">Last Message</th>
                                            </tr>
                                        </thead>
                                        <tbody></tbody>
                                    </table>
                                </div>
                            </div>
                        </section>

                        <div id="buildOut"></div>

                        <%-- ══════════ ไฟล์ที่สร้างไว้ ══════════ --%>
                            <section class="mnr-card">
                                <header>
                                    <h2>ไฟล์ EDI ที่สร้างไว้</h2>
                                    <span style="flex:1"></span>
                                    <span class="hint">คลิกแถวเพื่อดูใบที่อยู่ในไฟล์</span>
                                </header>
                                <div class="body">
                                    <div class="mnr-tw">
                                        <table class="mnr-tb" id="batchTb">
                                            <thead>
                                                <tr>
                                                    <th>Container / Estimate No.</th>
                                                    <th>Files</th>
                                                    <th>File Name</th>
                                                    <th class="n">Lines</th>
                                                    <th class="n">Size</th>
                                                    <th>Status</th>
                                                    <th>Created</th>
                                                    <th>Action</th>
                                                </tr>
                                            </thead>
                                            <tbody></tbody>
                                        </table>
                                    </div>
                                </div>
                            </section>

                            <%-- ══════════ สรุปตามสายเรือ / ตามวัน ══════════
                                 ซ่อนไว้ก่อนตามที่สั่ง — ตอนนี้มีสายเรือเดียวและใบไม่กี่ใบ
                                 กราฟแท่งเดียวจึงไม่ได้บอกอะไรเพิ่มจากการ์ดตัวเลขด้านบน
                                 แต่กินความสูงไปมาก ดัน "ปัญหาและคำเตือนล่าสุด" ตกไปท้ายจอ

                                 ยังอยู่ใน DOM เพราะ JS วาดลงไปอยู่ (paintByOp / paintByStatus /
                                 paintByDay) ถอดออกจริงจะพัง — ถอด mnr-hide ออกเมื่อมีข้อมูล
                                 มากพอจนกราฟเริ่มมีความหมาย --%>
                                <div class="mnr-grid c2 mnr-hide">
                                    <section class="mnr-card">
                                        <header>
                                            <h2>แยกตามสายเรือ</h2>
                                        </header>
                                        <div class="body">
                                            <div id="byOp"></div>
                                        </div>
                                    </section>
                                    <section class="mnr-card">
                                        <header>
                                            <h2>แยกตามสถานะ</h2>
                                        </header>
                                        <div class="body">
                                            <div id="byStatus"></div>
                                        </div>
                                    </section>
                                </div>

                                <section class="mnr-card mnr-hide">
                                    <header>
                                        <h2>ปริมาณรายวัน</h2>
                                    </header>
                                    <div class="body">
                                        <div id="byDay"></div>
                                    </div>
                                </section>

                                <%-- ══════════ ปัญหาล่าสุด ══════════ --%>
                                    <%-- ซ่อนไว้ก่อนตามที่สั่ง — ตรรกะยังทำงานอยู่ (paintErrors ยังวาดลงไป)
                                 ถอด mnr-hide ออกเมื่อต้องการดู log ปัญหาอีกครั้ง --%>
                            <section class="mnr-card mnr-hide">
                                        <header>
                                            <h2>ปัญหาและคำเตือนล่าสุด</h2>
                                            <span style="flex:1"></span>
                                            <span class="hint">จาก Report.dbo.MnR_EdiLog</span>
                                        </header>
                                        <div class="body">
                                            <div class="mnr-tw">
                                                <table class="mnr-tb" id="errTb">
                                                    <thead>
                                                        <tr>
                                                            <th>Time</th>
                                                            <th>Level</th>
                                                            <th>Action</th>
                                                            <th>Estimate No.</th>
                                                            <th>Batch</th>
                                                            <th>Message</th>
                                                            <th>By</th>
                                                        </tr>
                                                    </thead>
                                                    <tbody></tbody>
                                                </table>
                                            </div>
                                        </div>
                                    </section>

            </div>

            <%-- ══════════ รายละเอียด batch ══════════ --%>
                <div class="mnr-sheet" id="batchSheet">
                    <div class="veil"></div>
                    <div class="panel">
                        <header>
                            <h3 id="bsTitle">รายละเอียดไฟล์</h3>
                            <span style="flex:1"></span>
                            <button type="button" class="mnr-btn ghost icon" data-sheet-close="batchSheet"
                                aria-label="ปิด">✕</button>
                        </header>
                        <div class="content" id="bsBody"></div>
                        <footer>
                            <button type="button" class="mnr-btn ghost" data-sheet-close="batchSheet">ปิด</button>
                        </footer>
                    </div>
                </div>

            <asp:Literal ID="litFootAssets" runat="server" />
        </form>
    </body>

    </html>