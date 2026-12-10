<%@ Page Language="vb" AutoEventWireup="false" CodeFile="MnR_EdiTest.aspx.vb" Inherits="MnR_EdiTest" %>
    <!DOCTYPE html>
    <html lang="th">

    <head runat="server">
        <meta charset="utf-8" />
    <%-- ไม่มีไอคอน เบราว์เซอร์จะยิงหา /favicon.ico แล้วได้ 404 ทุกครั้งที่เปิดหน้า
         ซึ่งไปปนใน console จนบังข้อผิดพลาดจริงที่ต้องการดู --%>
    <link rel="icon" type="image/svg+xml" href="favicon.svg" />
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
        <meta name="theme-color" content="#0f766e" />
        <title>เจนไฟล์ EDI ทดสอบ | M&amp;R | KRC</title>
        <link href="https://fonts.googleapis.com/css2?family=Noto+Sans+Thai:wght@400;500;600;700;800&display=swap"
            rel="stylesheet" />
        <asp:Literal ID="litHeadAssets" runat="server" />
    </head>

    <body>
        <form id="f" runat="server">
            <div class="mnr-shell">

                <div class="mnr-top">
                    <span class="mnr-logo">🧪</span>
                    <div style="min-width:0">
                        <h1>เจนไฟล์ EDI สำหรับทดสอบ</h1>
                        <div class="sub">ตรวจรูปแบบไฟล์ก่อนส่งของจริง — ไม่กระทบEORในระบบ</div>
                    </div>
                </div>

                <nav class="mnr-nav">
                    <a href="MnR_Entry.aspx">✏️ คีย์ EOR</a>
                    <a href="MnR_List.aspx">📋 EOR ทั้งหมด</a>
                    <a href="MnR_Monitor.aspx">📊 Monitor</a>
                    <a href="MnR_GateIn.aspx">🚪 GATEIN</a>
                    <a data-krc-only href="MnR_EdiTest.aspx" aria-current="page">🧪 เจนไฟล์ทดสอบ</a>
                    <a data-krc-only href="MnR_Config.aspx">⚙️ ตั้งค่า EDI</a>
                </nav>

                <div id="topMsg"></div>

                <%-- ══════════ ขั้นตอนทดลองกับ ONE ══════════ ONE ให้ทดลอง 4 เฟสก่อนเปิดใช้บัญชี EDI จริง เฟสที่ 1
                    ที่ได้รับแจ้งแล้ว: ส่งEOR 3 ใบ เป็น 1 ไฟล์ WESTIM + 1 ไฟล์ WESTIMDT
                    ปุ่มนี้ตั้งค่าให้ตรงเงื่อนไขเฟส 1 ให้เลย กดแล้วได้ 2 ไฟล์ไปแนบอีเมลตอบ ONE --%>
                    <section class="mnr-card" style="border-color:var(--brand)">
                        <header style="background:var(--brand-soft)">
                            <h2>🚀 ทดลองกับ ONE — เฟสที่ 1</h2>
                            <span style="flex:1"></span>
                            <span class="mnr-tag queued">รอส่ง</span>
                        </header>
                        <div class="body">
                            <div class="mnr-msg info">
                                <div>
                                    <div><strong>เงื่อนไขที่ ONE แจ้งมา</strong></div>
                                    <ul>
                                        <li>Depot ID สำหรับ EDI = <code
                                                style="font-family:var(--mono);font-weight:800">THLCHKRCA</code>
                                            (บัญชีใหม่ แยกจากบัญชีโปรแกรมเดิม ไม่มี login id)</li>
                                        <li>ส่งEOR <strong>3 ใบ</strong> เป็น <strong>1 ไฟล์ WESTIM</strong>
                                            และ <strong>1 ไฟล์ WESTIMDT</strong></li>
                                        <li>แนบไฟล์ตอบกลับในอีเมลฉบับเดิมที่คุยกับ ONE</li>
                                    </ul>
                                </div>
                            </div>
                            <div class="mnr-btns">
                                <button type="button" id="btnPhase1" class="mnr-btn primary lg">
                                    ⚡ ตั้งค่าเฟส 1 แล้วสร้างไฟล์
                                </button>
                            </div>
                            <div class="note" style="margin-top:10px;color:var(--text-faint)">
                                ไฟล์ที่ได้ยัง<strong>ไม่ถูกส่งออกไปที่ไหน</strong> — ต้องกดดาวน์โหลดแล้วแนบอีเมลเอง
                            </div>
                        </div>
                    </section>

                    <%-- ══════════ เลือกโหมด ══════════ 2 โหมดนี้ตอบคำถามต่างกัน
                        ข้อมูลสมมติ="รูปแบบไฟล์ถูกต้องตามสเปกหรือยัง" ใช้ตอนตั้งระบบใหม่
                        ใบจริง="ข้อมูลที่คีย์ไว้ออกมาเป็นไฟล์แล้วหน้าตาแบบไหน" ใช้ตรวจก่อนส่ง
                        ทั้งสองโหมดไม่เขียนไฟล์ลงดิสก์และไม่เปลี่ยนสถานะ EOR --%>
                        <section class="mnr-card">
                            <header>
                                <span class="mnr-step">1</span>
                                <h2>เลือกแหล่งข้อมูล</h2>
                            </header>
                            <div class="body">
                                <div class="mnr-seg" id="segMode" style="margin-bottom:16px">
                                    <label><input type="radio" name="mode" value="fake"
                                            checked /><span>ข้อมูลสมมติ</span></label>
                                    <label><input type="radio" name="mode"
                                            value="real" /><span>EOR จริง</span></label>
                                </div>

                                <div class="mnr-grid c3">
                                    <div class="mnr-f">
                                        <label for="op">สายเรือ</label>
                                        <select id="op" class="mnr-sel"></select>
                                    </div>

                                    <%-- ช่องของโหมดข้อมูลสมมติ --%>
                                        <div class="mnr-f fake">
                                            <label for="cnt">จำนวนใบที่จะสร้าง</label>
                                            <input id="cnt" class="mnr-in num" type="text" inputmode="numeric"
                                                value="3" />
                                            <span class="note">สูงสุด 100 ใบ</span>
                                        </div>
                                        <div class="mnr-f fake">
                                            <label for="nln">บรรทัดซ่อมต่อใบ</label>
                                            <input id="nln" class="mnr-in num" type="text" inputmode="numeric"
                                                value="2" />
                                            <span class="note">สูงสุด 20 บรรทัด</span>
                                        </div>
                                        <div class="mnr-f fake span2">
                                            <label for="seedCon">เลขตู้ที่ใช้เป็นตัวอย่าง</label>
                                            <input id="seedCon" class="mnr-in con" type="text" maxlength="11"
                                                value="ONEU3318463" autocapitalize="characters" spellcheck="false" />
                                        </div>

                                        <%-- ══ ช่องของโหมดใบจริง ══
                                             ค้นด้วยเลขตู้ได้ เพราะคนที่มาเจนไฟล์มักถือเลขตู้มา
                                             ไม่ใช่เลขใบประเมิน (เลขใบเป็นของที่ระบบออกให้ทีหลัง)
                                             ตู้ใบหนึ่งอาจมีหลาย EOR ได้ (ใบแก้ไข / เข้าลานหลายครั้ง)
                                             จึงต้องแสดงรายการให้เลือกว่าจะเจนใบไหน --%>
                                        <div class="mnr-f real span2 mnr-hide">
                                            <label for="findCon">ค้นจากเลขตู้</label>
                                            <div class="mnr-conrow" style="gap:10px">
                                                <input id="findCon" class="mnr-in con" type="text" maxlength="11"
                                                    autocapitalize="characters" spellcheck="false"
                                                    placeholder="FFAU6399009" autocomplete="off" />
                                                <button type="button" id="btnFindEor"
                                                    class="mnr-btn primary">🔍 ค้นใบของตู้นี้</button>
                                            </div>
                                            <span class="note">เว้นว่างแล้วกดค้น = ใบที่ค้างส่งทั้งหมดของสายเรือนี้</span>
                                        </div>

                                        <div class="mnr-f real span2 mnr-hide" id="eorPickWrap">
                                            <label>เลือกใบที่จะสร้างไฟล์</label>
                                            <div id="eorPick"></div>
                                        </div>

                                        <div class="mnr-f real span2 mnr-hide">
                                            <label for="nos">เลขที่ EOR</label>
                                            <input id="nos" class="mnr-in" type="text"
                                                style="font-family:var(--mono)" autocomplete="off"
                                                placeholder="คั่นด้วยลูกน้ำ เช่น THLCHKRC500001,THLCHKRC500002" />
                                            <span class="note">เว้นว่าง =
                                                เอาทุกใบที่อนุมัติแล้วและยังค้างส่งของสายเรือนี้ ·
                                                ติ๊กจากรายการด้านบนแล้วช่องนี้จะเติมให้เอง</span>
                                        </div>
                                </div>

                                <%-- บอกว่าไฟล์ไหนใช้ตอนไหน ตามคู่มือ ONE_EDI_GUIDE_v101
                                     คนที่มาเจนไฟล์จะได้ไม่แนบผิดชุดไปให้สายเรือ --%>
                                <div class="mnr-msg info" style="margin-top:14px">
                                    <div>
                                        <div><strong>ไฟล์ที่สร้างได้ และใช้ตอนไหน</strong></div>
                                        <ul style="margin:6px 0 0;padding-left:22px;line-height:1.8">
                                            <li><strong>WESTIM</strong> + <strong>WESTIMDT</strong> —
                                                ส่งใบประเมินใหม่หรือใบแก้ไข (คู่มือข้อ 4.1)
                                                <em>เฟส 1 ของการทดลองใช้แค่สองไฟล์นี้</em></li>
                                            <li><strong>GATEIN</strong> —
                                                แจ้งวันที่ซ่อมเสร็จ (ข้อ 4.4)
                                                และต้องแนบตอนลงทะเบียนบัญชี EDI ด้วย (ข้อ 3)</li>
                                            <li>รูปความเสียหายส่งเป็นอีเมลคนละฉบับ แนบ JPG
                                                หัวเรื่อง <code>รหัสผู้ขาย-เลขใบประเมิน-เลขบรรทัด</code></li>
                                        </ul>
                                    </div>
                                </div>
                                <div class="mnr-btns" style="margin-top:16px">
                                    <button type="button" id="btnGen" class="mnr-btn primary lg">⚡ สร้างไฟล์</button>
                                    <button type="button" id="btnSample" class="mnr-btn ghost">
                                        เทียบกับไฟล์ตัวอย่างของ ONE
                                    </button>
                                </div>
                            </div>
                        </section>

                        <div id="out"></div>

                        <%-- ══════════ ตัวแกะบรรทัด ══════════ วางบรรทัด EDI ลงไปแล้วระบบแยกให้เป็นฟิลด์ตามสเปก
                            ใช้ตรวจไฟล์ที่สายเรือส่งกลับมา หรือสอบว่าไฟล์เราผิดช่องไหน --%>
                            <section class="mnr-card">
                                <header>
                                    <span class="mnr-step">2</span>
                                    <h2>แกะบรรทัด EDI ดูเป็นฟิลด์</h2>
                                    <span style="flex:1"></span>
                                    <select id="decRec" class="mnr-sel" style="width:auto">
                                        <option value="WESTIM">WESTIM</option>
                                        <option value="WESTIMDT">WESTIMDT</option>
                                        <option value="GATEIN">GATEIN</option>
                                    </select>
                                </header>
                                <div class="body">
                                    <div class="mnr-f">
                                        <label for="decIn">วางบรรทัดเดียวลงที่นี่</label>
                                        <textarea id="decIn" class="mnr-ta" spellcheck="false"
                                            style="font-family:var(--mono);font-size:13px;white-space:pre;min-height:120px"
                                            placeholder="วางบรรทัดจากไฟล์ EDI หนึ่งบรรทัด"></textarea>
                                        <span class="note" id="decLen"></span>
                                    </div>
                                    <div class="mnr-btns" style="margin-top:12px">
                                        <button type="button" id="btnDecode" class="mnr-btn primary">🔎 แกะ</button>
                                    </div>
                                    <div id="decOut" style="margin-top:14px"></div>
                                </div>
                            </section>

            </div>

            <asp:Literal ID="litFootAssets" runat="server" />
        </form>
    </body>

    </html>