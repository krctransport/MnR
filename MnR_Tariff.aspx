<%@ Page Language="vb" AutoEventWireup="false" CodeFile="MnR_Tariff.aspx.vb" Inherits="MnR_Tariff" %>
<!DOCTYPE html>
<html lang="th">
<head runat="server">
    <meta charset="utf-8" />
    <link rel="icon" type="image/svg+xml" href="favicon.svg" />
    <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
    <meta name="theme-color" content="#0f766e" />
    <title>ตารางราคา | M&amp;R | KRC</title>
    <link href="https://fonts.googleapis.com/css2?family=Noto+Sans+Thai:wght@400;500;600;700;800&display=swap" rel="stylesheet" />
    <script src="https://cdn.jsdelivr.net/npm/sweetalert2@11"></script>
    <asp:Literal ID="litHeadAssets" runat="server" />
</head>
<body>
<form id="f" runat="server">
<div class="mnr-shell">

    <div class="mnr-top">
        <span class="mnr-logo">฿</span>
        <div style="min-width:0">
            <h1>ตารางราคามาตรฐาน</h1>
            <div class="sub">ชั่วโมงและค่าวัสดุต่อแผล · ใช้เติมราคาให้อัตโนมัติตอนคีย์ EOR</div>
        </div>
        <span class="spacer"></span>
        <button type="button" id="btnReload" class="mnr-btn icon" title="โหลดใหม่">🔄</button>
    </div>

    <nav class="mnr-nav">
        <a href="MnR_Entry.aspx">✏️ คีย์ EOR</a>
        <a href="MnR_List.aspx">📋 EOR ทั้งหมด</a>
        <a href="MnR_Monitor.aspx">📊 Monitor</a>
        <a href="MnR_GateIn.aspx">🚪 GATEIN</a>
        <a href="MnR_Tariff.aspx" aria-current="page">฿ ตารางราคา</a>
        <a data-krc-only href="MnR_EdiTest.aspx">🧪 เจนไฟล์ทดสอบ</a>
        <a data-krc-only href="MnR_Config.aspx">⚙️ ตั้งค่า EDI</a>
    </nav>

    <section class="mnr-card mnr-filterbar">
        <div class="body">
            <%-- แยกตามชนิดตู้ ราคาตู้แห้งกับตู้เย็นคนละชุดกันคนละเรื่อง
                 ถ้ารวมกันคนจะหยิบราคาผิดชนิดโดยไม่รู้ตัว --%>
            <div class="mnr-btns" id="kindBtns">
                <button type="button" class="mnr-btn" data-kind="DRY">ตู้แห้ง Dry <b></b></button>
                <button type="button" class="mnr-btn" data-kind="REEFER">ตู้เย็น Reefer <b></b></button>
            </div>
            <span class="sep"></span>
            <input id="q" class="mnr-in" type="search" placeholder="ค้นหา Component / Damage / Repair"
                   style="max-width:300px" />
            <span class="sep grow"></span>
            <button type="button" id="btnAdd" class="mnr-btn primary">+ เพิ่มรายการ</button>
        </div>
    </section>

    <div id="topMsg"></div>

    <section class="mnr-card">
        <header>
            <h2 id="trfTitle">รายการราคา</h2>
            <span class="hint" id="trfHint"></span>
        </header>
        <div class="body">
            <div class="mnr-tw">
                <table class="mnr-tb" id="trfTb">
                    <thead>
                        <tr>
                            <th data-sort="OperatorCode">สายเรือ</th>
                            <%-- ว่าง = ราคานี้ใช้ได้ทุกตำแหน่งบนตู้ ซึ่งเป็นกรณีปกติ
                                 แถวที่ระบุตำแหน่งคือข้อยกเว้นที่ตำแหน่งนั้นราคาต่างจริง --%>
                            <th data-sort="LocationCode">Location</th>
                            <th data-sort="PartName">Part</th>
                            <th data-sort="CompCode">Comp</th>
                            <th data-sort="DamageCode">Dmg</th>
                            <th data-sort="RepairCode">Rep</th>
                            <th class="n">L × W</th>
                            <th class="n" data-sort="Qty">Qty</th>
                            <th class="n" data-sort="StdHours">Hour</th>
                            <th class="n" data-sort="StdMaterial">Material</th>
                            <%-- จำนวนครั้งที่เจอในใบเก่า = ความน่าเชื่อถือของราคา
                                 แถวที่คนเพิ่มเองเป็น 0 ซึ่งไม่ได้แปลว่าผิด แค่ยังไม่มีหลักฐาน --%>
                            <th class="n" data-sort="SourceCount">อ้างอิง</th>
                            <th>หมายเหตุ</th>
                            <th>แก้ไข</th>
                        </tr>
                    </thead>
                    <tbody></tbody>
                </table>
            </div>
        </div>
    </section>

</div>

<%-- ══════════ แผ่นเพิ่ม/แก้ไขราคา ══════════ --%>
<div class="mnr-sheet" id="trfSheet">
    <div class="veil"></div>
    <div class="panel">
        <header>
            <h3 id="trfSheetTitle">เพิ่มรายการราคา</h3>
        </header>
        <div class="body">
            <div class="mnr-grid c2">
                <div class="mnr-f">
                    <label for="tKind">ชนิดตู้ <span class="req">*</span></label>
                    <select id="tKind" class="mnr-sel">
                        <option value="DRY">ตู้แห้ง (Dry)</option>
                        <option value="REEFER">ตู้เย็น (Reefer)</option>
                    </select>
                </div>
                <div class="mnr-f">
                    <label for="tOp">สายเรือ</label>
                    <input id="tOp" class="mnr-in code" type="text" maxlength="10"
                           style="text-transform:uppercase" autocomplete="off"
                           placeholder="ONE — เว้นว่าง = ทุกสายเรือ" />
                </div>
                <div class="mnr-f">
                    <%-- ปกติเว้นว่าง ราคาของแผลหนึ่งไม่ขึ้นกับตำแหน่งบนตู้
                         ใส่ตำแหน่งเมื่อตำแหน่งนั้นราคาต่างจริงเท่านั้น
                         ระบบจะเลือกแถวที่ระบุตำแหน่งก่อนแถวทั่วไปให้เอง --%>
                    <label for="tLoc">Location</label>
                    <input id="tLoc" class="mnr-in code" type="text" maxlength="10"
                           style="text-transform:uppercase" autocomplete="off"
                           placeholder="เว้นว่าง = ทุกตำแหน่ง" />
                </div>
                <div class="mnr-f">
                    <label for="tPart">Part</label>
                    <input id="tPart" class="mnr-in" type="text" maxlength="40" autocomplete="off" />
                </div>
                <div class="mnr-f">
                    <label for="tComp">Component <span class="req">*</span></label>
                    <input id="tComp" class="mnr-in code" type="text" maxlength="10"
                           style="text-transform:uppercase" autocomplete="off" />
                </div>
                <div class="mnr-f">
                    <label for="tDmg">Damage <span class="req">*</span></label>
                    <input id="tDmg" class="mnr-in code" type="text" maxlength="10"
                           style="text-transform:uppercase" autocomplete="off" />
                </div>
                <div class="mnr-f">
                    <label for="tRpr">Repair <span class="req">*</span></label>
                    <input id="tRpr" class="mnr-in code" type="text" maxlength="10"
                           style="text-transform:uppercase" autocomplete="off" />
                </div>
                <div class="mnr-f">
                    <label for="tQty">Qty</label>
                    <input id="tQty" class="mnr-in num" type="text" inputmode="numeric" value="1" />
                </div>
                <div class="mnr-f">
                    <label for="tLen">Length</label>
                    <input id="tLen" class="mnr-in num" type="text" inputmode="decimal" value="0" />
                </div>
                <div class="mnr-f">
                    <label for="tWid">Width</label>
                    <input id="tWid" class="mnr-in num" type="text" inputmode="decimal" value="0" />
                </div>
                <div class="mnr-f">
                    <label for="tHour">Hour (เต็ม ยังไม่หัก 10%) <span class="req">*</span></label>
                    <input id="tHour" class="mnr-in num" type="text" inputmode="decimal" value="0" />
                </div>
                <div class="mnr-f">
                    <label for="tMat">Material <span class="req">*</span></label>
                    <input id="tMat" class="mnr-in num" type="text" inputmode="decimal" value="0" />
                </div>
                <div class="mnr-f">
                    <label for="tRef">อ้างอิงคู่มือ</label>
                    <input id="tRef" class="mnr-in" type="text" maxlength="20"
                           placeholder="เช่น 9.26" autocomplete="off" />
                </div>
                <div class="mnr-f">
                    <label for="tActive">สถานะ</label>
                    <select id="tActive" class="mnr-sel">
                        <option value="1">ใช้งาน</option>
                        <option value="0">ปิดใช้</option>
                    </select>
                </div>
                <div class="mnr-f span2">
                    <label for="tRemark">หมายเหตุ</label>
                    <input id="tRemark" class="mnr-in" type="text" maxlength="300" autocomplete="off" />
                </div>
            </div>
            <div id="trfMsg"></div>
        </div>
        <footer>
            <button type="button" id="btnTrfDel" class="mnr-btn danger mnr-hide">🗑 ลบ</button>
            <button type="button" class="mnr-btn ghost" data-sheet-close="trfSheet">ยกเลิก</button>
            <button type="button" id="btnTrfOk" class="mnr-btn primary">บันทึก</button>
        </footer>
    </div>
</div>

<asp:Literal ID="litFootAssets" runat="server" />
</form>
</body>
</html>
