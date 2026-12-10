/* ============================================================================
   MnR_Slip.js — ใบ EOR แบบสลิป + การสั่งพิมพ์
   ============================================================================

   ⚠ ข้อจำกัดที่กำหนดรูปแบบของไฟล์นี้ทั้งหมด
   ---------------------------------------------------------------------------
   เว็บเบราว์เซอร์ "อ่านรายชื่อเครื่องพิมพ์ในเครื่องไม่ได้" ไม่มี API ใดให้ทำ
   และเป็นข้อห้ามด้านความเป็นส่วนตัวโดยเจตนา (รายชื่อเครื่องพิมพ์บอกได้ว่า
   ผู้ใช้อยู่ออฟฟิศไหน) หน้าเว็บจึงสร้างเมนูรายชื่อเครื่องพิมพ์เองไม่ได้

   สิ่งที่ทำได้จริงมี 2 ทาง และไฟล์นี้ทำทั้งสองทาง
     1) เครื่องพิมพ์ระบบ (USB / LAN / แชร์ / PDF)
        เรียก window.print() แล้ว "หน้าต่างพิมพ์ของเบราว์เซอร์เอง" จะแสดง
        รายชื่อเครื่องพิมพ์ให้เลือก — คือรายการเดียวกับที่ผู้ใช้ต้องการ
        เพียงแต่ผู้วาดคือเบราว์เซอร์ ไม่ใช่เรา
     2) เครื่องพิมพ์ความร้อนบลูทูธ (Web Bluetooth)
        navigator.bluetooth.requestDevice() เปิดหน้าต่างสแกนอุปกรณ์
        ซึ่งเป็น "รายชื่อเครื่องพิมพ์ที่เครื่องเห็น" จริง ๆ แล้วส่ง ESC/POS
        ตรงเข้าเครื่องพิมพ์ ไม่ผ่านหน้าต่างพิมพ์ของเบราว์เซอร์เลย
        ใช้ได้บน Chrome/Edge (Android, Windows, macOS) และต้องเป็น https
        ❌ iOS/iPadOS Safari ไม่รองรับ Web Bluetooth — ที่นั่นเหลือทางที่ 1

   โครงสร้างในไฟล์
     buildHtml()  ใบสลิปเป็น HTML   → ใช้กับทางที่ 1 และเป็นตัวพรีวิว
     buildEscPos() ใบสลิปเป็นไบต์   → ใช้กับทางที่ 2
     M.slip.open() เปิดหน้าต่างพรีวิว + ปุ่มเลือกวิธีพิมพ์
   ========================================================================== */
(function () {
    'use strict';

    var M = window.MnR;
    var S = {};
    M.slip = S;

    /* จำค่าที่ผู้ใช้เลือกไว้ กันต้องตั้งใหม่ทุกครั้งที่พิมพ์ */
    var LS_COLS = 'mnr.slip.cols';
    var LS_DEV = 'mnr.slip.btname';

    function cols() { return Number(localStorage.getItem(LS_COLS)) === 48 ? 48 : 32; }

    /* ======================================================================
       ส่วนช่วยจัดข้อความ
       ====================================================================== */

    function n2(v) { return M.n2(Number(v) || 0); }

    /* วันที่บนใบใช้ dd-MM-yyyy แบบที่คนไทยอ่าน
       ค่าที่ได้มาจาก <input type="date"> เป็น yyyy-MM-dd เสมอ (มาตรฐาน HTML)
       และจากฐานข้อมูลเป็น ISO ที่ขึ้นต้นด้วย yyyy-MM-dd เหมือนกัน
       จึงสลับตำแหน่งตรง ๆ ได้ ไม่ต้องผ่าน new Date() ซึ่งจะเพี้ยนไปวัน
       เมื่อเจอโซนเวลาติดลบ */
    /* น้ำหนักบรรทุกสูงสุด
         - พิมพ์เฉพาะเมื่อมีตัวเลขจริง (ค่า "0.00" ถือว่าไม่มี)
         - ปัดเป็นจำนวนเต็ม ไม่พิมพ์ทศนิยม — น้ำหนักตู้เป็นหลักหมื่นกิโล
           เศษจุดสองตำแหน่งไม่มีความหมายและกินที่บนกระดาษแคบ
         - ไม่พิมพ์หน่วย kg เพราะชื่อช่อง Max Gross บอกอยู่แล้ว
       ใส่จุลภาคคั่นหลักพันเอง เพื่อให้อ่านเลขหลักหมื่นได้เร็ว */
    function kgs(v) {
        var n = Number(String(v == null ? '' : v).replace(/,/g, ''));
        if (!isFinite(n) || n <= 0) return '';
        return Math.round(n).toString().replace(/\B(?=(\d{3})+(?!\d))/g, ',');
    }
    /* รหัส ISO + ขนาด/ชนิดที่อ่านง่าย เช่น "45G1 / 40HC"
       ใช้ร่วมกันทั้งฝั่ง HTML และ ESC/POS จะได้ไม่มีทางพิมพ์ต่างกัน */
    function isoLine(h) {
        var a = String(h.iso || '').trim();
        var b = String(h.isoSize || '').trim();
        if (!b || b === a) return a;
        return a ? a + ' / ' + b : b;
    }
    function dmy(s) {
        var t = String(s == null ? '' : s).trim();
        if (!t) return '';
        var m = /^(\d{4})-(\d{2})-(\d{2})/.exec(t);
        if (!m) return t;
        return m[3] + '-' + m[2] + '-' + m[1];
    }

    /* ตัดข้อความที่ยาวเกินกำหนด แล้วปิดท้ายด้วย … ให้รู้ว่ายังมีต่อ
       ตัดที่ช่องว่างคำสุดท้ายถ้าหาเจอในช่วงท้าย ๆ จะได้ไม่ตัดกลางคำ */
    function cut(s, n) {
        var t = String(s == null ? '' : s).trim();
        if (t.length <= n) return t;
        var part = t.substring(0, n);
        var sp = part.lastIndexOf(' ');
        if (sp > n - 20) part = part.substring(0, sp);
        return part.replace(/[\s,;.\-]+$/, '') + '…';
    }

    /* ซ้าย-ขวาชิดคนละข้างในบรรทัดเดียว หัวใจของการจัดใบเสร็จ
       ถ้ายาวเกินบรรทัด ให้ค่าตัวเลขอยู่ครบไว้ก่อน แล้วตัดฝั่งป้ายชื่อ */
    function lr(left, right, w) {
        w = w || cols();
        left = String(left == null ? '' : left);
        right = String(right == null ? '' : right);
        var room = w - right.length - 1;
        if (room < 1) return right.slice(-w);
        if (left.length > room) left = left.substring(0, room);
        return left + new Array(w - left.length - right.length + 1).join(' ') + right;
    }

    function ctr(s, w) {
        w = w || cols();
        s = String(s == null ? '' : s);
        if (s.length >= w) return s.substring(0, w);
        var pad = Math.floor((w - s.length) / 2);
        return new Array(pad + 1).join(' ') + s;
    }

    function rule(ch, w) {
        w = w || cols();
        return new Array(w + 1).join(ch || '-');
    }

    /* ตัดข้อความยาวให้พอดีความกว้าง แล้วย่อหน้าบรรทัดต่อไป */
    function wrap(s, w, indent) {
        w = w || cols();
        indent = indent || '';
        var out = [], line = '';
        var words = String(s || '').split(/\s+/);
        for (var i = 0; i < words.length; i++) {
            var t = line ? line + ' ' + words[i] : words[i];
            if (t.length > w) { if (line) out.push(line); line = indent + words[i]; }
            else line = t;
        }
        if (line) out.push(line);
        return out;
    }

    /* ======================================================================
       เก็บข้อมูลที่จะพิมพ์ให้เป็นรูปเดียว
       ใช้ร่วมกันทั้งฝั่ง HTML และฝั่ง ESC/POS จะได้ไม่มีทางแสดงไม่ตรงกัน
       ====================================================================== */
    function norm(d) {
        var h = d.head || {};
        var L = d.lines || [];
        var rate = Number(d.rate) || 0;

        var items = [], hour = 0, lab = 0, mat = 0;
        for (var i = 0; i < L.length; i++) {
            var x = L[i];
            var mh = Number(x.Manhours) || 0;
            var lcost = Math.round(mh * rate * 100) / 100;
            var mcost = Math.round((Number(x.Material) || 0) * 100) / 100;
            hour += mh; lab += lcost; mat += mcost;
            items.push({
                no: i + 1,
                loc: (x.LocationCode || '').trim(),
                cmp: (x.CompCode || '').trim(),
                dmg: (x.DamageCode || '').trim(),
                rpr: (x.RepairCode || '').trim(),
                typ: (x.DamageType || '').trim(),
                party: (x.Party || 'O').trim(),
                qty: Number(x.RepeatQty) || 1,
                len: Number(x.Lenght) || 0,
                wid: Number(x.Width) || 0,
                uom: (x.UnitOfMeasure || '').trim(),
                mh: mh,
                lab: lcost,
                mat: mcost,
                tot: Math.round((lcost + mcost) * 100) / 100,
                note: (x.LineNote || '').trim()
            });
        }

        return {
            h: h,
            items: items,
            rate: rate,
            hour: Math.round(hour * 100) / 100,
            lab: Math.round(lab * 100) / 100,
            mat: Math.round(mat * 100) / 100,
            tot: Math.round((lab + mat) * 100) / 100,
            curr: (d.curr || 'THB').trim(),
            ltax: (d.ltax == null || d.ltax === '') ? '' : String(d.ltax),
            isDraft: String((d.head || {}).status || '').toUpperCase() === 'DRAFT',
            printedBy: (d.printedBy || '').trim(),
            printedAt: new Date()
        };
    }

    function stamp(dt) {
        function p(n) { return (n < 10 ? '0' : '') + n; }
        return p(dt.getDate()) + '-' + p(dt.getMonth() + 1) + '-' + dt.getFullYear() +
            ' ' + p(dt.getHours()) + ':' + p(dt.getMinutes());
    }

    /* ======================================================================
       1) ใบสลิปเป็น HTML — ใช้พิมพ์ผ่านหน้าต่างพิมพ์ของเบราว์เซอร์
          และเป็นตัวพรีวิวบนจอด้วย ใช้ markup ชุดเดียวทั้งสองงาน
          จะได้ไม่มีกรณี "บนจอสวย พอพิมพ์ออกมาเพี้ยน"
       ====================================================================== */
    function row(lbl, val, cls) {
        if (val == null || String(val).trim() === '') return '';
        return '<div class="sl-r ' + (cls || '') + '">' +
            '<span class="k">' + M.esc(lbl) + '</span>' +
            '<span class="v">' + M.esc(val) + '</span></div>';
    }

    /* คู่ซ้าย-ขวาในหนึ่งบรรทัด
       ถ้ามีค่าแค่ข้างเดียว ยังต้องคง "ช่องว่างของอีกข้าง" ไว้เสมอ
       ไม่ใช่ปล่อยให้กลายเป็นแถวเต็มความกว้าง

       ของเดิมคืน a + b ตรง ๆ เมื่อขาดข้างใดข้างหนึ่ง ผลคือแถวนั้นกลายเป็น
       แถวเต็มบรรทัด ค่าจึงกระโดดไปชิดขวาสุดของใบ ไม่ตรงแนวกับค่าของแถว
       ข้าง ๆ ที่อยู่ในคอลัมน์เดียวกัน (เช่น Customer ไม่ตรงกับ Gate In)
       ใส่ <span> เปล่าไว้ยึดช่อง กริดจึงคงสองคอลัมน์เท่าเดิม */
    /* ──────────────────────────────────────────────────────────────
       จับคู่อัตโนมัติจากรายการ [[ป้าย, ค่า], ...]

       ตัดช่องที่ไม่มีค่าออกก่อน แล้วค่อยจับคู่ทีละสอง
       ทำแบบนี้เพราะการจับคู่ตายตัวทำให้เสียครึ่งบรรทัดทุกครั้งที่คู่ของมันว่าง
       เช่น ISO Code คู่กับ Size/Type — ตู้ที่ไม่มี Size/Type จะได้บรรทัดที่
       ใช้ไปแค่ครึ่งเดียว แล้ว Agent ตกไปบรรทัดถัดไปทั้งที่ยังมีที่ว่างอยู่

       ผลคือใบสั้นลงและไม่มีช่องโหว่กลางใบ ส่วนลำดับยังเรียงตามที่ส่งเข้ามา
       ────────────────────────────────────────────────────────────── */
    function pairs(list) {
        var on = [];
        for (var i = 0; i < list.length; i++) {
            var lbl = list[i][0], val = list[i][1];
            if (val == null || String(val).trim() === '') continue;
            on.push([lbl, val]);
        }
        var o = '';
        for (var j = 0; j < on.length; j += 2) {
            var a = on[j], b = on[j + 1];
            o += pair(a[0], a[1], b ? b[0] : '', b ? b[1] : '');
        }
        return o;
    }

    function pair(l1, v1, l2, v2) {
        var a = row(l1, v1), b = row(l2, v2);
        if (!a && !b) return '';
        /* มีค่าข้างเดียว = อีกครึ่งบรรทัดว่างเปล่า
           ให้ช่องที่เหลือกินเต็มบรรทัด (class solo) จะได้ไม่ถูกบีบอยู่ใน
           ครึ่งเดียวแล้วโดนตัดด้วย … ทั้งที่มีที่ว่างอยู่ข้าง ๆ
           ตำแหน่งเริ่มของค่ายังตรงแนวกับแถวอื่น เพราะ CSS ตรึงความกว้าง
           ป้ายชื่อไว้เท่ากัน */
        if (!a || !b) {
            return '<div class="sl-2">' +
                     (a || b).replace('class="sl-r ', 'class="sl-r solo ') +
                   '</div>';
        }
        return '<div class="sl-2">' + a + b + '</div>';
    }

    function buildHtml(D) {
        var h = D.h;
        var o = '';

        o += '<div class="sl-hd">' +
            '<div class="sl-brand">KRC TRANSPORT AND SERVICE</div>' +
            '<div class="sl-title">CONTAINER INSPECTION REPORT</div>' +
            '<div class="sl-sub">ESTIMATE OF REPAIR (EOR)</div>' +
            '</div>';

        /* ไม่พิมพ์เลข Revision ลงใบ — คนรับใบไม่ได้ใช้ข้อมูลนี้
           และ "Rev 0" ที่ขึ้นกับทุกใบใหม่ก็ไม่ได้บอกอะไรเลย
           เลข Revision ยังอยู่ครบในฟอร์มและในไฟล์ EDI ที่ส่งให้สายเรือ */
        o += '<div class="sl-est">' +
            '<div class="no">' + M.esc(h.estNo || '(ยังไม่ได้บันทึก)') + '</div>' +
            (h.status ? '<div class="meta">' + M.esc(h.status) + '</div>' : '') +
            '</div>';

        /* เลขตู้อยู่บรรทัดเดียวกับป้ายชื่อ ชิดขวา ปิดท้ายด้วยเส้นทึบเส้นเดียว
           ไม่มีหัวข้อ CONTAINER แยกบรรทัดและไม่มีเส้นปะอีก — สามอย่างนั้น
           กินความสูงไปสามบรรทัดเพื่อบอกเรื่องเดียว

           ยังพิมพ์ใหญ่และเว้นระยะอักษรอยู่ เพราะต้องอ่านให้ถูกทุกหลัก
           ตอนเดินไปเทียบกับตู้จริง (แยก 0/O และ 1/I ให้ออก) */
        o += '<div class="sl-con">' +
               '<span class="k">Container No.:</span>' +
               '<span class="v">' + M.esc(h.con || '-') + '</span>' +
             '</div>';
        /* ISO Code พิมพ์คู่กับขนาด/ชนิดที่อ่านง่าย เช่น "45G1 / 40HC"
           รหัส ISO เป็นสิ่งที่ EDI ต้องใช้ แต่คนหน้างานอ่านไม่ออกถ้าไม่เปิด
           ตารางแปลง ส่วน 40HC รู้ทันทีว่าเป็นตู้แบบไหน พิมพ์ทั้งคู่จึงได้ทั้งสองฝ่าย */
        o += pairs([
            ['ISO Code', isoLine(h)],
            ['Size/Type', h.segEquip],
            ['Agent', h.op],
            ['Grade', h.grading],
            ['Max Gross', kgs(h.mgw)],
            ['Year Built', h.built],
            ['CSC / ACEP', h.csc],
            ['CSC No.', h.cscNo],
            ['Maker', h.maker],
            ['Model', h.model]
        ]);

        /* ---- GATE IN ----
           สถานะตู้ · ลูกค้า · หมายเหตุ ย้ายมาอยู่กลุ่มนี้ เพราะทั้งสามค่า
           มาจากตอน "ตู้เข้าลาน" (Containers / GateInH) ไม่ใช่สเปกของตัวตู้
           อยู่รวมกับ Gate In No. / Date In. จึงเป็นเรื่องเดียวกันทั้งกลุ่ม

           Remark วางท้ายสุดของกลุ่มและกินเต็มบรรทัด เพราะเป็นข้อความยาว
           ถ้าเอาไปจับคู่กับช่องอื่นจะบีบจนขึ้นบรรทัดใหม่มั่วไปหมด */
        var gi = pairs([
            ['Gate In', h.gin],
            ['Date In', dmy(h.ginDate)],
            ['Type', h.ginType],
            ['Status', h.conStatus],
            ['Customer', h.customer],
            ['Carrier', h.carrier],
            ['Vessel', h.vessel],
            ['Voyage', h.voy]
        ]);
        /* หมายเหตุตัดที่ 200 ตัวอักษร — บางตู้มีหมายเหตุยาวเป็นย่อหน้า
           ถ้าพิมพ์เต็มจะกินกระดาษความร้อนไปหลายสิบเซนติเมตร
           โดยที่ท่อนท้ายมักไม่เกี่ยวกับการซ่อม */
        if (h.conRemark) {
            gi += '<div class="sl-rem">' +
                    '<span class="k">Remark</span>' +
                    '<span class="v">' + M.esc(cut(h.conRemark, 200)) + '</span>' +
                  '</div>';
        }
        if (gi.replace(/\s/g, '')) o += '<div class="sl-sec">GATE IN</div>' + gi;

        o += '<div class="sl-sec">ESTIMATE</div>';
        /* รวมเป็นรายการเดียว เพื่อให้จับคู่ข้ามบรรทัดได้
           ของเดิมแยกเป็นสอง pairs() ทำให้ Estimate Date กับ Rate / hr
           ไม่มีทางมาอยู่แถวเดียวกันได้เลย แม้จะมีที่ว่างพอ

           ไม่พิมพ์ Tax % และ Currency — ใบประเมินส่งยอดก่อนภาษีเสมอ
           สองช่องนั้นเป็นตัวเลขของขั้นตอนวางบิล ไม่ใช่ของใบนี้ */
        o += pairs([
            ['Estimate Date', dmy(h.estDate)],
            ['Completion', dmy(h.compDate)],
            ['Rate / hr', n2(D.rate)]
        ]);
        o += row('Category', h.cat);
        o += row('Remark', h.remark);
        o += row('Note', h.note);

        /* ---- รายการซ่อม ----
           ใช้ตารางจริงเพื่อให้คอลัมน์ตัวเลขตรงกันทุกแถว
           ตัวเลขเงินชิดขวาเสมอ เป็นสิ่งที่คนตรวจใบไล่สายตาลงมาทีเดียว */
        o += '<div class="sl-sec">DAMAGE RECORD (' + D.items.length + ')</div>';
        if (!D.items.length) {
            o += '<div class="sl-none">ไม่มีรายการซ่อม</div>';
        } else {
            o += '<table class="sl-tb"><thead><tr>' +
                '<th>#</th><th>Comp / Dmg / Rpr</th><th class="n">Hour</th><th class="n">Amount</th>' +
                '</tr></thead><tbody>';
            for (var i = 0; i < D.items.length; i++) {
                var it = D.items[i];
                var dim = (it.len || it.wid)
                    ? it.len + '×' + it.wid + (it.uom ? ' ' + it.uom : '') : '';
                var sub = [];
                if (it.loc) sub.push('Loc ' + it.loc);
                if (dim) sub.push(dim);
                if (it.qty > 1) sub.push('Qty ' + it.qty);
                sub.push('Party ' + it.party);
                if (it.typ) sub.push(it.typ);

                o += '<tr class="main">' +
                    '<td>' + it.no + '</td>' +
                    '<td><strong>' + M.esc([it.cmp, it.dmg, it.rpr].filter(Boolean).join(' / ')) +
                    '</strong></td>' +
                    '<td class="n"><strong>' + (it.mh ? it.mh.toFixed(2) : '') +
                    '</strong></td>' +
                    '<td class="n"><strong>' + n2(it.tot) + '</strong></td>' +
                    '</tr>';
                o += '<tr class="sub"><td></td><td colspan="3">' + M.esc(sub.join(' · ')) +
                    '</td></tr>';
                o += '<tr class="sub"><td></td><td colspan="2">Labour ' + n2(it.lab) +
                    ' · Material ' + n2(it.mat) + '</td><td></td></tr>';
                if (it.note) {
                    o += '<tr class="sub note"><td></td><td colspan="3">' +
                        M.esc(it.note) + '</td></tr>';
                }
            }
            o += '</tbody></table>';
        }

        o += '<div class="sl-tot">';
        o += '<div class="sl-r"><span class="k">TOTAL HOUR</span>' +
            '<span class="v">' + D.hour.toFixed(2) + '</span></div>';
        o += '<div class="sl-r"><span class="k">LABOUR</span>' +
            '<span class="v">' + n2(D.lab) + '</span></div>';
        o += '<div class="sl-r"><span class="k">MATERIAL</span>' +
            '<span class="v">' + n2(D.mat) + '</span></div>';
        o += '<div class="sl-r grand"><span class="k">TOTAL</span>' +
            '<span class="v">' + n2(D.tot) + ' ' + M.esc(D.curr) + '</span></div>';
        o += '</div>';

        o += '<div class="sl-sign">' +
            '<div><span></span>SURVEYOR</div>' +
            '<div><span></span>AUTHORIZED</div>' +
            '</div>';

        o += '<div class="sl-ft">' +
            'พิมพ์ ' + M.esc(stamp(D.printedAt)) +
            (D.printedBy ? ' · ' + M.esc(D.printedBy) : '') +
            '<br>F-OP-003 · KRC M&amp;R' +
            '</div>';

        /* ใบร่าง: ติดคำว่า Draft ไว้มุมขวาล่าง
           ใบที่ยังคีย์ไม่เสร็จมักถูกพิมพ์ออกมาถือเดินหน้างาน ถ้าไม่มีอะไรบอก
           ใบนั้นจะดูเหมือนใบจริงทุกประการ แล้วอาจถูกเอาไปวางบิล
           ตัวไม่ใหญ่ตามที่สั่ง — แค่พอเห็น ไม่ต้องตะโกน */
        if (D.isDraft) {
            o += '<div class="sl-draft">Draft</div>';
        }

        return o;
    }

    /* ======================================================================
       2) ใบสลิปเป็น ESC/POS — ส่งเข้าเครื่องพิมพ์ความร้อนบลูทูธตรง ๆ
       ====================================================================== */

    /* เครื่องพิมพ์ความร้อนไม่ได้รับ UTF-8 ต้องแปลงเป็น TIS-620 ก่อน
       โชคดีที่ TIS-620 เรียงตรงกับยูนิโคดพอดี: ไบต์ = โค้ดพอยต์ - 0x0E00 + 0xA0
       ตัวที่แปลงไม่ได้แทนด้วย '?' ดีกว่าปล่อยให้เป็นขยะเต็มใบ */
    function tis620(s) {
        var out = [];
        for (var i = 0; i < s.length; i++) {
            var c = s.charCodeAt(i);
            if (c < 0x80) out.push(c);
            else if (c >= 0x0E01 && c <= 0x0E5B) out.push(c - 0x0E00 + 0xA0);
            else out.push(0x3F);
        }
        return out;
    }

    function Esc() {
        this.b = [];
    }
    Esc.prototype.raw = function () {
        for (var i = 0; i < arguments.length; i++) this.b.push(arguments[i]);
        return this;
    };
    Esc.prototype.txt = function (s) {
        this.b = this.b.concat(tis620(String(s == null ? '' : s)));
        return this;
    };
    Esc.prototype.ln = function (s) { return this.txt(s == null ? '' : s).raw(0x0A); };
    Esc.prototype.align = function (n) { return this.raw(0x1B, 0x61, n); };
    Esc.prototype.bold = function (on) { return this.raw(0x1B, 0x45, on ? 1 : 0); };
    Esc.prototype.big = function (on) { return this.raw(0x1D, 0x21, on ? 0x11 : 0x00); };
    Esc.prototype.wide = function (on) { return this.raw(0x1D, 0x21, on ? 0x10 : 0x00); };
    Esc.prototype.bytes = function () { return new Uint8Array(this.b); };

    function buildEscPos(D) {
        var w = cols();
        var h = D.h;
        var e = new Esc();

        e.raw(0x1B, 0x40);          /* reset */
        e.raw(0x1B, 0x74, 0x14);    /* code page 20 = TIS-620/CP874 บนเครื่องส่วนใหญ่ */

        e.align(1).bold(1).wide(1).ln('KRC TRANSPORT').wide(0);
        e.ln('CONTAINER INSPECTION REPORT').bold(0);
        e.ln('ESTIMATE OF REPAIR').align(0);
        e.ln(rule('='));

        e.bold(1).align(1).big(1).ln(h.estNo || '-').big(0).align(0).bold(0);
        if (h.status) e.ln(ctr(h.status));
        e.ln(rule('-'));

        function kv(k, v) { if (v != null && String(v).trim() !== '') e.ln(lr(k, String(v))); }

        /* เลขตู้: ป้ายชื่อซ้าย เลขชิดขวา บรรทัดเดียว แล้วขีดเส้นทึบใต้
           ไม่ใช้ตัวใหญ่สองเท่าแล้ว เพราะกระดาษ 58 มม. มี 32 ตัวอักษรต่อบรรทัด
           "Container No.: " กิน 15 ตัว ถ้าเลขกว้างสองเท่าอีก 22 ตัวจะล้นบรรทัด
           ใช้ตัวหนาแทน ซึ่งยังเด่นพอและไม่ตกขอบ */
        e.bold(1).ln(lr('Container No.:', h.con || '-')).bold(0);
        e.ln(rule('-'));
        kv('ISO Code', isoLine(h));
        kv('Size/Type', h.segEquip);
        kv('Agent', h.op);
        kv('Grade', h.grading);
        kv('Max Gross', kgs(h.mgw));
        kv('Year Built', h.built);
        kv('CSC/ACEP', h.csc);

        /* สถานะ / ลูกค้า / หมายเหตุ ย้ายมากลุ่ม GATE IN ให้ตรงกับฝั่ง HTML
           ใบจากเครื่องพิมพ์สองแบบต้องวางของตำแหน่งเดียวกัน ไม่งั้นคนที่ชินกับ
           ใบแบบหนึ่งจะหาไม่เจอบนอีกแบบ */
        if (h.gin || h.ginDate || h.vessel || h.conStatus || h.customer || h.conRemark) {
            e.ln(rule('-')).bold(1).ln('GATE IN').bold(0);
            kv('Gate In No', h.gin);
            kv('Date In', dmy(h.ginDate));
            kv('Type', h.ginType);
            kv('Status', h.conStatus);
            kv('Customer', h.customer);
            kv('Carrier', h.carrier);
            kv('Vessel', h.vessel);
            kv('Voyage', h.voy);
            /* หมายเหตุอยู่ท้ายกลุ่ม ตัดที่ 200 ตัวอักษรเหมือนฝั่ง HTML
               แล้วห่อบรรทัดตามความกว้างกระดาษ ย่อหน้าต่อด้วยช่องว่าง 2 ตัว
               ให้เห็นว่าเป็นข้อความต่อเนื่อง ไม่ใช่ค่าใหม่ */
            if (h.conRemark) {
                e.ln(rule('.'));
                wrap('Remark: ' + cut(h.conRemark, 200), w, '  ')
                    .forEach(function (t) { e.ln(t); });
                /* ปิดท้ายด้วยเส้นจุดเหมือนฝั่ง HTML ไม่งั้นหมายเหตุจะไหลไป
                   ติดหัวข้อ ESTIMATE จนดูเหมือนเป็นส่วนหนึ่งของกลุ่มนั้น */
                e.ln(rule('.'));
            }
        }

        e.ln(rule('-')).bold(1).ln('ESTIMATE').bold(0);
        kv('Est. Date', dmy(h.estDate));
        kv('Completion', dmy(h.compDate));
        kv('Rate/hr', n2(D.rate));
        if (h.remark) wrap('Remark: ' + h.remark, w, '  ').forEach(function (t) { e.ln(t); });

        e.ln(rule('='));
        e.bold(1).ln('DAMAGE RECORD (' + D.items.length + ')').bold(0);
        e.ln(rule('-'));

        for (var i = 0; i < D.items.length; i++) {
            var it = D.items[i];
            e.bold(1).ln(lr(it.no + '. ' + [it.cmp, it.dmg, it.rpr].filter(Boolean).join('/'),
                n2(it.tot))).bold(0);

            var sub = [];
            if (it.loc) sub.push('@' + it.loc);
            if (it.len || it.wid) sub.push(it.len + 'x' + it.wid + (it.uom ? it.uom : ''));
            if (it.qty > 1) sub.push('Q' + it.qty);
            sub.push('P' + it.party);
            if (it.typ) sub.push(it.typ);
            e.ln('   ' + sub.join(' '));
            /* ชั่วโมงเน้นตัวหนาเหมือนฝั่ง HTML — เป็นตัวเลขที่คนตรวจใบดูคู่กับยอด */
            e.bold(1).ln(lr('   Lab ' + it.mh.toFixed(2) + 'h', n2(it.lab))).bold(0);
            e.ln(lr('   Material', n2(it.mat)));
            if (it.note) wrap('   * ' + it.note, w, '     ').forEach(function (t) { e.ln(t); });
        }
        if (!D.items.length) e.ln('   (no repair line)');

        e.ln(rule('='));
        e.ln(lr('TOTAL HOUR', D.hour.toFixed(2)));
        e.ln(lr('LABOUR', n2(D.lab)));
        e.ln(lr('MATERIAL', n2(D.mat)));
        e.ln(rule('-'));
        e.bold(1).big(1).ln(lr('TOTAL', n2(D.tot), Math.floor(w / 2))).big(0).bold(0);
        e.ln(D.curr);
        e.ln(rule('='));

        /* เว้นบรรทัดว่างไว้เซ็นจริง เครื่องพิมพ์ความร้อนขีดกรอบไม่ได้
           ต้องใช้บรรทัดว่างแทนพื้นที่ ก่อนจะขีดเส้นใต้ */
        e.ln('').ln('').ln('');
        e.ln(lr('____________', '____________'));
        e.ln(lr('  SURVEYOR  ', ' AUTHORIZED '));
        e.ln('');
        e.align(1).ln(stamp(D.printedAt) + (D.printedBy ? ' · ' + D.printedBy : ''));
        e.ln('F-OP-003 · KRC M&R').align(0);
        /* ใบร่าง: ชิดขวาล่าง ตัวปกติ ไม่ขยาย */
        if (D.isDraft) { e.align(2).ln('Draft').align(0); }
        e.ln('').ln('').ln('').ln('');
        e.raw(0x1D, 0x56, 0x01);    /* ตัดกระดาษ (เครื่องที่ไม่มีที่ตัดจะไม่สนใจคำสั่งนี้) */

        return e.bytes();
    }

    /* ======================================================================
       การส่งเข้าเครื่องพิมพ์บลูทูธ
       ====================================================================== */

    /* UUID ของเครื่องพิมพ์ความร้อน BLE ที่พบในตลาด เรียงจากที่เจอบ่อยที่สุด
       ต้องประกาศไว้ล่วงหน้าใน optionalServices ไม่งั้น Chrome ไม่ให้เข้าถึง
       แม้จะเชื่อมต่อสำเร็จแล้วก็ตาม */
    var SVC = [
        '000018f0-0000-1000-8000-00805f9b34fb',
        '0000ff00-0000-1000-8000-00805f9b34fb',
        '0000ffe0-0000-1000-8000-00805f9b34fb',
        '49535343-fe7d-4ae5-8fa9-9fafd205e455',
        'e7810a71-73ae-499d-8c15-faa9aef0c3f2'
    ];

    function btSupported() {
        return !!(navigator.bluetooth && navigator.bluetooth.requestDevice);
    }

    /* หาช่องเขียนตัวแรกที่เจอ — รุ่นต่างกันใช้ characteristic คนละตัว
       การไล่หาเองเชื่อถือได้กว่าการฮาร์ดโค้ดตามยี่ห้อ */
    function findWriter(server) {
        return server.getPrimaryServices().then(function (svcs) {
            var chain = Promise.resolve(null);
            svcs.forEach(function (sv) {
                chain = chain.then(function (found) {
                    if (found) return found;
                    return sv.getCharacteristics().then(function (cs) {
                        for (var i = 0; i < cs.length; i++) {
                            if (cs[i].properties.write || cs[i].properties.writeWithoutResponse) {
                                return cs[i];
                            }
                        }
                        return null;
                    })['catch'](function () { return null; });
                });
            });
            return chain;
        });
    }

    /* ส่งทีละก้อนเล็ก — BLE จำกัดแพ็กเก็ตราว 20 ไบต์ ถ้ายัดทีเดียวจะหลุดกลางคัน
       และต้องรอให้ก้อนก่อนหน้าเขียนเสร็จ ไม่งั้นบรรทัดจะสลับกัน */
    function sendChunks(ch, data) {
        var CH = 180, i = 0;
        function step() {
            if (i >= data.length) return Promise.resolve();
            var part = data.slice(i, i + CH);
            i += CH;
            var p = ch.writeValueWithoutResponse
                ? ch.writeValueWithoutResponse(part)['catch'](function () { return ch.writeValue(part); })
                : ch.writeValue(part);
            return p.then(function () {
                return new Promise(function (r) { setTimeout(r, 24); });
            }).then(step);
        }
        return step();
    }

    function printBluetooth(D, onStatus) {
        if (!btSupported()) {
            return Promise.reject(new Error(
                'เบราว์เซอร์นี้ไม่รองรับการต่อเครื่องพิมพ์บลูทูธ — ' +
                'iPhone/iPad ใช้ไม่ได้ ให้เลือก "เครื่องพิมพ์ระบบ" แทน ' +
                'หรือเปิดหน้านี้ด้วย Chrome บน Android'));
        }
        if (!window.isSecureContext) {
            return Promise.reject(new Error(
                'ต้องเปิดหน้านี้ผ่าน https ถึงจะต่อบลูทูธได้ — ใช้ลิงก์ https://…:8443'));
        }

        onStatus('กำลังเปิดรายชื่อเครื่องพิมพ์…');
        return navigator.bluetooth.requestDevice({
            acceptAllDevices: true,
            optionalServices: SVC
        }).then(function (dev) {
            localStorage.setItem(LS_DEV, dev.name || '');
            onStatus('กำลังเชื่อมต่อ ' + (dev.name || 'เครื่องพิมพ์') + '…');
            return dev.gatt.connect();
        }).then(function (server) {
            onStatus('กำลังค้นหาช่องสั่งพิมพ์…');
            return findWriter(server).then(function (ch) {
                if (!ch) {
                    server.disconnect();
                    throw new Error(
                        'ต่อติดแล้วแต่หาช่องสั่งพิมพ์ไม่เจอ — ' +
                        'อุปกรณ์ที่เลือกอาจไม่ใช่เครื่องพิมพ์ หรือเป็นรุ่น Bluetooth Classic (SPP) ' +
                        'ซึ่งเบราว์เซอร์ต่อไม่ได้ ต้องใช้รุ่น BLE');
                }
                onStatus('กำลังส่งข้อมูล…');
                return sendChunks(ch, buildEscPos(D)).then(function () {
                    setTimeout(function () { try { server.disconnect(); } catch (e) { } }, 1200);
                });
            });
        });
    }

    /* ======================================================================
       หน้าต่างพรีวิว + เลือกวิธีพิมพ์
       ====================================================================== */

    function el(tag, cls, html) {
        var x = document.createElement(tag);
        if (cls) x.className = cls;
        if (html != null) x.innerHTML = html;
        return x;
    }

    var host = null;

    function close() {
        if (!host) return;
        document.body.removeChild(host);
        document.body.classList.remove('slip-open');
        host = null;
    }

    S.close = close;

    S.open = function (data) {
        close();
        var D = norm(data);

        host = el('div', 'slip-wrap');

        var card = el('div', 'slip-card');
        host.appendChild(card);

        card.appendChild(el('div', 'slip-head',
            '<div class="t">EOR Details</div>' +
            '<button type="button" class="x" aria-label="ปิด">&times;</button>'));

        /* กระดาษจริง — id นี้ถูกอ้างใน @media print ของ MnR.css
           เวลาสั่งพิมพ์ ทุกอย่างบนหน้าจะถูกซ่อน เหลือเฉพาะกล่องนี้ */
        var paper = el('div', 'slip-paper');
        paper.id = 'slipPaper';
        paper.innerHTML = buildHtml(D);
        var scroll = el('div', 'slip-scroll');
        scroll.appendChild(paper);
        card.appendChild(scroll);

        var st = el('div', 'slip-status');
        card.appendChild(st);
        function status(t, kind) {
            st.textContent = t || '';
            st.className = 'slip-status' + (t ? ' on' : '') + (kind ? ' ' + kind : '');
        }

        /* ---- แถบตั้งค่าความกว้างกระดาษ ----
           58mm กับ 80mm ต่างกันที่จำนวนตัวอักษรต่อบรรทัด ถ้าตั้งผิด
           บรรทัดจะตกขอบหรือเหลือที่ว่างครึ่งใบ เลือกครั้งเดียวแล้วจำไว้ */
        var opt = el('div', 'slip-opt',
            '<span>กระดาษ</span>' +
            '<label><input type="radio" name="slipw" value="32"' +
            (cols() === 32 ? ' checked' : '') + '> 58 มม.</label>' +
            '<label><input type="radio" name="slipw" value="48"' +
            (cols() === 48 ? ' checked' : '') + '> 80 มม.</label>' +
            '<span class="hint">(ใช้กับเครื่องพิมพ์บลูทูธเท่านั้น)</span>');
        card.appendChild(opt);
        opt.addEventListener('change', function (e) {
            if (e.target.name === 'slipw') localStorage.setItem(LS_COLS, e.target.value);
        });

        var foot = el('div', 'slip-foot');

        var bSys = el('button', 'mnr-btn primary lg',
            '<svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor"' +
            ' stroke-width="2" stroke-linecap="round" stroke-linejoin="round">' +
            '<path d="M6 9V2h12v7"/><path d="M6 18H4a2 2 0 0 1-2-2v-5a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2h-2"/>' +
            '<path d="M6 14h12v8H6z"/></svg><span>เครื่องพิมพ์ระบบ</span>');
        bSys.type = 'button';
        bSys.title = 'เปิดหน้าต่างพิมพ์ของเบราว์เซอร์ เพื่อเลือกเครื่องพิมพ์ USB / LAN / PDF';
        bSys.addEventListener('click', function () {
            status('');
            /* หน้าต่างพิมพ์ของเบราว์เซอร์คือที่ที่ผู้ใช้เลือกเครื่องพิมพ์
               เราสร้างรายการนั้นเองไม่ได้ (ไม่มี API ให้อ่านเครื่องพิมพ์ในเครื่อง) */
            window.print();
        });
        foot.appendChild(bSys);

        var bBt = el('button', 'mnr-btn ghost lg',
            '<svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor"' +
            ' stroke-width="2" stroke-linecap="round" stroke-linejoin="round">' +
            '<path d="M7 7l10 10-5 5V2l5 5L7 17"/></svg><span>เครื่องพิมพ์บลูทูธ</span>');
        bBt.type = 'button';
        if (!btSupported()) {
            bBt.disabled = true;
            bBt.title = 'เบราว์เซอร์นี้ไม่รองรับ Web Bluetooth (iPhone/iPad ใช้ไม่ได้)';
        } else {
            var last = localStorage.getItem(LS_DEV);
            if (last) bBt.title = 'เครื่องล่าสุด: ' + last;
        }
        bBt.addEventListener('click', function () {
            M.busy(bBt, true, 'กำลังพิมพ์…');
            printBluetooth(D, function (t) { status(t); }).then(function () {
                status('ส่งเข้าเครื่องพิมพ์แล้ว', 'ok');
                M.toast('พิมพ์แล้ว', 'ok');
            })['catch'](function (e) {
                /* ผู้ใช้กดยกเลิกในหน้าต่างเลือกอุปกรณ์ ไม่ใช่ความผิดพลาด */
                if (e && (e.name === 'NotFoundError' || /cancel/i.test(e.message || ''))) {
                    status('');
                    return;
                }
                status(e.message || String(e), 'err');
            }).then(function () {
                M.busy(bBt, false);
            });
        });
        foot.appendChild(bBt);

        var bClose = el('button', 'mnr-btn ghost lg close', '<span>ปิด</span>');
        bClose.type = 'button';
        bClose.addEventListener('click', close);
        foot.appendChild(bClose);

        card.appendChild(foot);

        card.querySelector('.slip-head .x').addEventListener('click', close);
        host.addEventListener('click', function (e) { if (e.target === host) close(); });
        document.addEventListener('keydown', function esc(e) {
            if (e.key === 'Escape') { close(); document.removeEventListener('keydown', esc); }
        });

        document.body.appendChild(host);
        document.body.classList.add('slip-open');
    };

    /* เปิดให้หน้าอื่นเรียกใช้สร้างข้อความดิบได้ เช่นหน้า Monitor */
    S.escpos = buildEscPos;
    S.html = function (d) { return buildHtml(norm(d)); };
})();
