/* ============================================================================
   MnR_Rules.js — กฎการคีย์ EOR ตามคู่มือ "ONE MNR Tariff & การคีย์ SOL — LCS"
   ============================================================================

   ที่มา: Dev\คู่มือ ONE MNR Tariff _ การคีย์ SOL.pdf (Dec 5, 2026 · Karn.Thicha)
   เก็บเฉพาะกฎที่ "ตรวจด้วยข้อมูลในฟอร์มได้จริง" กฎที่ต้องดูรูปถ่ายหรือใบเขียน
   ของเซอร์เวย์ไม่ได้อยู่ในนี้ เพราะระบบไม่มีทางรู้

   แบ่งความรุนแรง 2 ระดับ และแบ่งด้วยเกณฑ์เดียว:
     error = ONE ตีกลับแน่ ๆ หรือผิดโครงสร้างรหัส  → กันไม่ให้บันทึก
     warn  = น่าจะผิด แต่มีข้อยกเว้นที่ระบบไม่รู้    → เตือนแล้วให้คนตัดสิน

   ⚠ ห้ามเลื่อน warn ขึ้นเป็น error ถ้าไม่แน่ใจ 100%
     ใบที่คีย์ถูกแล้วแต่ถูกบล็อกเพราะกฎที่เราเดาเอง แพงกว่าใบที่ถูกตีกลับ
     เพราะคนคีย์จะติดอยู่กับที่และไม่มีทางผ่านไปได้เลย
   ========================================================================== */
(function () {
    'use strict';

    var M = window.MnR;
    var R = {};
    M.rules = R;

    /* ---------------------------------------------------------------
       ตาราง Component → Part  (คู่มือข้อ 8)
       ใช้ตรวจว่า Part ที่เลือกตรงกับ Component หรือเปล่า
       --------------------------------------------------------------- */
    var PART_OF = {};
    (function () {
        var map = {
            'Door': 'DSB DST DSH DSC GTA GRS HGA HGP DHC DHR LBR LBL LBC LBH LBN LBB LBG DPL',
            'Panel': 'PAA PIP',
            'Floor': 'FPP FPB',
            'Rail & Post': 'RLA HEP RCK RCG CPA CFG CPJ',
            'Under': 'CMA RTL FLT',
            'Marking': 'MSD MSN MMI MST',
            'Miscellaneous': 'HWR MCO',
            'Cargo secure': 'LSR LSB',
            'Vent': 'VRA'
        };
        for (var k in map) {
            if (!Object.prototype.hasOwnProperty.call(map, k)) continue;
            map[k].split(/\s+/).forEach(function (c) { PART_OF[c] = k; });
        }
    })();

    /* ชั่วโมงที่ถือว่า "ลด 10% แล้ว" (คู่มือข้อ 2)
       เต็ม  0.25 0.50 0.75 1.00 1.25 1.50 2.00 2.50
       ลดแล้ว 0.23 0.45 0.68 0.90 1.13 1.35 1.80 2.25 */
    var CUT10 = { 0.23: 1, 0.45: 1, 0.68: 1, 0.9: 1, 1.13: 1, 1.35: 1, 1.8: 1, 2.25: 1 };

    /* Component ที่คู่มือระบุว่า "ไม่ลด -10%" (ข้อ 2 บรรทัดสุดท้าย) */
    var NO_CUT_CMP = { CPA: 1, CFG: 1, CPJ: 1, RLA: 1, HEP: 1, CMA: 1, MSD: 1, HWR: 1, LSR: 1 };

    /* ──────────────────────────────────────────────────────────────
       บรรทัดนี้อยู่ "กลุ่มที่ต้องลด -10%" ไหน (คู่มือข้อ 2)

         FPP-RPSN  Floorboard FPP ที่ซ่อมด้วย RP หรือ SN
         PAA-PT    Panel PAA ที่ซ่อมด้วย PT
         DOOR      อุปกรณ์ประตูหมวด 9 — นับรวมทุก Component ในตู้เป็นกลุ่มเดียว
                   ("DSB นับรวมทุก Component ในต้ ู" ในคู่มือ)

       ⚠ ต้องจับกลุ่มด้วย Component + วิธีซ่อม ไม่ใช่ Component อย่างเดียว
         ตู้ใบหนึ่งมี FPP BR SN (ลด) กับ FPP GD SD (ไม่ลด) อยู่ด้วยกันได้
         ถ้าเหมารวมทั้ง FPP เป็นกลุ่มเดียว บรรทัด SD จะทำให้ทั้งกลุ่ม
         หลุดเงื่อนไข แล้วบรรทัดที่ต้องลดจริง ๆ ไม่ถูกตรวจและไม่ถูกเรียง
       ────────────────────────────────────────────────────────────── */
    function cutGroup(ln) {
        var cmp = up(ln.CompCode);
        var rpr = up(ln.RepairCode);
        if (!cmp || NO_CUT_CMP[cmp]) return '';
        if (cmp === 'FPP') return (rpr === 'RP' || rpr === 'SN') ? 'FPP-RPSN' : '';
        if (cmp === 'PAA') return (rpr === 'PT') ? 'PAA-PT' : '';
        if (DOOR_ACC[cmp]) return 'DOOR';
        return '';
    }
    R.cutGroup = cutGroup;

    /* หมวด 9 = อุปกรณ์ประตู ที่เข้าเกณฑ์ลด -10% */
    var DOOR_ACC = {
        DSB: 1, DST: 1, DSH: 1, DSC: 1, GTA: 1, GRS: 1, HGA: 1, HGP: 1,
        LBR: 1, LBL: 1, LBC: 1, LBN: 1, DHC: 1, DHR: 1
    };

    /* รายการที่คู่มือบอกว่า "รออนุมัติ" — คีย์ได้แต่ต้องรู้ตัว (ข้อ 6) */
    var PENDING_APPROVAL = [
        { cmp: 'LSR', dmg: 'DB', rpr: 'RM', note: 'LSR DB RM (5.28)' },
        { cmp: 'LSR', dmg: 'BT', rpr: 'GS', note: 'LSR BT GS (6.37)' },
        { cmp: 'MMI', rpr: 'WD', note: 'MMI WD' },
        { cmp: 'DHC', dmg: 'BT', rpr: 'GS', note: 'DHC BT GS (ใช้ 9.51)' }
    ];

    function up(s) { return String(s == null ? '' : s).trim().toUpperCase(); }

    /* ──────────────────────────────────────────────────────────────
       กุญแจระบุว่า "เป็นแผลเดียวกัน" — ใช้หาบรรทัดซ้ำ

       ไม่รวม Hour / Material เข้าในกุญแจโดยตั้งใจ
       บรรทัดที่คีย์ซ้ำมักมีชั่วโมงหรือค่าวัสดุต่างกันนิดหน่อย (พิมพ์ผิด
       หรือเผลอใส่ค่าหลัง -10% ในบรรทัดที่ไม่ควรลด) ถ้าเอาสองค่านั้นมา
       เป็นกุญแจด้วย ของที่ซ้ำจริงจะหลุดการตรวจไปหมด

       ไม่รวม Qty เพราะแผลเดียวกันที่คีย์ซ้ำสองบรรทัด ควรรวมเป็น Qty เดียว
       ────────────────────────────────────────────────────────────── */
    function dupKey(ln) {
        return [
            up(ln.LocationCode), up(ln.CompCode), up(ln.DamageCode),
            up(ln.RepairCode), num(ln.Lenght), num(ln.Width)
        ].join('|');
    }
    R.dupKey = dupKey;

    /* Component ที่คู่มืออนุญาตให้ซ้ำตำแหน่งเดิมได้
       ข้อ 9: "GRS ตำแหน่งเดียวกันแยกบรรทัดตามใบเซอร์เวย์ได้"
       ตัวนี้จึงเตือนอย่างเดียว ไม่บล็อก */
    var DUP_OK = { GRS: 1 };
    R.dupAllowed = function (cmp) { return !!DUP_OK[up(cmp)]; };
    function num(v) { return Number(v) || 0; }

    /* แปลงความยาวเป็นมิลลิเมตร — ตารางในคู่มือใช้ทั้ง ซม. และ มม. ปนกัน
       ถ้าเทียบโดยไม่แปลงหน่วย กฎความยาวจะผิดทั้งหมดแบบเงียบ ๆ */
    function toMm(v, uom) {
        var n = num(v);
        switch (up(uom)) {
            case 'CMT': return n * 10;
            case 'MTR': return n * 1000;
            case 'FOT': return n * 304.8;
            case 'INH': return n * 25.4;
            default: return n;          /* MMT หรือไม่ระบุ = มิลลิเมตรอยู่แล้ว */
        }
    }

    function add(out, level, lineNo, msg, how) {
        out.push({ level: level, line: lineNo, msg: msg, how: how || '' });
    }

    /* ======================================================================
       ตรวจทั้งใบ
       head  = ค่าจากฟอร์ม { cat, con, conPrefix, note, remark, ... }
       lines = อาร์เรย์บรรทัดซ่อม
       total = ยอดรวมทั้งใบ
       คืน [{level, line, msg, how}]  line = 0 คือเรื่องของหัวใบ
       ====================================================================== */
    R.check = function (head, lines, total) {
        var out = [];
        head = head || {};
        lines = lines || [];

        headRules(out, head, lines, total);
        for (var i = 0; i < lines.length; i++) lineRules(out, lines[i], i + 1);
        crossRules(out, lines);

        /* เรียงให้ error ขึ้นก่อน แล้วค่อยไล่ตามเลขบรรทัด
           คนอ่านต้องเห็นของที่บล็อกการบันทึกก่อนเสมอ */
        out.sort(function (a, b) {
            if (a.level !== b.level) return a.level === 'error' ? -1 : 1;
            return a.line - b.line;
        });
        return out;
    };

    /* ---------------------------------------------------------------
       หัวใบ
       --------------------------------------------------------------- */
    function headRules(out, h, lines, total) {
        /* ข้อ 9 — EOR Category = RG-BOX ทุกตู้ */
        if (h.cat && up(h.cat).indexOf('RG') !== 0) {
            add(out, 'warn', 0,
                'Category เป็น "' + h.cat + '" — คู่มือกำหนด RG-BOX ทุกตู้',
                'เปลี่ยน Category เป็น RG-Box');
        }

        /* ข้อ 1 — ยอดเกิน 6,500 ต้องใส่ Note "RG-BOX Heavy damage" */
        var tot = num(total);
        if (tot > 6500) {
            var txt = up(h.note) + ' ' + up(h.remark);
            if (txt.indexOf('HEAVY DAMAGE') < 0) {
                add(out, 'warn', 0,
                    'ยอดรวม ' + M.n2(tot) + ' เกิน 6,500 — ต้องมี Note "RG-BOX Heavy damage"',
                    'พิมพ์ RG-BOX Heavy damage ลงช่อง Note');
            }
        }

        /* ข้อ 8 — ONEN / ONEH ต้องคีย์เป็น ONEU */
        var pfx = up(h.conPrefix || (h.con || '').substring(0, 4));
        if (pfx === 'ONEN' || pfx === 'ONEH') {
            add(out, 'error', 0,
                'ตัวอักษรหน้าเลขตู้เป็น ' + pfx + ' — คู่มือให้คีย์เป็น ONEU',
                'แก้เป็น ONEU');
        }

        /* ข้อ 7 — REPO FROM DG ต้องมี Note DG WARE HOUSE */
        var gi = up(h.ginType);
        if (gi.indexOf('CONSIGNEE') >= 0 && up(h.note).indexOf('DG') >= 0 === false) {
            /* ไม่เตือน — ระบบไม่รู้ว่าลูกค้าเป็น REPO FROM DG หรือลูกค้าทั่วไป
               ข้อมูลนั้นอยู่ที่ชื่อลูกค้าใน KRCMS ซึ่งหน้านี้ไม่ได้ดึงมา */
        }
    }

    /* ---------------------------------------------------------------
       รายบรรทัด
       --------------------------------------------------------------- */
    function lineRules(out, ln, no) {
        var loc = up(ln.LocationCode);
        var cmp = up(ln.CompCode);
        var dmg = up(ln.DamageCode);
        var rpr = up(ln.RepairCode);
        var typ = up(ln.DamageType);
        var part = String(ln.PartName || '').trim();
        var hrs = num(ln.Manhours);
        var lenMm = toMm(ln.Lenght, ln.UnitOfMeasure);
        var widMm = toMm(ln.Width, ln.UnitOfMeasure);

        /* ---- ข้อ 8: Damage → Type ----
           CO = W/T · IR = I/R · อื่น ๆ = DMG
           เป็นกฎตายตัวที่ไม่มีข้อยกเว้นในคู่มือ จึงเป็น error */
        if (dmg) {
            var want = (dmg === 'CO') ? 'W/T' : (dmg === 'IR') ? 'I/R' : 'DMG';
            if (typ && typ !== want) {
                add(out, 'error', no,
                    'Damage ' + dmg + ' ต้องใช้ Type ' + want + ' แต่คีย์ ' + typ,
                    'เปลี่ยน Type เป็น ' + want);
            }
        }

        /* ---- ข้อ 8: Part ต้องตรงกับ Component ---- */
        if (cmp && PART_OF[cmp] && part && part !== PART_OF[cmp]) {
            add(out, 'error', no,
                'Component ' + cmp + ' อยู่ใต้ Part "' + PART_OF[cmp] +
                '" แต่เลือก "' + part + '"',
                'เปลี่ยน Part เป็น ' + PART_OF[cmp]);
        }

        /* ---- ข้อ 8: Location บังคับเฉพาะ Component ---- */
        if (cmp === 'MCO' && loc && loc !== 'EXXX') {
            add(out, 'error', no, 'MCO ต้องใช้ Location EXXX เท่านั้น (คีย์ ' + loc + ')',
                'แก้ Location เป็น EXXX');
        }
        if (cmp === 'PIP' && loc && loc !== 'IXXX') {
            add(out, 'error', no, 'PIP ต้องใช้ Location IXXX (คีย์ ' + loc + ')',
                'แก้ Location เป็น IXXX');
        }
        if (cmp === 'RCK' && loc && ['DG2N', 'DG3N', 'DH2N', 'DH3N'].indexOf(loc) < 0) {
            add(out, 'error', no,
                'RCK ใช้ได้เฉพาะ DG2N · DG3N · DH2N · DH3N (คีย์ ' + loc + ')', '');
        }
        if ((cmp === 'HEP' || cmp === 'RCG') && loc &&
            loc.indexOf('TL') !== 0 && loc.indexOf('TR') !== 0) {
            add(out, 'error', no,
                cmp + ' ต้องขึ้นต้นด้วย TL หรือ TR (คีย์ ' + loc + ')', '');
        }
        if (cmp === 'CPJ' && loc && !/^D[TXB][14]/.test(loc)) {
            add(out, 'error', no,
                'CPJ ต้องเป็น D + T/X/B + 1 หรือ 4 เช่น DB4N (คีย์ ' + loc + ')', '');
        }
        /* DH / DG ใช้ได้เฉพาะ 1N-4N */
        if (/^(DH|DG)/.test(loc) && !/^(DH|DG)[1-4]N$/.test(loc)) {
            add(out, 'error', no,
                'Location ' + loc + ' ไม่ถูกต้อง — DH/DG ใช้ได้เฉพาะ DH1N–DH4N และ DG1N–DG4N', '');
        }

        /* ---- ข้อ 8: แก้รหัสจากลายมือ ---- */
        if (cmp === 'PAA' && rpr === 'PT' && lenMm >= 2400 && widMm >= 1200) {
            add(out, 'error', no,
                'PAA แผ่นเต็ม 240×120 ซม. ต้องใช้ Repair RP (ห้าม PT)',
                'เปลี่ยน Repair เป็น RP');
        }
        if (cmp === 'GRS' && lenMm >= 1200 && rpr === 'SN') {
            add(out, 'warn', no,
                'GRS ยาว ' + (lenMm / 10) + ' ซม. (≥120) คู่มือให้ใช้ Repair RP',
                'เปลี่ยน Repair เป็น RP');
        }
        if (cmp === 'MCO' && rpr === 'RM') {
            add(out, 'warn', no, 'MCO ... RM คู่มือให้คีย์เป็น MV', 'เปลี่ยน Repair เป็น MV');
        }
        if (cmp === 'GPS') {
            add(out, 'warn', no, 'GPS คู่มือให้คีย์เป็น GRS', 'เปลี่ยน Component เป็น GRS');
        }
        if (cmp === 'PAA' && dmg === 'BN' && rpr === 'GS') {
            add(out, 'warn', no, 'PAA BN GS คู่มือให้คีย์ Damage เป็น BW',
                'เปลี่ยน Damage เป็น BW');
        }
        if (['MO', 'XW', 'GMO'].indexOf(rpr) >= 0) {
            add(out, 'warn', no, 'Repair ' + rpr + ' คู่มือให้คีย์เป็น WD',
                'เปลี่ยน Repair เป็น WD');
        }
        /* MSN ใช้ได้เฉพาะชุดเต็ม 11 ตัว (10.27) นอกนั้นเป็น MSD */
        if (cmp === 'MSN' && num(ln.RepeatQty) !== 11) {
            add(out, 'warn', no,
                'MSN ใช้ได้เฉพาะชุดเต็ม 11 ตัว (คีย์ Qty ' + num(ln.RepeatQty) + ')',
                'ถ้าไม่ครบ 11 ตัว ให้คีย์เป็น MSD');
        }

        /* ---- ข้อ 1: ชั่วโมงทศนิยมไม่เกิน 2 ตำแหน่ง ---- */
        if (hrs > 0 && Math.abs(hrs * 100 - Math.round(hrs * 100)) > 1e-9) {
            add(out, 'error', no,
                'ชั่วโมง ' + hrs + ' มีทศนิยมเกิน 2 ตำแหน่ง',
                'ปัดขึ้นเป็น ' + (Math.ceil(hrs * 100) / 100).toFixed(2));
        }

        /* ---- ข้อ 1: Account Party T ให้คีย์เป็น O ---- */
        if (up(ln.Party) === 'T') {
            add(out, 'warn', no, 'Account เป็น T — คู่มือให้คีย์เป็น O ไว้ก่อน รอสายเรือพิจารณา',
                'เปลี่ยน Account เป็น O (Owner)');
        }

        /* ---- ข้อ 6: รายการที่ยังรออนุมัติจาก ONE ---- */
        for (var i = 0; i < PENDING_APPROVAL.length; i++) {
            var p = PENDING_APPROVAL[i];
            if (p.cmp !== cmp) continue;
            if (p.dmg && p.dmg !== dmg) continue;
            if (p.rpr && p.rpr !== rpr) continue;
            add(out, 'warn', no, p.note + ' — รายการนี้ยังรอ ONE อนุมัติ',
                'คีย์ได้ แต่ควรแจ้งผู้ดูแลก่อนส่ง');
            break;
        }

        /* ---- ข้อ 9: NR = คีย์ไว้แต่ Hour 0 Material 0 ----
           ไม่ใช่ข้อผิดพลาด แค่ย้ำว่าห้ามลบบรรทัดทิ้ง */
        if (hrs === 0 && num(ln.Material) === 0) {
            add(out, 'warn', no, 'บรรทัดนี้ไม่มีทั้งชั่วโมงและค่าวัสดุ',
                'ถ้าเป็น NR (ไม่ต้องซ่อม) ถูกต้องแล้ว — ห้ามลบบรรทัดทิ้ง');
        }
    }

    /* ---------------------------------------------------------------
       กฎที่ต้องดูหลายบรรทัดพร้อมกัน
       --------------------------------------------------------------- */
    function crossRules(out, lines) {
        /* ---- บรรทัดซ้ำ ----
           แผลเดียวกัน ตำแหน่งเดียวกัน ขนาดเดียวกัน ไม่ควรมีสองบรรทัด
           ถ้าเป็นแผลเดียวกันหลายจุด ให้ใช้ Qty แทนการคีย์ซ้ำ
           ONE นับยอดจากทุกบรรทัด ใบที่ซ้ำจึงเก็บเงินเกินและถูกตีกลับ */
        var seen = {};
        lines.forEach(function (ln, i) {
            var cmp = up(ln.CompCode);
            if (!cmp || !up(ln.LocationCode)) return;
            var k = dupKey(ln);
            if (seen[k] == null) { seen[k] = i + 1; return; }

            var first = seen[k];
            var same = cmp + ' ' + up(ln.DamageCode) + '/' + up(ln.RepairCode) +
                       ' ที่ ' + up(ln.LocationCode);
            if (DUP_OK[cmp]) {
                add(out, 'warn', i + 1,
                    'ซ้ำกับบรรทัด ' + first + ' — ' + same,
                    'GRS ตำแหน่งเดียวกันแยกบรรทัดได้ตามใบเซอร์เวย์ ' +
                    'ถ้าไม่ใช่คนละแผล ให้รวมเป็นบรรทัดเดียว');
            } else {
                add(out, 'error', i + 1,
                    'บรรทัดซ้ำกับบรรทัด ' + first + ' — ' + same +
                    ' ขนาด ' + num(ln.Lenght) + '×' + num(ln.Width),
                    'ลบบรรทัดนี้ทิ้ง หรือถ้าเป็นคนละแผล ให้แก้ตำแหน่ง/ขนาดให้ต่างกัน ' +
                    'ถ้าเป็นแผลเดียวกันหลายจุด ให้ใช้ Qty แทน');
            }
        });

        var byCmp = {};      /* Component -> [เลขบรรทัด] สำหรับกฎ -10% */
        var paaWd = {};      /* ด้าน -> [เลขบรรทัด]      สำหรับ PAA WD */
        var msdLoc = {};     /* Location -> [เลขบรรทัด]  สำหรับ MSD */
        var cmaIt = {};      /* Location -> [เลขบรรทัด]  สำหรับ CMA IT */

        lines.forEach(function (ln, i) {
            var no = i + 1;
            var cmp = up(ln.CompCode);
            var rpr = up(ln.RepairCode);
            var loc = up(ln.LocationCode);
            if (!cmp) return;

            var grp = cutGroup(ln);
            if (grp) (byCmp[grp] = byCmp[grp] || []).push({ no: no, hrs: num(ln.Manhours), rpr: rpr });

            if (cmp === 'PAA' && (rpr === 'WD' || rpr === 'GW') && loc) {
                var side = loc.charAt(0);
                (paaWd[side] = paaWd[side] || []).push(no);
            }
            if (cmp === 'MSD' && loc) (msdLoc[loc] = msdLoc[loc] || []).push(no);
            if (cmp === 'CMA' && rpr === 'IT' && loc) (cmaIt[loc] = cmaIt[loc] || []).push(no);
        });

        /* ข้อ 2 — กลุ่มเดียวกันตั้งแต่บรรทัดที่สอง ต้องลดชั่วโมง 10%
           จับกลุ่มด้วย Component + วิธีซ่อม (ดูหมายเหตุที่ cutGroup) */
        for (var cmp in byCmp) {
            if (!Object.prototype.hasOwnProperty.call(byCmp, cmp)) continue;
            var rows = byCmp[cmp];
            if (rows.length < 2) continue;

            /* บรรทัดที่ชั่วโมงสูงสุดได้เต็ม ที่เหลือต้องลด */
            var max = Math.max.apply(null, rows.map(function (r) { return r.hrs; }));
            var gotFull = false;
            rows.forEach(function (r) {
                if (!gotFull && r.hrs === max) { gotFull = true; return; }
                if (r.hrs > 0 && !CUT10[Math.round(r.hrs * 100) / 100]) {
                    add(out, 'warn', r.no,
                        'รายการกลุ่มเดียวกันซ้ำหลายบรรทัด — บรรทัดนี้ควรลดชั่วโมง 10%',
                        'ชั่วโมงหลังลด: 0.25→0.23 · 0.50→0.45 · 0.75→0.68 · 1.00→0.90 · ' +
                        '1.25→1.13 · 1.50→1.35 · 2.00→1.80 · 2.50→2.25');
                }
            });
        }

        /* ข้อ 3 — PAA WD/GW เหมาต่อด้าน ด้านเดียวกันต้องรวมเป็นบรรทัดเดียว */
        for (var side in paaWd) {
            if (!Object.prototype.hasOwnProperty.call(paaWd, side)) continue;
            if (paaWd[side].length > 1) {
                add(out, 'warn', paaWd[side][1],
                    'PAA WD/GW ด้าน ' + side + ' มี ' + paaWd[side].length +
                    ' บรรทัด (บรรทัด ' + paaWd[side].join(', ') + ')',
                    'ด้านเดียวกันรวมเป็น 1 บรรทัด แล้วใส่ Qty = จำนวนจุดรวม');
            }
        }

        /* ข้อ 8 — MSD 1 บรรทัดต่อ 1 Location */
        for (var L in msdLoc) {
            if (!Object.prototype.hasOwnProperty.call(msdLoc, L)) continue;
            if (msdLoc[L].length > 1) {
                add(out, 'error', msdLoc[L][1],
                    'MSD ที่ Location ' + L + ' มี ' + msdLoc[L].length + ' บรรทัด',
                    'MSD ต้องมี 1 บรรทัดต่อ 1 Location เท่านั้น');
            }
        }

        /* ข้อ 9 — CMA IT หลายบรรทัดใน Location เดียว ต้องยืนยันก่อนคีย์ */
        for (var L2 in cmaIt) {
            if (!Object.prototype.hasOwnProperty.call(cmaIt, L2)) continue;
            if (cmaIt[L2].length > 1) {
                add(out, 'warn', cmaIt[L2][1],
                    'CMA IT ที่ Location ' + L2 + ' มีหลายบรรทัด',
                    'ถ้าความยาวรวมเกินความยาวคาน ต้องยืนยันกับผู้ดูแลก่อนคีย์');
            }
        }
    }

    /* ======================================================================
       ลำดับบรรทัดก่อนส่ง — คู่มือข้อ 2 บรรทัดสุดท้าย

         "ลำดับบรรทัดในตู้: กลุ่มที่มีการลดขึ้นก่อน เรียงตามชั่วโมงรวมของกลุ่ม
          ในกลุ่มบรรทัดได้เต็มอยู่บนสุด
          รายการไม่ลดอยู่ท้ายตามลำดับในใบงาน"

       แปลเป็นกฎที่รันได้
         1) แยกบรรทัดเป็น "กลุ่มที่ต้องลด -10%" กับ "ที่เหลือ"
         2) กลุ่มที่ต้องลด: เรียงกลุ่มตามชั่วโมงรวมจากมากไปน้อย
            ภายในกลุ่มเรียงชั่วโมงจากมากไปน้อย (ตัวมากสุด = ตัวที่ได้เต็ม)
         3) ที่เหลือต่อท้าย โดย "คงลำดับเดิมในใบงาน" ไม่เรียงใหม่
            ข้อนี้สำคัญ — คนตรวจถือใบเขียนมาเทียบทีละบรรทัด
            ถ้าสลับลำดับส่วนนี้ด้วย เขาจะไล่ไม่ตรงกับใบ

       คืนอาร์เรย์ของ "ดัชนีเดิม" เรียงตามลำดับใหม่
       ไม่แก้อาร์เรย์ที่ส่งเข้ามา ผู้เรียกเอาไปย้ายเองพร้อมของที่ผูกกับบรรทัด
       (เช่น รูปที่รออัปโหลด) จะได้ไม่หลุดไปผิดแถว
       ====================================================================== */
    R.sortOrder = function (lines) {
        lines = lines || [];

        /* จับกลุ่มด้วยเกณฑ์เดียวกับตอนตรวจกฎ — Component + วิธีซ่อม */
        var byGrp = {};
        lines.forEach(function (ln, i) {
            var g = cutGroup(ln);
            if (!g) return;
            (byGrp[g] = byGrp[g] || []).push(i);
        });

        var inGroup = {};        /* ดัชนี -> ชื่อกลุ่ม */
        var groups = [];
        for (var g in byGrp) {
            if (!Object.prototype.hasOwnProperty.call(byGrp, g)) continue;
            var idxs = byGrp[g];
            /* กลุ่มที่มีบรรทัดเดียวไม่มีการลด จึงไม่ต้องยกขึ้นก่อน */
            if (idxs.length < 2) continue;

            var hrs = 0;
            idxs.forEach(function (i) { hrs += num(lines[i].Manhours); inGroup[i] = g; });
            groups.push({ cmp: g, idxs: idxs, hrs: hrs });
        }

        /* กลุ่มเรียงตามชั่วโมงรวม มากไปน้อย — เท่ากันใช้ลำดับบรรทัดแรกตัดสิน
           เพื่อให้ผลการเรียงคงที่ ไม่สลับไปมาทุกครั้งที่กดซ้ำ */
        groups.sort(function (a, b) {
            if (b.hrs !== a.hrs) return b.hrs - a.hrs;
            return a.idxs[0] - b.idxs[0];
        });

        var order = [];
        groups.forEach(function (g) {
            var s = g.idxs.slice();
            s.sort(function (a, b) {
                var d = num(lines[b].Manhours) - num(lines[a].Manhours);
                if (d) return d;
                /* ชั่วโมงเท่ากัน บรรทัดที่ค่าวัสดุมากกว่าได้เต็ม (คู่มือข้อ 2) */
                var m = num(lines[b].Material) - num(lines[a].Material);
                if (m) return m;
                return a - b;
            });
            order = order.concat(s);
        });

        /* ที่เหลือ ตามลำดับเดิมในใบงาน */
        lines.forEach(function (ln, i) {
            if (inGroup[i] == null) order.push(i);
        });
        return order;
    };

    /* ลำดับปัจจุบันตรงกับที่ควรเป็นแล้วหรือยัง */
    R.isSorted = function (lines) {
        var o = R.sortOrder(lines);
        for (var i = 0; i < o.length; i++) if (o[i] !== i) return false;
        return true;
    };

    /* ======================================================================
       วาดผลการตรวจเป็น HTML
       ====================================================================== */
    R.render = function (found) {
        if (!found || !found.length) return '';
        var err = found.filter(function (f) { return f.level === 'error'; });
        var wrn = found.filter(function (f) { return f.level === 'warn'; });

        var h = '<div class="mnr-rules">';
        /* ไม่ใส่ที่มาของกฎไว้บนหัวแถบ — คนคีย์รู้อยู่แล้วว่าระบบตรวจตามคู่มือ
           บรรทัดนั้นกินที่โดยไม่ได้ช่วยให้แก้งานได้เร็วขึ้นเลย */
        h += '<div class="hd">' +
             (err.length ? '<span class="b e">' + err.length + ' ข้อที่ต้องแก้</span>' : '') +
             (wrn.length ? '<span class="b w">' + wrn.length + ' ข้อที่ควรตรวจ</span>' : '') +
             '</div>';
        found.forEach(function (f) {
            h += '<div class="it ' + f.level + '">' +
                 '<span class="ln">' + (f.line ? 'บรรทัด ' + f.line : 'หัวใบ') + '</span>' +
                 '<span class="tx">' + M.esc(f.msg) +
                 (f.how ? '<em>' + M.esc(f.how) + '</em>' : '') +
                 '</span></div>';
        });
        h += '</div>';
        return h;
    };

    R.hasError = function (found) {
        return (found || []).some(function (f) { return f.level === 'error'; });
    };
})();
