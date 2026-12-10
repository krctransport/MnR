/* ============================================================================
   MnR_Monitor.js — หน้า Monitor การส่ง EDI

   คำถามที่หน้านี้ต้องตอบได้ในการมองครั้งเดียว
     1) มีใบไหนค้างส่งอยู่   → ตารางคิวค้างส่ง เลือกแล้วกดสร้างไฟล์ได้ทันที
     2) ส่งไปแล้วเป็นยังไง    → KPI + แยกตามสถานะ
     3) มีอะไรพังหรือเปล่า    → ตารางปัญหาล่าสุดจาก MnR_EdiLog
   ไม่ใช้ library กราฟ — ใช้แถบ CSS ธรรมดา เพราะหน้านี้ต้องเปิดได้บนเน็ตลานตู้
   ============================================================================ */
(function () {
    'use strict';

    var M = window.MnR;
    var $ = function (id) { return document.getElementById(id); };
    var D = null;

    /* หัวหน้างานของ KRC เท่านั้นที่อนุมัติให้ซ่อมได้ — ฝั่งเซิร์ฟเวอร์ตรวจซ้ำอีกชั้น
       ตรงนี้แค่ตัดสินใจว่าจะโชว์ปุ่มกับช่องติ๊กไหม */
    var isSup = false;

    /* สถานะที่กำลังดูอยู่ — ตัดกับช่วงวันที่ด้านบนเป็นเงื่อนไขของตารางหลัก
       จำไว้ข้ามการเปิดหน้า เพราะแต่ละคนมีมุมที่ตัวเองดูประจำ
       คนออกไฟล์ดู "ค้างส่ง" ส่วนหัวหน้างานดู "ส่งแล้ว" */
    var LS_ST = 'mnr.mon.status';
    var ST = {
        PENDING: { th: 'ค้างส่ง', title: 'คิวค้างส่ง EDI', build: true, confirm: false },
        SENT: { th: 'ส่งแล้ว', title: 'ใบที่ส่ง EDI แล้ว', build: false, confirm: false },
        /* ใบร่างเลือกได้หลายใบเพื่อยืนยันเข้าคิวส่ง EDI พร้อมกัน
           แต่สร้างไฟล์ตรงจากตรงนี้ไม่ได้ ต้องผ่านการตรวจก่อนเสมอ */
        DRAFT: { th: 'ร่าง', title: 'ใบร่าง (ยังคีย์ไม่เสร็จ)', build: false, confirm: true },
        ALL: { th: 'ทั้งหมด', title: 'EOR', build: false, confirm: false }
    };

    /* การเรียงคอลัมน์ — เรียงฝั่งเบราว์เซอร์จากข้อมูลที่โหลดมาแล้ว
       กดหัวคอลัมน์เดิมซ้ำเพื่อสลับขึ้น/ลง */
    /* ผู้รับเหมาที่เลือกกรองอยู่ — ว่าง = ดูทุกราย
       มีผลเฉพาะคนของ KRC ฝั่งเซิร์ฟเวอร์เมินค่านี้ทั้งหมดถ้าเป็นผู้รับเหมา */
    var subSel = [];
    var sortKey = 'EstimateDate';
    var sortDir = -1;          /* 1 = น้อยไปมาก, -1 = มากไปน้อย */
    var curSt = ST[localStorage.getItem(LS_ST)] ? localStorage.getItem(LS_ST) : 'PENDING';

    function init() {
        /* ซ่อนเมนูที่เฉพาะ KRC เห็นได้ — ทำก่อนอย่างอื่นเสมอ
           ถ้าทำทีหลัง เมนูจะวาบขึ้นมาแล้วหายไป ซึ่งดูเหมือนระบบพัง
           นี่เป็นแค่การไม่รกตา การกันจริงอยู่ที่ api_mnr.ashx */
        M.applyScope().then(function (me) {
            isSup = !!(me && me.isSupervisor);
            paintPending();
        });
        setRange(30);
        paintStBtns();
        document.querySelectorAll('#stBtns [data-st]').forEach(function (b) {
            b.addEventListener('click', function () {
                curSt = this.getAttribute('data-st');
                localStorage.setItem(LS_ST, curSt);
                paintStBtns();
                load();
            });
        });
        $('btnReload').addEventListener('click', load);
        $('from').addEventListener('change', load);
        $('to').addEventListener('change', load);
        $('btnBuild').addEventListener('click', build);
        $('btnConfirm').addEventListener('click', confirmDrafts);
        $('btnApproveRepair').addEventListener('click', approveRepair);

        /* ---- เมนูเลือกผู้รับเหมา ---- */
        $('subBtn').addEventListener('click', function (e) {
            e.stopPropagation();
            var on = $('subPick').classList.toggle('open');
            this.setAttribute('aria-expanded', on ? 'true' : 'false');
        });
        /* คลิกในเมนูต้องไม่ปิดเมนู ไม่งั้นติ๊กได้ทีละอันแล้วเมนูหุบทุกครั้ง */
        $('subPop').addEventListener('click', function (e) { e.stopPropagation(); });
        /* คลิกที่อื่นในหน้า = ปิด */
        document.addEventListener('click', function () {
            $('subPick').classList.remove('open');
            $('subBtn').setAttribute('aria-expanded', 'false');
        });
        $('subPop').querySelector('[data-sub-all]').addEventListener('click', function () {
            subSel = (D && D.subOptions ? D.subOptions : []).map(function (x) { return x.SubCode; });
            paintSubPick();
            load();
        });
        $('subPop').querySelector('[data-sub-none]').addEventListener('click', function () {
            subSel = [];
            paintSubPick();
            load();
        });

        /* ค้นหา: หน่วง 350ms ไม่ยิง API ทุกตัวอักษรที่พิมพ์
           กด Enter ยิงทันทีโดยไม่ต้องรอ */
        var qt = null;
        $('q').addEventListener('input', function () {
            clearTimeout(qt);
            qt = setTimeout(load, 350);
        });
        $('q').addEventListener('keydown', function (e) {
            if (e.key === 'Enter') { clearTimeout(qt); load(); }
        });

        document.querySelectorAll('#pendTb thead [data-sort]').forEach(function (th) {
            th.addEventListener('click', function () {
                var k = this.getAttribute('data-sort');
                /* คอลัมน์เดิม = สลับทิศ, คอลัมน์ใหม่ = เริ่มจากน้อยไปมาก
                   ยกเว้นวันที่กับจำนวนเงิน ที่คนมองหา "ล่าสุด/มากสุด" ก่อน */
                if (sortKey === k) sortDir = -sortDir;
                else {
                    sortKey = k;
                    sortDir = (k === 'EstimateDate' || k === 'AmtTotal' ||
                               k === 'LineCount') ? -1 : 1;
                }
                paintPending();
            });
        });
        $('chkAll').addEventListener('change', function () {
            var on = this.checked;
            $('pendTb').querySelectorAll('tbody input[type="checkbox"]').forEach(function (c) {
                c.checked = on;
            });
            paintBuildBtn();
        });
        document.querySelectorAll('[data-range]').forEach(function (b) {
            b.addEventListener('click', function () {
                setRange(Number(this.getAttribute('data-range')));
                load();
            });
        });
        load();
    }

    /* ไฮไลต์ปุ่มที่เลือกอยู่ และติดจำนวนใบของแต่ละสถานะ
       จำนวนมาจากรอบโหลดล่าสุด ถ้ายังไม่เคยโหลดก็ปล่อยว่างไว้ ไม่ใส่ 0 หลอก */
    function paintStBtns() {
        var c = (D && D.statusCount) || null;
        document.querySelectorAll('#stBtns [data-st]').forEach(function (b) {
            var k = b.getAttribute('data-st');
            b.classList.toggle('active', k === curSt);
            var n = b.querySelector('b');
            if (n) n.textContent = (c && c[k] != null) ? '(' + M.n0(c[k]) + ')' : '';
        });
    }

    /* วาดรายการผู้รับเหมาให้ติ๊กเลือก พร้อมจำนวนใบของแต่ละราย
       ค่าว่าง ('') คือใบเก่าที่ยังไม่รู้เจ้าของ แสดงเป็น "(ไม่ระบุ)"
       ต้องมีในรายการ ไม่งั้นใบพวกนั้นจะหายไปเงียบ ๆ เมื่อกรอง */
    function paintSubPick() {
        var opts = (D && D.subOptions) ? D.subOptions : [];
        var box = $('subPick');
        if (!D || !D.isKrc) { box.classList.add('mnr-hide'); return; }
        box.classList.remove('mnr-hide');

        var h = '';
        if (!opts.length) {
            h = '<div class="em">ไม่มีข้อมูลในช่วงวันที่นี้</div>';
        } else {
            opts.forEach(function (o) {
                var code = o.SubCode || '';
                var on = subSel.indexOf(code) >= 0;
                h += '<label class="it"><input type="checkbox" data-sub="' + M.esc(code) + '"' +
                     (on ? ' checked' : '') + '>' +
                     '<span class="nm">' + M.esc(code || '(ไม่ระบุ)') + '</span>' +
                     '<span class="ct">' + M.n0(o.Cnt) + '</span></label>';
            });
        }
        $('subList').innerHTML = h;
        $('subList').querySelectorAll('[data-sub]').forEach(function (c) {
            c.addEventListener('change', function () {
                var v = this.getAttribute('data-sub');
                var i = subSel.indexOf(v);
                if (this.checked) { if (i < 0) subSel.push(v); }
                else if (i >= 0) { subSel.splice(i, 1); }
                paintSubBtn();
                load();
            });
        });
        paintSubBtn();
    }

    function paintSubBtn() {
        var t = !subSel.length ? 'ทั้งหมด'
              : subSel.length === 1 ? (subSel[0] || '(ไม่ระบุ)')
              : subSel.length + ' ราย';
        $('subBtnTx').textContent = t;
        $('subPick').classList.toggle('on', subSel.length > 0);
    }
    function setRange(days) {
        var to = new Date();
        var from = new Date();
        from.setDate(from.getDate() - days);
        $('from').value = M.ymd(from);
        $('to').value = M.ymd(to);
    }

    function load() {
        $('kpis').innerHTML = '<div class="mnr-load" style="grid-column:1/-1">' +
            '<span class="mnr-spin"></span>กำลังโหลด…</div>';
        M.api('monitor', {
            query: {
                from: $('from').value, to: $('to').value,
                status: curSt, q: $('q').value.trim(),
                subs: subSel.join(',')
            }
        })
            .then(function (d) {
                D = d;
                paintStBtns();
                paintSubPick();
                paintKpis();
                paintPending();
                paintBatches();
                paintByOp();
                paintByStatus();
                paintByDay();
                paintErrors();
                M.msg('topMsg', '', '');
            })
            .catch(function (e) {
                $('kpis').innerHTML = '';
                M.msg('topMsg', 'err', e.message);
            });
    }

    /* ======================================================================
       KPI
       ====================================================================== */
    function paintKpis() {
        var st = {};
        var total = 0, amt = 0;
        (D.byStatus || []).forEach(function (r) {
            var k = String(r.EdiStatus || 'NEW').toUpperCase();
            st[k] = Number(r.Cnt || 0);
            total += Number(r.Cnt || 0);
            amt += Number(r.Amt || 0);
        });
        var pend = (D.pending || []).length;
        var sent = (st.SENT || 0) + (st.ACK || 0);
        var rej = st.REJECT || 0;

        $('kpis').innerHTML =
            kpi('EORในช่วง', M.n0(total), 'ยอดรวม ' + M.n2(amt), '') +
            kpi('ค้างส่ง EDI', M.n0(pend), 'อนุมัติแล้วแต่ยังไม่ออกไฟล์', pend > 0 ? 'warn' : 'ok') +
            kpi('ส่งแล้ว', M.n0(sent), 'รวมที่สายเรือตอบรับ', 'ok') +
            kpi('ถูกตีกลับ', M.n0(rej), rej > 0 ? 'ต้องแก้แล้วส่งใหม่' : 'ไม่มี', rej > 0 ? 'danger' : '') +
            kpi('ยังไม่อนุมัติ', M.n0(st.NEW || 0), 'รอตรวจ', 'info') +
            kpi('ไฟล์ที่สร้าง', M.n0((D.batches || []).length), 'ล่าสุด 20 ไฟล์', '');
    }

    function kpi(lbl, val, sub, cls) {
        return '<div class="mnr-kpi ' + (cls || '') + '">' +
            '<div class="lbl">' + M.esc(lbl) + '</div>' +
            '<div class="val">' + val + '</div>' +
            '<div class="sub">' + M.esc(sub) + '</div></div>';
    }

    /* ======================================================================
       คิวค้างส่ง
       ====================================================================== */
    /* เรียงข้อมูลตามคอลัมน์ที่เลือก
       ตัวเลขเทียบเป็นตัวเลข ข้อความเทียบแบบไม่สนตัวพิมพ์
       ถ้าเทียบตัวเลขแบบข้อความ 9 จะมากกว่า 10 ซึ่งผิดและหายาก */
    var NUMCOL = { LineCount: 1, AmtTotal: 1 };

    function sortRows(rows) {
        var out = rows.slice();
        out.sort(function (a, b) {
            var x = a[sortKey], y = b[sortKey];
            if (NUMCOL[sortKey]) {
                x = Number(x) || 0; y = Number(y) || 0;
            } else {
                x = String(x == null ? '' : x).toLowerCase();
                y = String(y == null ? '' : y).toLowerCase();
            }
            if (x < y) return -sortDir;
            if (x > y) return sortDir;
            return 0;
        });
        return out;
    }

    function paintSortMarks() {
        document.querySelectorAll('#pendTb thead [data-sort]').forEach(function (th) {
            var k = th.getAttribute('data-sort');
            th.classList.toggle('sorted', k === sortKey);
            th.setAttribute('data-dir', k === sortKey ? (sortDir === 1 ? 'asc' : 'desc') : '');
        });
    }

    function paintPending() {
        var rows = sortRows(D.pending || []);
        var tb = $('pendTb').querySelector('tbody');
        var meta = ST[curSt] || ST.PENDING;

        $('pendTitle').textContent = meta.title;
        $('pendHint').textContent =
            (rows.length ? rows.length + ' ใบ' : '') +
            ' · ' + M.d($('from').value) + ' ถึง ' + M.d($('to').value) +
            (($('q').value.trim()) ? ' · ค้น "' + $('q').value.trim() + '"' : '');
        paintSortMarks();

        /* ช่องติ๊กมีความหมาย 2 กรณีเท่านั้น
             ค้างส่ง → เลือกเพื่อสร้างไฟล์ EDI
             ร่าง    → เลือกเพื่อยืนยันเข้าคิวส่ง
           สถานะอื่นเลือกไปก็ทำอะไรไม่ได้ ซ่อนช่องติ๊กดีกว่าปล่อยให้ติ๊ก
           แล้วค่อยเด้ง error ตอนกด */
        var canBuild = meta.build;
        var canConfirm = meta.confirm;
        /* หัวหน้างานติ๊กเลือกได้ทุกสถานะ เพราะการอนุมัติให้ซ่อมเกิดก่อน
           การส่ง EDI คนละจังหวะกัน ใบร่างที่ยังไม่ส่งก็อนุมัติให้เริ่มซ่อมได้ */
        var canApprove = !!isSup;
        var canPick = canBuild || canConfirm || canApprove;

        $('btnBuild').classList.toggle('mnr-hide', !canBuild);
        $('btnConfirm').classList.toggle('mnr-hide', !canConfirm);
        $('btnApproveRepair').classList.toggle('mnr-hide', !canApprove);
        /* ซ่อนแค่ตัวช่องติ๊ก ไม่ซ่อนทั้ง <th> — ถ้าซ่อนทั้งหลักหัวตารางจะ
           เหลือ 8 ช่องแต่แถวข้อมูลยังมี 9 ช่อง คอลัมน์จะเลื่อนผิดกันหมด */
        $('chkAll').style.display = canPick ? '' : 'none';
        $('chkAll').checked = false;

        if (!rows.length) {
            var why = curSt === 'PENDING'
                ? 'ไม่มีใบค้างส่งในช่วงวันที่นี้ — ใบที่อนุมัติแล้วออกไฟล์ EDI ครบ'
                : 'ไม่มีใบสถานะ "' + meta.th + '" ในช่วงวันที่นี้';
            tb.innerHTML = '<tr><td colspan="11"><div class="mnr-empty">' + why +
                '</div></td></tr>';
            paintBuildBtn();
            return;
        }

        var h = '';
        for (var i = 0; i < rows.length; i++) {
            var r = rows[i];
            var no = r.EstimateNo;
            h += '<tr class="mrow" data-row="' + M.esc(no) + '">' +
                '<td>' + (canPick
                    ? '<input type="checkbox" class="pk" style="width:22px;height:22px" ' +
                      'data-no="' + M.esc(no) + '" data-op="' +
                      M.esc(r.OperatorCode) + '" data-con="' +
                      M.esc(r.ContainerNo || '') + '" />'
                    : '') + '</td>' +
                /* ปุ่มกางอยู่ติดเลขใบ เพราะเลขใบคือสิ่งที่คนกดเข้าไปดูรายละเอียด
                   ใช้ปุ่มแยก ไม่ให้คลิกทั้งแถว เพราะแถวมีลิงก์กับช่องติ๊กอยู่แล้ว
                   คลิกทั้งแถวจะกางโดยไม่ตั้งใจทุกครั้งที่เล็งลิงก์พลาด */
                '<td class="mono">' +
                    '<button type="button" class="treebtn" data-exp="' + M.esc(no) + '" ' +
                        'aria-expanded="false" title="ดูรายการซ่อม">▸</button> ' +
                    '<a href="MnR_Entry.aspx?no=' + encodeURIComponent(no) + '">' +
                    M.esc(no) + '</a></td>' +
                '<td class="mono">' + M.esc(r.ContainerNo) + '</td>' +
                '<td>' + M.esc(r.OperatorCode) + '</td>' +
                /* ใบเก่าที่ยังไม่รู้เจ้าของแสดงเป็น "—" ไม่ใช่ช่องว่าง
                   ช่องว่างอ่านเหมือนลืมใส่ ขีดบอกว่ารู้แล้วว่าไม่มีข้อมูล */
                '<td>' + (r.SubCode ? M.esc(r.SubCode) : '<span style="opacity:.4">—</span>') + '</td>' +
                '<td>' + M.d(r.EstimateDate) + '</td>' +
                '<td class="n">' + M.n0(r.LineCount) + '</td>' +
                '<td class="n">' + M.n2(r.AmtTotal) + '</td>' +
                '<td>' + M.tag(r.EdiStatus) + '</td>' +
                '<td>' + repairCell(r) + '</td>' +
                '<td style="white-space:normal;max-width:300px">' + M.esc(r.EdiMessage || '') + '</td>' +
                '</tr>';
            /* แถวว่างรอรับรายละเอียด สร้างไว้เลยเพื่อให้ลำดับแถวคงที่
               ถ้าแทรกทีหลังตอนกด ตารางจะกระโดดและตำแหน่ง scroll เพี้ยน */
            h += '<tr class="subrow mnr-hide" data-sub="' + M.esc(no) + '">' +
                 '<td colspan="11"></td></tr>';
        }
        tb.innerHTML = h;
        tb.querySelectorAll('.pk').forEach(function (c) {
            c.addEventListener('change', paintBuildBtn);
        });
        tb.querySelectorAll('[data-exp]').forEach(function (b) {
            b.addEventListener('click', function () { toggleRow(this.getAttribute('data-exp')); });
        });
        paintBuildBtn();
    }

    /* ช่องอนุมัติซ่อม — บอกทั้งสถานะ คนอนุมัติ และวันที่ในช่องเดียว
       ถ้าแยกเป็นสามคอลัมน์ ตารางจะกว้างเกินจอโดยที่สองคอลัมน์ว่างเป็นส่วนใหญ่ */
    function repairCell(r) {
        if (!Number(r.RepairApproved)) {
            return '<span class="rap no">ยังไม่อนุมัติ</span>';
        }
        var who = (r.RepairApproveUser || '').trim();
        var when = M.d(r.RepairApproveDate);
        return '<span class="rap yes">อนุมัติแล้ว</span>' +
               (who || when
                   ? '<div class="rap-sub">' + M.esc(who) +
                     (when ? ' · ' + when : '') + '</div>'
                   : '');
    }

    /* ======================================================================
       กางดูรายการซ่อมของใบนั้น (tree node)

       โหลดตอนกดเท่านั้น และจำไว้ไม่โหลดซ้ำ
       ถ้าดึงมาพร้อมตารางหลักจะได้ข้อมูลหลายพันแถวที่คนดูจริงแค่ไม่กี่ใบ
       ====================================================================== */
    var lineCache = {};

    function toggleRow(no) {
        var sub = document.querySelector('tr.subrow[data-sub="' + cssq(no) + '"]');
        var btn = document.querySelector('[data-exp="' + cssq(no) + '"]');
        if (!sub || !btn) return;

        var open = sub.classList.contains('mnr-hide');
        sub.classList.toggle('mnr-hide', !open);
        btn.textContent = open ? '▾' : '▸';
        btn.setAttribute('aria-expanded', open ? 'true' : 'false');
        if (!open) return;

        var cell = sub.querySelector('td');
        /* จำ HTML ที่สร้างแล้ว ไม่ใช่แค่ข้อมูล — สร้างใหม่ทุกครั้งที่กางจะลง
           ทะเบียนรูปซ้ำเรื่อย ๆ ทั้งที่ชุดรูปเดิม */
        if (lineCache[no]) { cell.innerHTML = lineCache[no]; bindCams(cell); return; }

        cell.innerHTML = '<div class="mnr-load" style="padding:14px">' +
                         '<span class="mnr-spin"></span>กำลังโหลดรายการซ่อม…</div>';
        M.api('estimate.lines', { query: { no: no } }).then(function (d) {
            lineCache[no] = renderLines(d);
            cell.innerHTML = lineCache[no];
            bindCams(cell);
        })['catch'](function (e) {
            cell.innerHTML = '<div class="mnr-msg err" style="margin:10px">' +
                             M.esc(e.message) + '</div>';
        });
    }

    /* เลขใบมีแต่ A-Z 0-9 อยู่แล้ว แต่กันไว้เผื่อข้อมูลเก่าแปลก ๆ
       ไม่งั้น querySelector จะพังทั้งหน้าเพราะ selector ผิดรูป */
    function cssq(s) { return String(s).replace(/["\\]/g, '\\$&'); }

    function renderLines(d) {
        var L = d.lines || [];
        if (!L.length) {
            return '<div class="mnr-empty" style="margin:10px">ใบนี้ยังไม่มีรายการซ่อม</div>';
        }

        var h = '<div class="tree">';

        if ((d.boxPhotos || []).length) {
            h += '<div class="tree-box"><span class="k">รูปตู้ (CSC / หน้าตู้)</span>' +
                 camBtn(d.estimateNo, d.boxPhotos, d.estimateNo + '  ·  รูปตู้') + '</div>';
        }

        h += '<table class="tree-tb"><thead><tr>' +
             '<th>#</th><th>Location</th><th>Comp</th><th>Dmg</th><th>Rep</th>' +
             '<th>Type</th><th class="n">Qty</th><th class="n">L×W</th>' +
             '<th class="n">Hour</th><th class="n">ค่าแรง</th>' +
             '<th class="n">ค่าวัสดุ</th><th class="n">รวม</th><th>รูป</th>' +
             '</tr></thead><tbody>';

        L.forEach(function (x) {
            var dim = (Number(x.length) || Number(x.width))
                ? M.n0(x.length) + '×' + M.n0(x.width)
                : '<span style="opacity:.35">—</span>';
            h += '<tr>' +
                '<td class="n">' + x.seqNo + '</td>' +
                '<td class="mono">' + M.esc(x.location) + '</td>' +
                '<td class="mono"><strong>' + M.esc(x.comp) + '</strong></td>' +
                '<td class="mono">' + M.esc(x.damage) + '</td>' +
                '<td class="mono">' + M.esc(x.repair) + '</td>' +
                '<td>' + M.esc(x.type) + '</td>' +
                '<td class="n">' + M.n0(x.qty) + '</td>' +
                '<td class="n">' + dim + '</td>' +
                '<td class="n">' + Number(x.hours).toFixed(2) + '</td>' +
                '<td class="n">' + M.n2(x.labour) + '</td>' +
                '<td class="n">' + M.n2(x.material) + '</td>' +
                '<td class="n"><strong>' + M.n2(x.amount) + '</strong></td>' +
                '<td>' + camBtn(d.estimateNo, x.photos,
                    'แผลที่ ' + x.seqNo + '  ·  ' +
                    [x.location, x.comp, x.damage, x.repair].join(' ')) + '</td>' +
                '</tr>';
            if (x.note) {
                h += '<tr class="note"><td></td><td colspan="12">' + M.esc(x.note) + '</td></tr>';
            }
        });

        h += '</tbody><tfoot><tr>' +
             '<td colspan="8" class="lbl">รวมทั้งใบ</td>' +
             '<td class="n">' + Number(d.sumHours).toFixed(2) + '</td>' +
             '<td class="n">' + M.n2(d.sumLabour) + '</td>' +
             '<td class="n">' + M.n2(d.sumMaterial) + '</td>' +
             '<td class="n grand">' + M.n2(d.sumTotal) + '</td>' +
             '<td></td></tr></tfoot></table></div>';
        return h;
    }

    /* ชื่อพารามิเตอร์ต้องตรงกับที่ photo.view อ่าน (estimateNo/name)
       ถ้าไม่ตรง API จะตอบ JSON แจ้งข้อผิดพลาดกลับมาแทนไฟล์ภาพ
       แล้ว <img> จะกลายเป็นรูปแตกทั้งแถวโดยไม่บอกสาเหตุ */
    function photoSrc(estNo, name) {
        return 'api_mnr.ashx?op=photo.view&estimateNo=' + encodeURIComponent(estNo) +
               '&name=' + encodeURIComponent(name);
    }

    /* ปุ่มกล้องแทนรูปย่อ
       แผลหนึ่งมีรูปได้ 5-6 รูป หลายแถวรวมกันกลายเป็นกำแพงรูปที่บังตาราง
       จนอ่านราคาไม่ออก จึงบอกแค่ว่ามีกี่รูป กดแล้วค่อยเปิดดูทีละรูป
       รายการรูปเก็บไว้ในตัวแปร ไม่ฝังลง DOM เพราะชื่อไฟล์ยาวและมีหลายสิบชุด */
    var photoGroups = [];

    function camBtn(estNo, names, caption) {
        names = names || [];
        if (!names.length) {
            return '<span class="cam none" title="ยังไม่มีรูป">📷</span>';
        }
        var gid = photoGroups.length;
        photoGroups.push(names.map(function (n, i) {
            return {
                src: photoSrc(estNo, n),
                cap: caption + '  ·  ' + (i + 1) + '/' + names.length
            };
        }));
        return '<button type="button" class="cam" data-grp="' + gid + '" ' +
               'title="ดูรูป ' + names.length + ' รูป">' +
               '<span class="ic">📷</span><span class="ct">' + names.length + '</span>' +
               '</button>';
    }

    /* กดกล้องเพื่อเปิดดูเต็มจอ ใช้ lightbox ตัวเดียวกับหน้าคีย์
       (เลื่อนด้วยปุ่ม ‹ › ลูกศรซ้ายขวา หรือปัดนิ้วบนมือถือ) */
    function bindCams(scope) {
        scope.querySelectorAll('button.cam[data-grp]').forEach(function (b) {
            b.addEventListener('click', function () {
                var g = photoGroups[Number(this.getAttribute('data-grp'))];
                if (g && g.length) M.lightbox.open(g, 0);
            });
        });
    }

    function picked() {
        var out = [];
        $('pendTb').querySelectorAll('tbody .pk:checked').forEach(function (c) {
            out.push({
                no: c.getAttribute('data-no'),
                op: c.getAttribute('data-op'),
                con: c.getAttribute('data-con')
            });
        });
        return out;
    }

    function paintBuildBtn() {
        var p = picked();
        var btn = $('btnBuild');
        btn.disabled = p.length === 0;
        btn.textContent = p.length ? '⚡ สร้างไฟล์จาก ' + p.length + ' ใบ' : '⚡ สร้างไฟล์จากที่เลือก';

        var ab = $('btnApproveRepair');
        ab.disabled = p.length === 0;
        ab.textContent = p.length ? '🔨 อนุมัติให้ซ่อม ' + p.length + ' ตู้' : '🔨 อนุมัติให้ซ่อม';

        var cb = $('btnConfirm');
        cb.disabled = p.length === 0;
        cb.textContent = p.length ? '✔ ยืนยันส่ง EDI ' + p.length + ' ใบ' : '✔ ยืนยันส่ง EDI';
    }

    /* ======================================================================
       ยืนยันใบร่างหลายใบเข้าคิวส่ง EDI

       ฝั่งเซิร์ฟเวอร์ตรวจ 2 ชั้นก่อนปล่อยผ่าน
         1) ค่าที่ไฟล์ EDI บังคับ (รหัสซ่อม/ตำแหน่ง/ขนาด/หัวใบ)
         2) รูปครบทุกบรรทัด และมีรูปป้าย CSC
       ใบที่ไม่ผ่านจะไม่ถูกแตะต้อง และรายงานกลับมาว่าติดอะไร
       ตรงนี้แค่แสดงผลให้อ่านง่าย ไม่ตัดสินใจอะไรเอง — การตรวจซ้ำฝั่ง
       เบราว์เซอร์จะกลายเป็นกฎชุดที่สองที่หลุดจากกันเมื่อไหร่ก็ได้
       ====================================================================== */
    function confirmDrafts() {
        var p = picked();
        if (!p.length) return;

        M.confirm({
            icon: 'question',
            title: 'ยืนยันส่ง EDI',
            html: '<div style="text-align:left;line-height:1.8">' +
                'จะตรวจความครบถ้วนของ <b>' + p.length + '</b> ใบ ' +
                'แล้วส่งใบที่ผ่านเข้าคิวรอออกไฟล์ EDI<br>' +
                '<span style="font-size:13px;opacity:.8">' +
                'ใบที่ข้อมูลหรือรูปไม่ครบจะไม่ถูกเปลี่ยนสถานะ</span></div>',
            confirmButtonText: 'ตรวจและยืนยัน'
        }).then(function (ok) {
            if (!ok) return;
            M.busy($('btnConfirm'), true, 'กำลังตรวจ…');
            return M.api('estimate.confirm', {
                body: { estimateNos: p.map(function (x) { return x.no; }) }
            }).then(function (d) {
                showConfirmResult(d);
                load();
            })['catch'](function (e) {
                M.msg('topMsg', 'err', e.message);
            }).then(function () {
                M.busy($('btnConfirm'), false);
            });
        });
    }

    /* ======================================================================
       หัวหน้าอนุมัติให้ผู้รับเหมาลงมือซ่อม

       เป็นการอนุมัติให้ใช้เงิน จึงต้องเห็นยอดรวมก่อนกด ไม่ใช่กดจากเลขใบอย่างเดียว
       และเก็บชื่อคนอนุมัติกับวันที่ไว้เสมอ
       ====================================================================== */
    function approveRepair() {
        var p = picked();
        if (!p.length) return;

        /* ยอดรวมของที่เลือก — หยิบจากข้อมูลที่โหลดมาแล้ว ไม่ต้องถามเซิร์ฟเวอร์ซ้ำ */
        var total = 0, already = 0;
        var byNo = {};
        (D.pending || []).forEach(function (r) { byNo[r.EstimateNo] = r; });
        p.forEach(function (x) {
            var r = byNo[x.no];
            if (!r) return;
            total += Number(r.AmtTotal) || 0;
            if (Number(r.RepairApproved)) already++;
        });

        var list = p.slice(0, 8).map(function (x) {
            return '<div style="display:flex;justify-content:space-between;gap:10px">' +
                   '<span>' + M.esc(x.con || x.no) + '</span><span class="mono">' +
                   M.n2((byNo[x.no] || {}).AmtTotal || 0) + '</span></div>';
        }).join('');
        if (p.length > 8) list += '<div style="opacity:.6">… อีก ' + (p.length - 8) + ' ตู้</div>';

        M.confirm({
            icon: 'question',
            title: 'อนุมัติให้ซ่อม',
            html: '<div style="text-align:left;line-height:1.75">' +
                    '<div style="font-size:13px;margin-bottom:8px">' + list + '</div>' +
                    '<div style="border-top:1px solid #e2e8f0;padding-top:8px;' +
                         'display:flex;justify-content:space-between;font-weight:700">' +
                      '<span>' + p.length + ' ตู้</span>' +
                      '<span>' + M.n2(total) + ' บาท</span>' +
                    '</div>' +
                    (already ? '<div style="margin-top:8px;color:#92400e;font-size:13px">' +
                        'มี ' + already + ' ตู้ที่อนุมัติไปแล้ว จะถูกข้าม</div>' : '') +
                    '<div style="margin-top:10px;font-size:13px;opacity:.8">' +
                      'ระบบจะบันทึกชื่อคุณและวันเวลาที่อนุมัติไว้' +
                    '</div>' +
                  '</div>',
            confirmButtonText: 'อนุมัติ'
        }).then(function (ok) {
            if (!ok) return;
            M.busy($('btnApproveRepair'), true, 'กำลังอนุมัติ…');
            return M.api('estimate.approveRepair', {
                body: { estimateNos: p.map(function (x) { return x.no; }) }
            }).then(function (d) {
                var okN = (d.approved || []).length;
                var bad = d.failed || [];
                if (bad.length) {
                    M.msg('topMsg', 'warn',
                        'อนุมัติ ' + okN + ' ตู้ · ข้าม ' + bad.length + ' ตู้',
                        bad.map(function (b) {
                            return (b.containerNo || b.estimateNo) + ' — ' + b.reason;
                        }));
                } else {
                    M.msg('topMsg', 'ok', 'อนุมัติให้ซ่อม ' + okN + ' ตู้แล้ว');
                }
                M.toast('อนุมัติแล้ว ' + okN + ' ตู้', 'ok');
                load();
            })['catch'](function (e) {
                M.msg('topMsg', 'err', e.message);
            }).then(function () {
                M.busy($('btnApproveRepair'), false);
            });
        });
    }

    function showConfirmResult(d) {
        var ok = d.confirmed || [];
        var bad = d.failed || [];

        if (!bad.length) {
            M.msg('topMsg', 'ok', 'ยืนยัน ' + ok.length + ' ใบ เข้าคิวรอส่ง EDI แล้ว');
            M.toast('ยืนยันแล้ว ' + ok.length + ' ใบ', 'ok');
            return;
        }

        /* ใบที่ไม่ผ่านต้องบอกให้ครบว่าติดอะไร ไม่ใช่แค่ "ไม่สำเร็จ"
           คนต้องเอารายการนี้ไปไล่แก้ทีละใบ ถ้าบอกไม่ครบเขาต้องมาลองกดใหม่
           ทีละใบเพื่อหาว่าใบไหนติดอะไร */
        var h = '<div style="text-align:left">';
        if (ok.length) {
            h += '<p style="margin:0 0 10px">ยืนยันสำเร็จ <b>' + ok.length + '</b> ใบ</p>';
        }
        h += '<p style="margin:0 0 6px;color:#b91c1c"><b>ยืนยันไม่ได้ ' + bad.length +
             ' ใบ</b> — ข้อมูลไม่ครบหรือไม่ถูกต้อง</p>' +
             '<div style="max-height:46vh;overflow:auto;font-size:13px">';
        bad.forEach(function (b) {
            h += '<div style="margin:8px 0;padding:8px 10px;background:#fef2f2;' +
                 'border-left:3px solid #ef4444;border-radius:0 6px 6px 0">' +
                 '<div style="font-weight:700">' + M.esc(b.containerNo || '') + ' · ' +
                 M.esc(b.estimateNo) + '</div><ul style="margin:4px 0 0 16px;padding:0">';
            (b.errors || []).forEach(function (e) {
                h += '<li>' + M.esc(e) + '</li>';
            });
            h += '</ul></div>';
        });
        h += '</div></div>';

        M.alert({
            icon: 'warning',
            title: 'คอนเฟิมส่ง EDI ไม่ได้',
            html: h,
            width: 640
        });
        M.msg('topMsg', 'warn',
            'ยืนยันได้ ' + ok.length + ' ใบ · ไม่ได้ ' + bad.length + ' ใบ (ข้อมูลไม่ครบ)');
    }

    /* ======================================================================
       สร้างไฟล์จริง
       ====================================================================== */
    function build() {
        var p = picked();
        if (!p.length) return;

        /* 1 ไฟล์ = 1 สายเรือ เพราะหัวไฟล์ต้องใช้รหัสลาน/เจ้าของตู้ของสายเรือนั้น
           เลือกข้ามสายเรือมาจึงต้องให้เลือกใหม่ ไม่ใช่ยัดรวมไฟล์เดียว */
        var ops = {};
        p.forEach(function (x) { ops[x.op] = true; });
        var opList = Object.keys(ops);
        if (opList.length > 1) {
            M.msg('topMsg', 'warn',
                'เลือกข้ามสายเรือมา ' + opList.length + ' ราย (' + opList.join(', ') + ') — ' +
                'ไฟล์ EDI หนึ่งไฟล์ส่งได้สายเรือเดียว กรุณาเลือกทีละสายเรือ');
            return;
        }

        var op = opList[0];
        var nos = p.map(function (x) { return x.no; });
        M.confirm({
            icon: 'question',
            title: 'สร้างไฟล์ EDI ของ ' + op,
            html: '<div style="line-height:1.8">' +
                  'จาก <strong>' + nos.length + ' ใบ</strong><br>' +
                  'ไฟล์จะถูกเขียนลงโฟลเดอร์ที่ตั้งไว้<br>' +
                  'และสถานะใบจะเปลี่ยนเป็น <strong>ส่งแล้ว</strong></div>',
            confirmButtonText: 'สร้างไฟล์'
        }).then(function (ok) { if (ok) doBuild(op, nos); });
    }

    function doBuild(op, nos) {

        var btn = $('btnBuild');
        M.busy(btn, true, 'กำลังสร้าง');
        $('buildOut').innerHTML = '<div class="mnr-load"><span class="mnr-spin"></span>กำลังสร้างไฟล์…</div>';

        M.api('edi.build', { query: { operator: op }, body: { estimateNos: nos } })
            .then(function (d) {
                /* ไม่โชว์การ์ด "ผลการสร้างไฟล์" แล้ว — ข้อมูลเดียวกันไปโผล่ในตาราง
                   "ไฟล์ EDI ที่สร้างไว้" ด้านล่างอยู่แล้ว พร้อมปุ่มดาวน์โหลด/ส่งซ้ำ
                   การ์ดนี้จึงเป็นของซ้ำที่กินที่และหายไปเมื่อรีเฟรชหน้า */
                $('buildOut').innerHTML = '';
                M.toast('สร้างไฟล์ EDI เรียบร้อย ' + (d.files ? d.files.length : 0) + ' ไฟล์', 'ok');
                load();
            })
            .catch(function (e) {
                $('buildOut').innerHTML =
                    '<div class="mnr-msg err">' + M.esc(e.message) + '</div>' +
                    (e.data && e.data.files ? renderBuild(e.data, false) : '');
                if (e.data && e.data.files) bindDl(e.data);
                load();
            })
            .then(function () { M.busy(btn, false); });
    }

    var lastFiles = [];

    function renderBuild(d, ok) {
        lastFiles = d.files || [];
        var h = '<section class="mnr-card"><header>' +
            '<h2>ผลการสร้างไฟล์</h2><span style="flex:1"></span>' +
            (ok ? '<span class="mnr-tag sent">สำเร็จ</span>'
                : '<span class="mnr-tag reject">ไม่ครบ</span>') +
            '</header><div class="body">';

        for (var i = 0; i < lastFiles.length; i++) {
            var f = lastFiles[i];
            h += '<div class="mnr-msg ' + ((f.errors && f.errors.length) ? 'err' : 'ok') + '">' +
                '<div><div><strong>' + M.esc(f.recordType) + '</strong> · ' +
                M.esc(f.fileName) + ' · ' + M.n0(f.lineCount) + ' บรรทัด · ' +
                M.n0(f.byteCount) + ' ไบต์</div>' +
                (f.filePath
                    ? '<div style="font-family:var(--mono);font-size:13px">เขียนไว้ที่ ' + M.esc(f.filePath) + '</div>'
                    : '<div>ยังไม่ได้ตั้งโฟลเดอร์ปลายทาง — ดาวน์โหลดจากปุ่มด้านล่างแทน</div>');
            if (f.errors && f.errors.length) {
                h += '<ul>';
                for (var e = 0; e < f.errors.length; e++) h += '<li>' + M.esc(f.errors[e]) + '</li>';
                h += '</ul>';
            }
            if (f.warnings && f.warnings.length) {
                h += '<ul>';
                for (var w = 0; w < f.warnings.length; w++) h += '<li>' + M.esc(f.warnings[w]) + '</li>';
                h += '</ul>';
            }
            h += '</div></div>' +
                '<div class="mnr-btns" style="margin:-4px 0 14px">' +
                '<button type="button" class="mnr-btn" data-dl="' + i + '">⬇ ดาวน์โหลด ' +
                M.esc(f.recordType) + '</button>' +
                '</div>';
        }
        return h + '</div></section>';
    }

    function bindDl() {
        $('buildOut').querySelectorAll('[data-dl]').forEach(function (b) {
            b.addEventListener('click', function () {
                var f = lastFiles[Number(this.getAttribute('data-dl'))];
                M.download(f.fileName || 'edi.txt', f.content || '');
            });
        });
    }

    /* ======================================================================
       ไฟล์ที่สร้างไว้
       ====================================================================== */
    /* ──────────────────────────────────────────────────────────────
       ตารางไฟล์ EDI — รวมไฟล์ของการสร้างครั้งเดียวกันไว้แถวเดียว

       การกดสร้างหนึ่งครั้งได้ 2 ไฟล์เสมอ (WESTIM + WESTIMDT ของใบชุดเดียวกัน)
       เดิมแยกเป็น 2 แถว ทำให้ตารางยาวเป็นเท่าตัวและมองไม่ออกว่าคู่ไหนไปด้วยกัน
       ซึ่งสำคัญมากตอนส่งอีเมล เพราะต้องแนบทั้งคู่ไปพร้อมกัน

       จับคู่ด้วย "เวลาสร้าง" ตัดถึงนาที + สายเรือ — ไฟล์จากการกดครั้งเดียวกัน
       ถูกสร้างห่างกันไม่ถึงวินาที จึงอยู่ในนาทีเดียวกันเสมอ
       ────────────────────────────────────────────────────────────── */
    function groupBatches(rows) {
        var map = {}, order = [];
        rows.forEach(function (r) {
            var k = String(r.OperatorCode || '') + '|' +
                    String(r.BuildDate || '').substring(0, 16) + '|' +
                    (r.IsTest ? 'T' : 'R');
            if (!map[k]) { map[k] = { key: k, files: [], row: r }; order.push(k); }
            map[k].files.push(r);
        });
        return order.map(function (k) { return map[k]; });
    }

    function paintBatches() {
        var rows = D.batches || [];
        var tb = $('batchTb').querySelector('tbody');
        if (!rows.length) {
            tb.innerHTML = '<tr><td colspan="8"><div class="mnr-empty">ยังไม่มีไฟล์ที่สร้าง</div></td></tr>';
            return;
        }

        var groups = groupBatches(rows);
        var h = '';
        for (var i = 0; i < groups.length; i++) {
            var g = groups[i], r0 = g.row;
            var lines = 0, bytes = 0, nos = [];
            var fh = '';
            g.files.forEach(function (f) {
                lines += Number(f.LineCount || 0);
                bytes += Number(f.ByteCount || 0);
                nos.push(f.BatchNo);
                /* บอกจำนวนบรรทัดของ "ไฟล์นั้น" ไม่ใช่ยอดรวมของทั้งกลุ่ม
                   เลือกหลายตู้ทีเดียวแล้วต้องเห็นได้ว่า WESTIM ได้ 1 บรรทัดต่อใบ
                   และ WESTIMDT ได้ 1 บรรทัดต่อรายการซ่อม ซึ่งยอดรวมบอกไม่ได้ */
                var fln = Number(f.LineCount || 0);
                fh += '<div class="fileline">' +
                        '<span class="rec">' + M.esc(f.RecordType) + '</span>' +
                        '<span class="fn mono">' + M.esc(f.FileName || '') + '</span>' +
                        '<span class="lc" title="จำนวนบรรทัดในไฟล์นี้">' +
                            M.n0(fln) + ' บรรทัด</span>' +
                        '<button type="button" class="mnr-btn tiny" data-dlb="' +
                            M.esc(f.BatchNo) + '">↓</button>' +
                      '</div>';
            });

            /* รวมเลขตู้กับเลขใบของทุกไฟล์ในกลุ่ม — ไฟล์คู่กันเป็นของใบชุดเดียวกัน
               จึงได้ค่าเดียวกัน แต่กันไว้เผื่อ batch ที่รวมหลายใบ */
            var cons = [], ests = [], gins = [];
            g.files.forEach(function (f) {
                String(f.Containers || '').split(',').forEach(function (x) {
                    x = x.trim(); if (x && cons.indexOf(x) < 0) cons.push(x);
                });
                String(f.EstimateNos || '').split(',').forEach(function (x) {
                    x = x.trim(); if (x && ests.indexOf(x) < 0) ests.push(x);
                });
                /* GATEIN ที่ออกจากสถานะ AV ไม่มีเลขใบประเมิน (ตู้อาจไม่เคยเข้าซ่อม)
                   บรรทัดรองจึงต้องถอยไปโชว์เลข Gate-In แทน ไม่ใช่ปล่อยว่าง */
                String(f.GateInNos || '').split(',').forEach(function (x) {
                    x = x.trim(); if (x && gins.indexOf(x) < 0) gins.push(x);
                });
            });
            var subline = ests.length ? ests : gins;

            h += '<tr>' +
                /* เลขตู้เป็นตัวหลัก เพราะเป็นสิ่งที่คนจำได้และใช้คุยกับสายเรือ
                   เลขใบเป็นบรรทัดรอง ส่วนเลข batch เก็บไว้ใน title ไว้ตามรอยตอนมีปัญหา */
                '<td class="mono" title="Batch: ' + M.esc(nos.join(', ')) + '">' +
                    '<strong>' + M.esc(cons.join(', ') || '—') + '</strong>' +
                    (subline.length
                        ? '<span class="subline">' + M.esc(subline.join(', ')) + '</span>'
                        : '') +
                '</td>' +
                '<td>' + g.files.length + ' ไฟล์' +
                    (r0.IsTest ? ' <span class="mnr-tag test">ทดสอบ</span>' : '') + '</td>' +
                '<td class="filecell">' + fh + '</td>' +
                '<td class="n">' + M.n0(lines) + '</td>' +
                '<td class="n">' + M.n0(bytes) + '</td>' +
                '<td>' + batchTag(r0.Status) + '</td>' +
                '<td>' + M.dt(r0.BuildDate) + '</td>' +
                '<td>' +
                    '<button type="button" class="mnr-btn primary tiny" data-mailb="' +
                        M.esc(nos.join(',')) + '">ส่งอีเมล</button> ' +
                    '<button type="button" class="mnr-btn tiny" data-openb="' +
                        M.esc(nos[0]) + '">ดูใบ</button>' +
                '</td>' +
                '</tr>';
        }
        tb.innerHTML = h;

        tb.querySelectorAll('[data-openb]').forEach(function (b) {
            b.addEventListener('click', function () { openBatch(this.getAttribute('data-openb')); });
        });
        tb.querySelectorAll('[data-dlb]').forEach(function (b) {
            b.addEventListener('click', function () {
                /* ให้เบราว์เซอร์โหลดไฟล์จริงจากดิสก์ ไม่ใช่ประกอบใหม่
                   จะได้ไฟล์ตัวเดียวกับที่เคยส่งไปแน่นอน */
                location.href = 'api_mnr.ashx?op=batch.file&batch=' +
                    encodeURIComponent(this.getAttribute('data-dlb'));
            });
        });
        tb.querySelectorAll('[data-mailb]').forEach(function (b) {
            b.addEventListener('click', function () { mailBatch(this.getAttribute('data-mailb')); });
        });
    }

    /* ส่งไฟล์ของกลุ่มนั้นทางอีเมล — ถามยืนยันพร้อมบอกปลายทางก่อนเสมอ
       เพราะปลายทางคือสายเรือจริง กดพลาดแล้วเรียกคืนไม่ได้ */
    function mailBatch(nos) {
        M.api('mail.preview', { query: { operator: '' } }).then(function (p) {
            if (!p.ready) {
                M.msg('topMsg', 'warn',
                    'ยังส่งอีเมลไม่ได้ — ขาด ' + (p.missing || []).join(', ') +
                    ' (ตั้งที่หน้า "ตั้งค่า EDI")');
                return null;
            }
            /* บอกให้ชัดว่าการกดครั้งนี้ส่งสองอย่าง ไม่ใช่แค่ไฟล์
               อีเมลรูปตามข้อ 4.1 (3) ออกไปแยกฉบับต่อหนึ่งบรรทัดซ่อม
               จำนวนจึงบานได้ ต้องเห็นก่อนกดว่าจะมีกี่ฉบับวิ่งออกไป */
            return M.confirm({
                icon: 'question',
                title: 'ส่งไฟล์ EDI ทางอีเมล',
                html: '<div style="text-align:left;line-height:1.8">' +
                        'จาก <b>' + M.esc(p.senderEmail) + '</b><br>' +
                        'ถึง <b>' + M.esc(p.dataMailTo) + '</b><br>' +
                        'ไฟล์ <b>' + M.esc(nos.split(',').length) + '</b> ไฟล์' +
                        '<div style="margin-top:8px;font-size:13px;opacity:.85">' +
                          'ระบบจะส่งอีเมลรูปตามไปด้วย ' +
                          '(หนึ่งฉบับต่อหนึ่งบรรทัดซ่อมที่มีรูป) ตามคู่มือข้อ 4.1' +
                        '</div>' +
                      '</div>',
                confirmButtonText: 'ส่งเลย'
            });
        }).then(function (ok) {
            if (!ok) return;
            M.api('batch.mail', { body: { batchNos: nos.split(',') } }).then(function (d) {
                var txt = 'ส่งอีเมลถึง ' + d.to + ' แล้ว — ไฟล์ EDI ' + d.fileCount + ' ไฟล์';
                if (d.photoMailSent) txt += ' · อีเมลรูป ' + d.photoMailSent + ' ฉบับ';
                var bad = d.photoMailFailed || [];
                if (bad.length) {
                    /* รูปส่งไม่ผ่านไม่ใช่เรื่องเล็ก — ONE จับคู่รูปจากหัวเรื่อง
                       ถ้าขาดฉบับใดฉบับหนึ่ง บรรทัดนั้นจะถูกตีกลับทีหลัง
                       จึงขึ้นเป็นคำเตือนพร้อมบอกว่าใบไหนบรรทัดไหน */
                    M.msg('topMsg', 'warn', txt + '<br>รูปส่งไม่ผ่าน: ' + M.esc(bad.join(', ')));
                } else {
                    M.msg('topMsg', 'ok', txt);
                }
                M.toast('ส่งอีเมลแล้ว', bad.length ? 'warn' : 'ok');
                load();
            })['catch'](function (e) {
                M.msg('topMsg', 'err', e.message);
            });
        })['catch'](function (e) {
            M.msg('topMsg', 'err', e.message);
        });
    }
    function batchTag(s) {
        var k = String(s || '').toUpperCase();
        var cls = k === 'BUILT' ? 'new' : k === 'SENT' ? 'sent' : k === 'FAILED' ? 'reject' : 'hold';
        var th = { BUILT: 'สร้างแล้ว', SENT: 'ส่งแล้ว', FAILED: 'ล้มเหลว', VOID: 'ยกเลิก' };
        return '<span class="mnr-tag ' + cls + '">' + (th[k] || k) + '</span>';
    }

    function openBatch(no) {
        $('bsTitle').textContent = no;
        $('bsBody').innerHTML = '<div class="mnr-load"><span class="mnr-spin"></span></div>';
        M.openSheet('batchSheet');

        M.api('batch.get', { query: { batch: no } }).then(function (d) {
            var b = d.batch;
            var h = '<div class="mnr-grid c2" style="margin-bottom:14px">' +
                info('สายเรือ', b.OperatorCode) +
                info('ชนิดเรคคอร์ด', b.RecordType) +
                info('ชื่อไฟล์', b.FileName) +
                info('ที่เก็บไฟล์', b.FilePath || '(ไม่ได้เขียนดิสก์)') +
                info('จำนวนบรรทัด', M.n0(b.LineCount)) +
                info('ขนาด', M.n0(b.ByteCount) + ' ไบต์') +
                info('สร้างเมื่อ', M.dt(b.BuildDate) + ' โดย ' + (b.BuildUser || '—')) +
                info('ลายนิ้วมือไฟล์ (SHA-256)', (b.Checksum || '').substring(0, 24) + '…') +
                '</div>';
            if (b.Message) h += '<div class="mnr-msg warn">' + M.esc(b.Message) + '</div>';

            /* GATEIN ที่ออกจากสถานะ AV ไม่มีเลขใบประเมิน ตารางคนละชุดกัน
               จึงแสดงคนละหน้าตา — ยัดลงตารางใบประเมินแล้วจะว่างทั้งคอลัมน์ */
            var gi = d.gateInItems || [];
            if (gi.length) {
                h += '<div class="mnr-tw"><table class="mnr-tb"><thead><tr>' +
                    '<th>Container</th><th>Gate-In</th><th>สายเรือ</th>' +
                    '<th>ลงทะเบียนเมื่อ</th><th>โดย</th>' +
                    '</tr></thead><tbody>';
                for (var k = 0; k < gi.length; k++) {
                    var y = gi[k];
                    h += '<tr>' +
                        '<td class="mono"><strong>' + M.esc(y.ContainerNo) + '</strong></td>' +
                        '<td class="mono">' + M.esc(y.GateInNo) + '</td>' +
                        '<td>' + M.esc(y.OperatorCode || '') + '</td>' +
                        '<td class="mono">' + M.esc(y.SentDate || '') + '</td>' +
                        '<td>' + M.esc(y.SentUser || '') + '</td>' +
                        '</tr>';
                }
                $('bsBody').innerHTML = h + '</tbody></table></div>';
                return;
            }

            h += '<div class="mnr-tw"><table class="mnr-tb"><thead><tr>' +
                '<th>#</th><th>Estimate No.</th><th>Container</th><th>Amount</th><th>Status</th>' +
                '</tr></thead><tbody>';
            var items = d.items || [];
            if (!items.length) {
                h += '<tr><td colspan="5"><div class="mnr-empty">ไม่มีรายการ</div></td></tr>';
            } else {
                for (var i = 0; i < items.length; i++) {
                    var x = items[i];
                    h += '<tr>' +
                        '<td class="n">' + x.ItemNo + '</td>' +
                        '<td class="mono"><a href="MnR_Entry.aspx?no=' +
                        encodeURIComponent(x.EstimateNo) + '">' + M.esc(x.EstimateNo) + '</a></td>' +
                        '<td class="mono">' + M.esc(x.ContainerNo || '') + '</td>' +
                        '<td class="n">' + M.n2(x.AmtTotal) + '</td>' +
                        '<td>' + M.tag(x.EdiStatus) + '</td>' +
                        '</tr>';
                }
            }
            $('bsBody').innerHTML = h + '</tbody></table></div>';
        }).catch(function (e) {
            $('bsBody').innerHTML = '<div class="mnr-msg err">' + M.esc(e.message) + '</div>';
        });
    }

    function info(lbl, val) {
        return '<div class="mnr-f"><label>' + M.esc(lbl) + '</label>' +
            '<div style="font-weight:700;word-break:break-all">' + M.esc(val || '—') + '</div></div>';
    }

    /* ======================================================================
       สรุป — ใช้แถบ CSS ไม่ต้องโหลด library กราฟ
       ====================================================================== */
    function bars(rows, keyName, cntName, amtName, labeller) {
        if (!rows || !rows.length) return '<div class="mnr-empty">ไม่มีข้อมูลในช่วงนี้</div>';
        var max = 0;
        rows.forEach(function (r) { max = Math.max(max, Number(r[cntName] || 0)); });
        if (max <= 0) max = 1;

        var h = '';
        for (var i = 0; i < rows.length; i++) {
            var r = rows[i];
            var c = Number(r[cntName] || 0);
            var pct = Math.round(c / max * 100);
            h += '<div style="margin-bottom:11px">' +
                '<div style="display:flex;gap:8px;align-items:baseline;margin-bottom:4px">' +
                '<span style="font-weight:700">' +
                (labeller ? labeller(r[keyName]) : M.esc(r[keyName] || '—')) + '</span>' +
                '<span style="flex:1"></span>' +
                '<span style="font-family:var(--mono);font-weight:800">' + M.n0(c) + '</span>' +
                (amtName && r[amtName] !== undefined && r[amtName] !== null
                    ? '<span style="font-size:13px;color:var(--text-faint)">' +
                    M.n2(r[amtName]) + '</span>' : '') +
                '</div>' +
                '<div class="mnr-bar"><i style="width:' + pct + '%"></i></div>' +
                '</div>';
        }
        return h;
    }

    function paintByOp() {
        $('byOp').innerHTML = bars(D.byOperator, 'OperatorCode', 'Cnt', 'Amt');
    }

    function paintByStatus() {
        $('byStatus').innerHTML = bars(D.byStatus, 'EdiStatus', 'Cnt', 'Amt', function (v) {
            return M.tag(v);
        });
    }

    function paintByDay() {
        var rows = D.byDay || [];
        if (!rows.length) { $('byDay').innerHTML = '<div class="mnr-empty">ไม่มีข้อมูลในช่วงนี้</div>'; return; }
        /* วันล่าสุดอยู่ขวาสุดเหมือนปฏิทิน และปัดดูได้ถ้าช่วงยาว */
        var max = 0;
        rows.forEach(function (r) { max = Math.max(max, Number(r.Cnt || 0)); });
        if (max <= 0) max = 1;

        var h = '<div style="display:flex;gap:6px;align-items:flex-end;overflow-x:auto;' +
            'padding-bottom:8px;min-height:150px">';
        for (var i = 0; i < rows.length; i++) {
            var r = rows[i];
            var c = Number(r.Cnt || 0);
            var rej = Number(r.Reject || 0);
            var hpx = Math.max(4, Math.round(c / max * 110));
            h += '<div style="flex:0 0 34px;text-align:center" title="' +
                M.esc(r.Day) + ' · ' + c + ' ใบ' + (rej ? ' · ตีกลับ ' + rej : '') + '">' +
                '<div style="font-family:var(--mono);font-size:12px;font-weight:800">' + c + '</div>' +
                '<div style="height:' + hpx + 'px;border-radius:5px 5px 0 0;background:' +
                (rej > 0 ? 'var(--danger)' : 'var(--brand)') + '"></div>' +
                '<div style="font-size:11px;color:var(--text-faint);margin-top:3px">' +
                M.esc(String(r.Day || '').substring(5)) + '</div>' +
                '</div>';
        }
        $('byDay').innerHTML = h + '</div>';
    }

    function paintErrors() {
        var rows = D.errors || [];
        var tb = $('errTb').querySelector('tbody');
        if (!rows.length) {
            tb.innerHTML = '<tr><td colspan="7"><div class="mnr-empty">' +
                'ไม่มีปัญหาหรือคำเตือนค้างอยู่</div></td></tr>';
            return;
        }
        var h = '';
        for (var i = 0; i < rows.length; i++) {
            var r = rows[i];
            var lv = String(r.Level || '').toUpperCase();
            h += '<tr>' +
                '<td>' + M.dt(r.LogDate) + '</td>' +
                '<td><span class="mnr-tag ' + (lv === 'ERROR' ? 'reject' : 'queued') + '">' +
                M.esc(lv) + '</span></td>' +
                '<td>' + M.esc(r.Action || '') + '</td>' +
                '<td class="mono">' +
                (r.EstimateNo
                    ? '<a href="MnR_Entry.aspx?no=' + encodeURIComponent(r.EstimateNo) + '">' +
                    M.esc(r.EstimateNo) + '</a>' : '') + '</td>' +
                '<td class="mono">' + M.esc(r.BatchNo || '') + '</td>' +
                '<td style="white-space:normal;max-width:420px">' + M.esc(r.Message || '') + '</td>' +
                '<td>' + M.esc(r.ByUser || '') + '</td>' +
                '</tr>';
        }
        tb.innerHTML = h;
    }

    if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
    else init();

})();
