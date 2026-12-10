<%@ Page Language="vb" AutoEventWireup="false" CodeFile="MnR_Entry.aspx.vb" Inherits="MnR_Entry" %>
<!DOCTYPE html>
<html lang="th">
<head runat="server">
    <meta charset="utf-8" />
    <%-- ไม่มีไอคอน เบราว์เซอร์จะยิงหา /favicon.ico แล้วได้ 404 ทุกครั้งที่เปิดหน้า
         ซึ่งไปปนใน console จนบังข้อผิดพลาดจริงที่ต้องการดู --%>
    <link rel="icon" type="image/svg+xml" href="favicon.svg" />
    <%-- maximum-scale ไม่ล็อกไว้ เพราะคนสายตาไม่ดีต้องซูมได้ --%>
    <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
    <meta name="theme-color" content="#0f766e" />
    <title>คีย์ EOR | M&amp;R | KRC</title>
    <link href="https://fonts.googleapis.com/css2?family=Noto+Sans+Thai:wght@400;500;600;700;800&display=swap" rel="stylesheet" />
    <script src="https://cdn.jsdelivr.net/npm/sweetalert2@11"></script>
    <asp:Literal ID="litHeadAssets" runat="server" />
</head>
<body>
<form id="f" runat="server">
<div class="mnr-shell">

    <div class="mnr-top">
        <span class="mnr-logo">M&amp;R</span>
        <div style="min-width:0">
            <%-- ซ่อนชื่อหน้า — เมนูด้านล่างบอกอยู่แล้วว่าอยู่หน้าไหน
                 บรรทัดนี้กินความสูงหัวจอไปเปล่า ๆ บนมือถือ --%>
            <h1 class="mnr-hide">คีย์ EOR</h1>
        </div>
        <span class="spacer"></span>
        <span id="estNoTag" class="mnr-tag hold">ใบใหม่</span>
    </div>

    <nav class="mnr-nav">
        <a href="MnR_Entry.aspx" aria-current="page">✏️ คีย์ EOR</a>
        <a href="MnR_List.aspx">📋 EOR ทั้งหมด</a>
        <a href="MnR_Monitor.aspx">📊 Monitor</a>
        <a href="MnR_GateIn.aspx">🚪 GATEIN</a>
        <a href="MnR_Tariff.aspx">฿ ตารางราคา</a>
        <a data-krc-only href="MnR_EdiTest.aspx">🧪 เจนไฟล์ทดสอบ</a>
        <a data-krc-only href="MnR_Config.aspx">⚙️ ตั้งค่า EDI</a>
    </nav>

    <div id="topMsg"></div>

    <%-- ══════════ 1 · ตู้ ══════════
         ไม่มีข้อความสถานะในหัวการ์ด — ผลลัพธ์เห็นได้จากตารางด้านล่างอยู่แล้ว
         และช่องกรอกเองก็บอกสถานะด้วยสีขอบ ไม่ต้องมีบรรทัดข้อความซ้ำอีก --%>
    <section class="mnr-card">
        <header>
            <span class="mnr-step">1</span>
            <h2>Container No.</h2>
        </header>
        <div class="body">
            <%-- เลขตู้กับปุ่มค้นอยู่แถวเดียวกันบนจอกว้าง ลดความสูงของการ์ดลงครึ่งหนึ่ง
                 จอแคบค่อยตกลงมาเป็นสองแถว --%>
            <div class="mnr-conrow">
                <input id="con" class="mnr-in con" type="text" inputmode="latin" autocomplete="off"
                       autocapitalize="characters" spellcheck="false" maxlength="11" placeholder="ABCU1234567" />
                <button type="button" id="btnFind" class="mnr-btn primary lg">🔍 ค้นหาตู้</button>
                <button type="button" id="btnClear" class="mnr-btn ghost lg">ล้างฟอร์ม</button>

                <%-- ══ กล้องถ่ายรูปตู้ ══
                     ปุ่มเดียวจบ ไม่แยกหน้าตู้/ป้าย CSC เพราะคนถ่ายรู้อยู่แล้วว่าต้องถ่ายอะไร
                     การบังคับให้เลือกก่อนว่าจะถ่ายรูปไหน เพิ่มขั้นตอนโดยไม่ได้อะไรเลย
                     ถ่ายได้ไม่จำกัดจำนวน จะกี่มุมก็แล้วแต่หน้างาน
                     อยู่มุมขวาสุดของแถว แยกจากปุ่มค้นหาด้วย margin-left:auto --%>
                <button type="button" data-shot data-kind="BOX" class="mnr-shotone mnr-hide"
                        id="shotBar" title="ถ่ายรูปตู้ หรือเลือกจากคลังภาพ">
                    <svg class="ic" viewBox="0 0 24 24" width="22" height="22" aria-hidden="true">
                        <path fill="currentColor" d="M9.4 4a1 1 0 0 0-.83.45L7.7 5.8a1 1 0 0 1-.83.45H5A2.5 2.5 0 0 0 2.5 8.75v8.1A2.5 2.5 0 0 0 5 19.35h14a2.5 2.5 0 0 0 2.5-2.5v-8.1A2.5 2.5 0 0 0 19 6.25h-1.87a1 1 0 0 1-.83-.45l-.87-1.35A1 1 0 0 0 14.6 4z" />
                        <circle cx="12" cy="12.6" r="3.6" fill="#fff" opacity=".92" />
                        <circle cx="12" cy="12.6" r="2.1" fill="currentColor" />
                    </svg>
                    <span class="tx">รูปตู้</span>
                    <span class="cnt" id="photoHint">0</span>
                </button>
            </div>
            <%-- ขึ้นเฉพาะตอนที่มีอะไรต้องเตือน ถูกต้องแล้วไม่ต้องบอก --%>
            <span class="note warn mnr-hide" id="conNote"></span>

<div id="findResult" style="margin-top:14px"></div>
        </div>
    </section>

    <%-- ══════════ 2 · EOR Info. ══════════
         ช่องครบทุกช่องตามหน้าจอของ ONE โดยไม่ซ่อนอะไรไว้ใต้ปุ่มอีก
         การซ่อนช่องช่วยให้จอดูโล่งก็จริง แต่คนคีย์ต้องจำว่าอะไรอยู่หลังปุ่มไหน
         ซึ่งแพงกว่าพื้นที่จอที่ประหยัดได้ โดยเฉพาะคนที่คีย์วันละหลายสิบใบ

         แทนที่จะซ่อน ใช้วิธีแบ่งเป็น 4 กลุ่มตามความหมาย คั่นด้วยหัวข้อเส้นบาง ๆ
         ตาจึงกวาดหาช่องที่ต้องการได้เร็วกว่ากองรวมกันเป็นพรืด
         ──────────────────────────────────────────────────────────────────
           EOR              เลขที่ · งวด · วันที่
           Container Info.  สเปกของตู้ใบนี้
           Gate In          การรับตู้ · เรือ · สัญญาเช่า
           Tariff           ค่าแรง · ภาษี · DPP · หมายเหตุ
         ────────────────────────────────────────────────────────────────── --%>
    <%-- หุบไว้ก่อน คลิกหัวการ์ดเพื่อกาง
         ข้อมูลหัวใบส่วนใหญ่ระบบเติมให้เองจากตอนค้นตู้ คนคีย์จึงไม่ได้แตะทุกครั้ง
         การกางค้างไว้ดันรายการซ่อม (ซึ่งเป็นงานจริง) ตกไปอยู่ท้ายจอ
         ต้องเลื่อนผ่านทุกรอบ จึงหุบไว้แล้วค่อยกางเมื่อต้องแก้ --%>
    <section class="mnr-card mnr-hide collapsible" id="cardHead">
        <header id="headToggle" role="button" tabindex="0" aria-expanded="false" aria-controls="headBody">
            <span class="mnr-step">2</span>
            <h2>EOR Info.</h2>
            <span style="flex:1"></span>
            <span class="hint" id="headSum"></span>
            <span class="mnr-caret" aria-hidden="true">⌄</span>
        </header>
        <div class="body" id="headBody">

            <%-- ───────── EOR ───────── --%>
            <div class="mnr-gh"><span>EOR</span></div>
            <div class="mnr-grid c4">
                <div class="mnr-f">
                    <label for="estNo">Estimate</label>
                    <input id="estNo" class="mnr-in code" type="text" disabled
                           style="font-weight:800" placeholder="ออกให้ตอนบันทึก" />
                </div>
                <%-- ซ่อนไว้ก่อน — element ยังอยู่ใน DOM เพราะ collect()/loadEstimate()
                     อ่านและบันทึกค่า RevisionNo ได้ตามปกติ และฝั่ง EDI ยังต้องใช้
                     ถอด mnr-hide ออกเมื่อต้องการให้คนคีย์แก้เลขงวดเองอีกครั้ง --%>
                <div class="mnr-f mnr-hide">
                    <label for="rev">Revision</label>
                    <input id="rev" class="mnr-in num" type="text" maxlength="1" value="0" />
                </div>
                <%-- ซ่อนไว้ก่อนตามที่สั่ง — element ยังอยู่ใน DOM เพื่อให้ collect()/loadEstimate()
                     อ่านและบันทึกค่าได้ตามปกติ ถอด mnr-hide ออกเมื่อต้องการใช้งานอีกครั้ง --%>
                <div class="mnr-f mnr-hide">
                    <label for="op">Tariff <span class="req">*</span></label>
                    <select id="op" class="mnr-sel"></select>
                </div>
                <div class="mnr-f">
                    <label for="cat">Category <span class="req">*</span></label>
                    <select id="cat" class="mnr-sel">
                        <option value="RG-Box">RG-Box</option>
                        <option value="RF-Box">RF-Box</option>
                        <option value="TK-Box">TK-Box</option>
                        <option value="OT-Box">OT-Box</option>
                        <option value="FR-Box">FR-Box</option>
                    </select>
                </div>
                <div class="mnr-f">
                    <label for="estDate">Estimate Date <span class="req">*</span></label>
                    <input id="estDate" class="mnr-in" type="date" />
                </div>
                <div class="mnr-f">
                    <label for="lastEstDate">Latest Estimate Date</label>
                    <input id="lastEstDate" class="mnr-in" type="date" />
                </div>
                <div class="mnr-f">
                    <label for="compDate">Completion Date</label>
                    <input id="compDate" class="mnr-in" type="date" />
                </div>
                <div class="mnr-f">
                    <label for="origAmt">Original Amount</label>
                    <input id="origAmt" class="mnr-in num" type="text" inputmode="decimal" value="0" />
                </div>
            </div>

            <%-- ───────── Container Info. ───────── --%>
            <div class="mnr-gh"><span>Container Info.</span></div>
            <div class="mnr-grid c4">
                <div class="mnr-f">
                    <label for="iso">ISO Size Type <span class="req">*</span></label>
                    <input id="iso" class="mnr-in code" type="text" maxlength="4"
                           style="text-transform:uppercase" placeholder="45G1" autocomplete="off" />
                </div>
                <div class="mnr-f">
                    <label>ประเภทตู้</label>
                    <div class="mnr-seg" id="segEquip">
                        <label><input type="radio" name="equip" value="RG" checked /><span>RG</span></label>
                        <label><input type="radio" name="equip" value="RF" /><span>RF</span></label>
                        <label><input type="radio" name="equip" value="RT" /><span>RT</span></label>
                    </div>
                </div>
                <div class="mnr-f">
                    <label for="built">Built <span class="req">*</span></label>
                    <input id="built" class="mnr-in" type="text" maxlength="5"
                           placeholder="07/24" inputmode="numeric" autocomplete="off" />
                </div>
                <div class="mnr-f">
                    <label for="grading">Grading</label>
                    <input id="grading" class="mnr-in" type="text" maxlength="10"
                           style="text-transform:uppercase" autocomplete="off" />
                </div>
                <div class="mnr-f">
                    <label for="csc">CSC <span class="req">*</span></label>
                    <input id="csc" class="mnr-in" type="text" maxlength="5"
                           style="text-transform:uppercase" placeholder="ACEP" autocomplete="off" />
                </div>
                <%-- ซ่อนไว้ก่อน — ยังอยู่ใน DOM เพราะ collect()/loadEstimate()
                     อ่านและบันทึกค่าได้ตามปกติ ถอด mnr-hide ออกเมื่อต้องใช้อีกครั้ง --%>
                <div class="mnr-f mnr-hide">
                    <label for="cscNo">CSC No.</label>
                    <input id="cscNo" class="mnr-in" type="text" maxlength="20" autocomplete="off" />
                </div>
                <div class="mnr-f">
                    <label for="mgw">MGW</label>
                    <input id="mgw" class="mnr-in num" type="text" inputmode="decimal" value="0" />
                </div>
                <div class="mnr-f">
                    <label for="matCode">Material</label>
                    <select id="matCode" class="mnr-sel">
                        <option value="">—</option>
                        <option value="SK">SK — Steel</option>
                        <option value="AL">AL — Aluminium</option>
                        <option value="GR">GR — GRP</option>
                        <option value="SS">SS — Stainless</option>
                    </select>
                </div>
                <div class="mnr-f">
                    <label for="maker">Machinery Maker</label>
                    <input id="maker" class="mnr-in" type="text" maxlength="40" autocomplete="off" />
                </div>
                <div class="mnr-f">
                    <label for="model">Model</label>
                    <input id="model" class="mnr-in" type="text" maxlength="40" autocomplete="off" />
                </div>
            </div>

            <%-- ───────── Gate In ───────── --%>
            <div class="mnr-gh"><span>Gate In</span></div>
            <div class="mnr-grid c4">
                <div class="mnr-f">
                    <label for="gin">Gate In No.</label>
                    <input id="gin" class="mnr-in" type="text" autocomplete="off" />
                </div>
                <div class="mnr-f">
                    <label for="ginType">Gate In <span class="req">*</span></label>
                    <%-- เติมให้เองตอนค้นตู้ จาก ReservationH.RepoContainer ของใบจองที่ผูกกับ
                         Gate-In ใบนี้ (Y = ตู้เปล่ารับกลับเข้าลาน จึงเป็น Empty Position) --%>
                    <select id="ginType" class="mnr-sel">
                        <option value="Consignee Return">Consignee Return</option>
                        <option value="Empty Position">Empty Position</option>
                    </select>
                </div>
                <div class="mnr-f">
                    <label for="ginDate">Date In. <span class="req">*</span></label>
                    <input id="ginDate" class="mnr-in" type="date" />
                </div>
                <%-- ซ่อนไว้ก่อนตามที่สั่ง — element ยังอยู่ใน DOM เพื่อให้ collect()/loadEstimate()
                     อ่านและบันทึกค่าได้ตามปกติ ถอด mnr-hide ออกเมื่อต้องการใช้งานอีกครั้ง --%>
                <div class="mnr-f mnr-hide">
                    <label for="carrier">Carrier</label>
                    <input id="carrier" class="mnr-in" type="text" maxlength="35" autocomplete="off" />
                </div>
                <%-- ซ่อนไว้ก่อนตามที่สั่ง — element ยังอยู่ใน DOM เพื่อให้ collect()/loadEstimate()
                     อ่านและบันทึกค่าได้ตามปกติ ถอด mnr-hide ออกเมื่อต้องการใช้งานอีกครั้ง --%>
                <div class="mnr-f mnr-hide">
                    <label for="vessel">Vessel</label>
                    <input id="vessel" class="mnr-in" type="text" maxlength="35" autocomplete="off" />
                </div>
                <%-- ซ่อนไว้ก่อนตามที่สั่ง — element ยังอยู่ใน DOM เพื่อให้ collect()/loadEstimate()
                     อ่านและบันทึกค่าได้ตามปกติ ถอด mnr-hide ออกเมื่อต้องการใช้งานอีกครั้ง --%>
                <div class="mnr-f mnr-hide">
                    <label for="voy">Voyage</label>
                    <input id="voy" class="mnr-in" type="text" maxlength="10" autocomplete="off" />
                </div>
                <div class="mnr-f">
                    <label for="onHireAt">On Hire at</label>
                    <input id="onHireAt" class="mnr-in" type="text" maxlength="35" autocomplete="off" />
                </div>
                <div class="mnr-f">
                    <label for="onHireDate">On Hire Date</label>
                    <input id="onHireDate" class="mnr-in" type="date" />
                </div>
                <div class="mnr-f">
                    <label for="offHireAt">Off Hire at</label>
                    <input id="offHireAt" class="mnr-in" type="text" maxlength="35" autocomplete="off" />
                </div>
                <div class="mnr-f">
                    <label for="offHireDate">Off Hire Date</label>
                    <input id="offHireDate" class="mnr-in" type="date" />
                </div>
            </div>

            <%-- ───────── Tariff ───────── --%>
            <div class="mnr-gh"><span>Tariff</span></div>
            <div class="mnr-grid c4">
                <div class="mnr-f">
                    <label for="rate">Rate</label>
                    <input id="rate" class="mnr-in num" type="text" inputmode="decimal" />
                </div>
                <div class="mnr-f">
                    <label for="curr">Currency</label>
                    <input id="curr" class="mnr-in" type="text" maxlength="3"
                           style="text-transform:uppercase" value="THB" />
                </div>
                <div class="mnr-f">
                    <label for="ltax">Labour Tax %</label>
                    <input id="ltax" class="mnr-in num" type="text" inputmode="decimal" value="7" />
                </div>
                <div class="mnr-f">
                    <label for="mtax">Material Tax %</label>
                    <input id="mtax" class="mnr-in num" type="text" inputmode="decimal" value="0" />
                </div>
                <%-- ซ่อนไว้ก่อนตามที่สั่ง — element ยังอยู่ใน DOM เพื่อให้ collect()/loadEstimate()
                     อ่านและบันทึกค่าได้ตามปกติ ถอด mnr-hide ออกเมื่อต้องการใช้งานอีกครั้ง --%>
                <div class="mnr-f mnr-hide">
                    <label for="dpp">DPP</label>
                    <input id="dpp" class="mnr-in num" type="text" inputmode="decimal" value="0" />
                </div>
                <%-- ซ่อนไว้ก่อนตามที่สั่ง — element ยังอยู่ใน DOM เพื่อให้ collect()/loadEstimate()
                     อ่านและบันทึกค่าได้ตามปกติ ถอด mnr-hide ออกเมื่อต้องการใช้งานอีกครั้ง --%>
                <div class="mnr-f mnr-hide">
                    <label for="dppCurr">DPP Currency</label>
                    <input id="dppCurr" class="mnr-in" type="text" maxlength="3"
                           style="text-transform:uppercase" />
                </div>
                <div class="mnr-f span2">
                    <label for="note">Note</label>
                    <input id="note" class="mnr-in" type="text" maxlength="210"
                           placeholder="ภาษาอังกฤษเท่านั้น (EDI เป็น ASCII)" />
                </div>
                <div class="mnr-f span2">
                    <label for="remark">หมายเหตุภายใน</label>
                    <input id="remark" class="mnr-in" type="text"
                           placeholder="พิมพ์ไทยได้ ไม่ส่งออก EDI" />
                </div>
            </div>
        </div>
    </section>
    <section class="mnr-card mnr-hide" id="cardLines">
        <header>
            <span class="mnr-step">3</span>
            <h2>รายการซ่อม</h2>

            <%-- ข้อมูลตัวตู้จากระบบลาน (Containers / GateInH) อ่านอย่างเดียว
                 วางไว้บรรทัดเดียวกับหัวการ์ด เพราะเป็นบริบทที่ต้องเห็นตลอดเวลา
                 ที่กำลังคีย์รายการซ่อม ไม่ใช่ข้อมูลที่ต้องเลื่อนขึ้นไปดู

                 จอกว้าง = บรรทัดเดียวคั่นด้วย |
                 จอแคบ  = ตกลงมาเป็นบรรทัดของตัวเองใต้ชื่อการ์ด
                 ขึ้นเฉพาะตอนมีค่า ตู้ที่ไม่มีหมายเหตุจะไม่เห็นแถบนี้เลย --%>
            <div class="mnr-conbox mnr-hide" id="conMeta">
                <%-- ปุ่มหุบ/กาง ขึ้นเฉพาะจอแคบ (CSS ซ่อนบนจอกว้าง)
                     ตอนหุบจะสรุปค่าสำคัญไว้บนปุ่ม คนจึงยังเห็นสถานะตู้
                     โดยไม่ต้องกางทุกครั้ง --%>
                <button type="button" class="cm-toggle" id="conToggle"
                        aria-expanded="false" aria-controls="conMetaBody">
                    <span class="cv" aria-hidden="true">⌄</span>
                    <span class="t">ข้อมูลตู้</span>
                    <span class="sum" id="conSum"></span>
                </button>

                <div class="mnr-conmeta" id="conMetaBody">
                    <span class="cm-it mnr-hide" id="conStatWrap">
                        <span class="k">Container Status:</span>
                        <span class="v" id="conStat"></span>
                    </span>
                    <span class="cm-it mnr-hide" id="conCustWrap">
                        <span class="k">Customer:</span>
                        <span class="v" id="conCust"></span>
                    </span>
                    <span class="cm-it mnr-hide" id="conRemarkWrap">
                        <span class="k">Remark:</span>
                        <span class="v" id="conRemark"></span>
                    </span>
                </div>
            </div>

            <span style="flex:1"></span>
            <%-- เรียงลำดับตามกฎของคู่มือก่อนบันทึก
                 ไม่เรียงให้อัตโนมัติตอนบันทึก เพราะเลขบรรทัดเปลี่ยน
                 คนที่เขียนเลขไว้บนใบงานกระดาษจะไล่ไม่ตรง ต้องให้เขาสั่งเอง --%>
            <button type="button" id="btnSortLines" class="mnr-btn mnr-hide"
                    title="เรียงลำดับรายการตามกฎการลด 10% ของคู่มือ">
                <svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"
                     fill="none" stroke="currentColor" stroke-width="2"
                     stroke-linecap="round" stroke-linejoin="round">
                    <path d="M3 6h12M3 12h8M3 18h5" />
                    <path d="M18 9l3-3 3 3" transform="translate(-3,0)" />
                    <path d="M18 6v12" transform="translate(-3,0)" />
                </svg>
                <span>เรียงลำดับ</span>
            </button>
            <span class="hint" id="lineCount">ยังไม่มีรายการ</span>
        </header>
        <div class="body">
            <%-- จอกว้าง: คีย์ทั้งแถวในตารางเดียว แบบเดียวกับหน้าจอ SeaOnline ของ ONE --%>
            <div class="mnr-lines-grid">
                <div class="mnr-lg-wrap">
                    <table class="mnr-lg" id="lnTb">
                        <thead><tr>
                            <th class="rn">#</th>
                            <th class="w-loc">Location <span class="req">*</span></th>
                            <th class="w-sel">Part <span class="req">*</span></th>
                            <th class="w-cmp">Component <span class="req">*</span></th>
                            <th class="w-sm">Damage <span class="req">*</span></th>
                            <th class="w-sm">Repair <span class="req">*</span></th>
                            <th class="w-sm">Type <span class="req">*</span></th>
                            <th class="w-sm">Account <span class="req">*</span></th>
                            <th class="w-xs">Repeat</th>
                            <th class="w-xs">Length</th>
                            <th class="w-xs">Width</th>
                            <th class="w-xs">Hour <span class="req">*</span></th>
                            <th class="w-xs">Labour</th>
                            <th class="w-xs">Material <span class="req">*</span></th>
                            <th class="w-act">Picture</th>
                            <%-- คอลัมน์ปุ่ม "เสร็จ" ของโหมดคีย์ทีละแถวบนมือถือ
                                 จอกว้างซ่อนไว้ด้วย CSS เพราะไม่ได้ใช้ --%>
                            <th class="rowdone"></th>
                        </tr></thead>
                        <tbody></tbody>
                    </table>
                </div>
            </div>

            <%-- จอแคบ: การ์ด + แผ่นเลื่อน เพราะ 15 คอลัมน์คีย์ด้วยนิ้วไม่ไหว --%>
            <div class="mnr-lines-card" id="lines"></div>

            <button type="button" id="btnAddLine" class="mnr-btn primary lg block" style="margin-top:12px">
                ➕ เพิ่มรายการซ่อม
            </button>
        </div>
    </section>

    <%-- ══════════ 6 · สรุปยอด ══════════ --%>
    <section class="mnr-card mnr-hide" id="cardSum">
        <header>
            <span class="mnr-step">4</span>
            <h2>สรุปยอด</h2>
        </header>
        <div class="body">
            <div class="mnr-tw">
                <table class="mnr-tb" id="sumTb" style="min-width:560px">
                    <thead><tr>
                        <th>Company</th><th>Damage</th><th>Wear Tear</th><th>Improper</th>
                        <th>Cleaning</th><th>Labour</th><th>Material</th><th>Tax</th><th>Total</th>
                    </tr></thead>
                    <tbody></tbody>
                </table>
            <%-- ขึ้นเฉพาะตอนมีแถวที่ยังไม่ได้ใส่ค่าของ ปกติไม่แสดง --%>
            <div id="matWarn" class="mnr-hide"></div>
            </div>
        </div>
    </section>

    <%-- ผลตรวจกฎการคีย์ตามคู่มือ ONE MNR Tariff — อัปเดตสดทุกครั้งที่ยอดเปลี่ยน
         อยู่เหนือปุ่มบันทึก เพราะต้องเห็นก่อนตัดสินใจกด --%>
    <div id="ruleMsg"></div>

    <div id="valMsg"></div>

    <%-- ══════════ สรุปยอด + ปุ่มบันทึก ══════════
         อยู่ท้ายหน้าในกระแสเนื้อหา ไม่ลอยทับ — เดิมเป็นแถบลอยค้างเหนือทุกอย่าง
         ซึ่งบนมือถือจะทับพื้นที่ที่นิ้วกำลังแตะตอนเลื่อนคีย์รายการซ่อม
         กดพลาดทีคือบันทึกใบที่ยังคีย์ไม่เสร็จ --%>
<div class="mnr-foot mnr-hide" id="foot">
    <div class="row">
        <div class="tot">
            <div class="lbl">ยอดรวมทั้งใบ</div>
            <div class="val" id="totVal">0.00</div>
            <div class="brk" id="totBrk">ค่าแรง 0.00 · ค่าของ 0.00 · ภาษี 0.00</div>
        </div>
        <%-- ──────────────────────────────────────────────────────────────
             ปุ่มสามตัวใช้ไอคอนลายเส้นชุดเดียวกับปุ่มกล้อง
             อีโมจิแผ่นดิสก์ถูกถอดออก — รูปแผ่นฟลอปปีไม่สื่อกับคนที่ไม่เคยเห็น
             ของจริง และหน้าตาเพี้ยนไปตามระบบปฏิบัติการ
             ใช้คำอังกฤษสั้น ๆ เพราะปุ่มแคบ และเป็นคำที่คนคีย์คุ้นจาก SeaOnline
             ────────────────────────────────────────────────────────────── --%>
        <button type="button" id="btnReset" class="mnr-btn ghost lg"
                title="ล้างข้อมูลทั้งหมดแล้วเริ่มคีย์ใบใหม่">
            <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true"
                 fill="none" stroke="currentColor" stroke-width="2"
                 stroke-linecap="round" stroke-linejoin="round">
                <path d="M3 12a9 9 0 1 0 2.6-6.4" />
                <path d="M3 4v5h5" />
            </svg>
            <span>Clear</span>
        </button>

        <%-- บันทึกร่าง: เก็บงานไว้โดยไม่ต้องกรอกครบ
             คนสำรวจตู้คีย์เท่าที่เห็นหน้างาน แล้วกลับมาเติมรายละเอียดทีหลัง
             ใบร่างไม่เข้าคิวส่ง EDI จนกว่าจะกด Save แล้วข้อมูลครบ --%>
        <button type="button" id="btnDraft" class="mnr-btn ghost lg"
                title="เก็บไว้ก่อนโดยไม่ต้องกรอกครบ — ยังไม่ส่ง EDI">
            <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true"
                 fill="none" stroke="currentColor" stroke-width="2"
                 stroke-linecap="round" stroke-linejoin="round">
                <path d="M14 3H6.5A1.5 1.5 0 0 0 5 4.5v15A1.5 1.5 0 0 0 6.5 21h11a1.5 1.5 0 0 0 1.5-1.5V8z" />
                <path d="M14 3v5h5" />
                <path d="M9 13h5M9 17h3" />
            </svg>
            <span>Draft</span>
        </button>

        <%-- พิมพ์ใบ EOR เป็นสลิป — เปิดพรีวิวก่อนเสมอ ไม่ยิงเข้าเครื่องพิมพ์ทันที
             เพราะกระดาษความร้อนพิมพ์ผิดแล้วเรียกคืนไม่ได้ ต้องเห็นก่อนว่าจะได้อะไร
             พิมพ์ได้ตั้งแต่ยังไม่บันทึก เพื่อให้ช่างถือใบไปเทียบกับตู้หน้างาน --%>
        <button type="button" id="btnPrint" class="mnr-btn ghost lg"
                title="พิมพ์ใบ EOR แบบสลิป — เลือกเครื่องพิมพ์ระบบหรือบลูทูธ">
            <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true"
                 fill="none" stroke="currentColor" stroke-width="2"
                 stroke-linecap="round" stroke-linejoin="round">
                <path d="M6 9V2h12v7" />
                <path d="M6 18H4a2 2 0 0 1-2-2v-5a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2h-2" />
                <path d="M6 14h12v8H6z" />
            </svg>
            <span>Print</span>
        </button>

        <button type="button" id="btnSave" class="mnr-btn primary lg"
                title="บันทึกและเข้าคิวส่ง EDI">
            <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true"
                 fill="none" stroke="currentColor" stroke-width="2.2"
                 stroke-linecap="round" stroke-linejoin="round">
                <path d="M20 6.5 9.6 17 4 11.4" />
            </svg>
            <span>Save</span>
        </button>
        <%-- ซ่อนไว้ก่อน — การกด "บันทึก" ที่ข้อมูลครบจะเข้าคิวส่ง EDI ให้เองแล้ว
             ปุ่มนี้จึงไม่ได้ตัดสินใจอะไรเพิ่ม มีไว้ก็แค่เพิ่มโอกาสลืมกด
             ยังคงไว้ใน DOM เพราะ JS ผูก event กับมันอยู่ ถอดออกจะพัง
             ถ้าวันหลังต้องแยกสิทธิ์ "คนคีย์" กับ "คนอนุมัติ" ค่อยถอด mnr-hide ออก --%>
        <button type="button" id="btnApprove" class="mnr-btn lg mnr-hide"
                title="ตรวจความถูกต้องแล้วเข้าคิวส่ง EDI">✅ อนุมัติ</button>
    </div>
</div>

</div>

<%-- ══════════ แผ่นคีย์รายการซ่อม ══════════
     ลำดับตามที่ช่างเดินตรวจจริง และเลือกด้วยการแตะชิปทุกช่อง
     Part เลือกก่อน Component เพราะชิ้นส่วนมี 809 รหัส เลือก Part แล้วเหลือ 5-111 --%>
<div class="mnr-sheet" id="lineSheet">
    <div class="veil"></div>
    <div class="panel">
        <header>
            <h3 id="sheetTitle">รายการซ่อม</h3>
            <span style="flex:1"></span>
            <button type="button" class="mnr-btn ghost icon" data-sheet-close="lineSheet" aria-label="ปิด">✕</button>
        </header>
        <div class="content">

            <%-- ทุกอย่างเป็นช่องเลือกขนาดเท่ากัน เรียงเป็นตาราง
                 ของเดิมทำตำแหน่งเป็นชิป 17 อัน และ Damage/Repair เป็นชิปอีก 98 กับ 73 อัน
                 กลายเป็นกำแพงที่ต้องเลื่อนหานาน ทั้งที่หน้าจอจริงของ ONE ใช้ช่องเล็ก ๆ ช่องเดียว
                 ช่องเลือกของเครื่องเปิดเป็นรายการของ OS ซึ่งพิมพ์ค้นได้และเร็วกว่ามาก --%>

            <div class="mnr-sec">ตำแหน่งบนตู้ <span class="req">*</span></div>

            <%-- รู้รหัสอยู่แล้วพิมพ์ 4 ตัวลงช่องนี้ได้เลย ไม่ต้องเลือกทีละชั้น --%>
            <div class="mnr-locline">
                <input id="lnLocCode" class="mnr-in loc4" type="text" maxlength="4"
                       placeholder="DB2N" autocomplete="off" spellcheck="false" />
                <span class="hintx" id="locName">พิมพ์รหัส 4 ตัว หรือเลือกด้านล่าง</span>
            </div>

            <div class="mnr-grid c4" style="margin-top:10px">
                <div class="mnr-f">
                    <label for="lnLocF">ด้าน</label>
                    <select id="lnLocF" class="mnr-sel"></select>
                </div>
                <div class="mnr-f">
                    <label for="lnLocP">ส่วน</label>
                    <select id="lnLocP" class="mnr-sel"></select>
                </div>
                <div class="mnr-f">
                    <label for="lnSec1">ช่วงแรก</label>
                    <select id="lnSec1" class="mnr-sel"></select>
                </div>
                <div class="mnr-f">
                    <label for="lnSec2">ช่วงสุดท้าย</label>
                    <select id="lnSec2" class="mnr-sel"></select>
                </div>
            </div>
            <div class="note" id="secHint" style="margin-top:6px"></div>

            <div class="mnr-sec">ชิ้นส่วนและความเสียหาย</div>
            <div class="mnr-grid c2">
                <div class="mnr-f">
                    <label for="lnPart">Part <span class="req">*</span></label>
                    <select id="lnPart" class="mnr-sel"></select>
                </div>
                <div class="mnr-f">
                    <label for="lnCmp">Component <span class="req">*</span></label>
                    <select id="lnCmp" class="mnr-sel"></select>
                    <span class="note" id="cmpHint">เลือก Part ก่อน</span>
                </div>
                <div class="mnr-f">
                    <label for="lnDmg">Damage <span class="req">*</span></label>
                    <select id="lnDmg" class="mnr-sel"></select>
                </div>
                <div class="mnr-f">
                    <label for="lnRpr">Repair <span class="req">*</span></label>
                    <select id="lnRpr" class="mnr-sel"></select>
                </div>
                <div class="mnr-f">
                    <label for="lnTyp">Type <span class="req">*</span></label>
                    <select id="lnTyp" class="mnr-sel"></select>
                </div>
                <div class="mnr-f">
                    <label for="lnAcc">Account <span class="req">*</span></label>
                    <select id="lnAcc" class="mnr-sel"></select>
                </div>
            </div>

            <div class="mnr-sec">ขนาดและค่าใช้จ่าย</div>
            <div class="mnr-grid c4">
                <div class="mnr-f">
                    <label for="lnRep">Repeat</label>
                    <input id="lnRep" class="mnr-in num" type="text" inputmode="numeric" value="1" />
                </div>
                <div class="mnr-f">
                    <label for="lnLen">Length</label>
                    <input id="lnLen" class="mnr-in num" type="text" inputmode="decimal" value="0" />
                </div>
                <div class="mnr-f">
                    <label for="lnWid">Width</label>
                    <input id="lnWid" class="mnr-in num" type="text" inputmode="decimal" value="0" />
                </div>
                <div class="mnr-f">
                    <label for="lnHgt">Height</label>
                    <input id="lnHgt" class="mnr-in num" type="text" inputmode="decimal" value="0" />
                </div>
                <div class="mnr-f">
                    <label for="lnUom">หน่วย <span class="req">*</span></label>
                    <select id="lnUom" class="mnr-sel"></select>
                </div>
                <div class="mnr-f">
                    <label for="lnHrs">Hour <span class="req">*</span></label>
                    <input id="lnHrs" class="mnr-in num" type="text" inputmode="decimal" value="0" />
                </div>
                <div class="mnr-f">
                    <label for="lnMat">Material <span class="req">*</span></label>
                    <input id="lnMat" class="mnr-in num" type="text" inputmode="decimal" value="0" />
                </div>
                <div class="mnr-f">
                    <label>ยอดบรรทัด</label>
                    <span class="mnr-ro" id="lnCalc">0.00</span>
                </div>
            </div>

            <div class="mnr-sec">รูปและหมายเหตุ</div>
            <div class="mnr-grid c2">
                <div class="mnr-f">
                    <label>รูปแผล</label>
                    <div class="mnr-shots one">
                        <%-- data-shot = ปุ่มกล้องที่ถามก่อนว่าจะถ่ายเองหรือเลือกจากคลังภาพ
                             ไม่ใช่ input file ตรง ๆ แล้ว บรรทัดไหนดูจาก editIdx ของแผ่นที่เปิดอยู่ --%>
                        <button type="button" data-shot data-kind="LINE" class="mnr-shot sm" id="shotLine">
                            <span class="ph">📷</span>
                            <span class="cap">ถ่ายรูปแผล</span>
                        </button>
                    </div>
                    <span class="note" id="lnPhotoNote"></span>
                </div>
                <div class="mnr-f">
                    <label for="lnNote">หมายเหตุบรรทัด</label>
                    <input id="lnNote" class="mnr-in" type="text" maxlength="60"
                           placeholder="ภาษาอังกฤษ สูงสุด 60 ตัว" autocomplete="off" />
                    <span class="note">ส่งไปกับ EDI</span>
                </div>
            </div>

        </div>
        <footer>
            <button type="button" id="btnLineDel" class="mnr-btn danger mnr-hide">🗑 ลบ</button>
            <button type="button" class="mnr-btn ghost" data-sheet-close="lineSheet">ยกเลิก</button>
            <button type="button" id="btnLineOk" class="mnr-btn primary">บันทึกรายการ</button>
        </footer>
    </div>
</div>

<asp:Literal ID="litFootAssets" runat="server" />
</form>
</body>
</html>
