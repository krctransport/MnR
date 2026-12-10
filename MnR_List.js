/* ============================================================================
   MnR_List.js — หน้ารายการ EOR
   ค้นจาก Report.dbo.vw_MnR_Monitor ผ่าน api_mnr.ashx?op=estimate.list
   เรียงลำดับทำที่ฝั่งเบราว์เซอร์ เพราะดึงมาครั้งละไม่เกิน 500 แถว
   คลิกหัวคอลัมน์สลับ ขึ้น → ลง → ยกเลิก (3 สถานะ) แบบเดียวกับหน้ารายงานอื่น
   ============================================================================ */
(function () {
    'use strict';

    var M = window.MnR;
    var $ = function (id) { return document.getElementById(id); };

    var rows = [];
    var sortKey = '';
    var sortDir = 0;   /* 1 = น้อยไปมาก, -1 = มากไปน้อย, 0 = ตามที่ SQL ส่งมา */

    /* คอลัมน์ที่ต้องเทียบเป็นตัวเลข ไม่ใช่ตัวอักษร */
    var NUMCOLS = { LineCount: 1, AmtTotal: 1, IsApproved: 1 };

    function init() {
        /* ซ่อนเมนูที่เฉพาะ KRC เห็นได้ — ทำก่อนอย่างอื่นเสมอ
           ถ้าทำทีหลัง เมนูจะวาบขึ้นมาแล้วหายไป ซึ่งดูเหมือนระบบพัง
           นี่เป็นแค่การไม่รกตา การกันจริงอยู่ที่ api_mnr.ashx */
        M.applyScope();
        var to = new Date(), from = new Date();
        from.setDate(from.getDate() - 30);
        $('from').value = M.ymd(from);
        $('to').value = M.ymd(to);

        M.api('operators').then(function (list) {
            var h = '<option value="">ทุกสายเรือ</option>';
            for (var i = 0; i < list.length; i++) {
                h += '<option value="' + M.esc(list[i].OperatorCode) + '">' +
                    M.esc(list[i].OperatorCode) + '</option>';
            }
            $('op').innerHTML = h;
        }).catch(function () { /* ไม่มี config ก็ยังค้นได้ แค่ไม่มีตัวกรองสายเรือ */ });

        $('btnSearch').addEventListener('click', search);
        $('btnClear').addEventListener('click', function () {
            $('q').value = ''; $('st').value = ''; $('op').value = '';
            sortKey = ''; sortDir = 0;
            search();
        });
        $('q').addEventListener('keydown', function (e) {
            if (e.key === 'Enter') { e.preventDefault(); search(); }
        });
        ['st', 'op', 'from', 'to'].forEach(function (id) {
            $(id).addEventListener('change', search);
        });

        $('tb').querySelectorAll('th[data-sort]').forEach(function (th) {
            th.style.cursor = 'pointer';
            th.addEventListener('click', function () {
                var k = this.getAttribute('data-sort');
                if (sortKey !== k) { sortKey = k; sortDir = 1; }
                else if (sortDir === 1) { sortDir = -1; }
                else if (sortDir === -1) { sortKey = ''; sortDir = 0; }
                else { sortDir = 1; }
                paint();
            });
        });

        search();
    }

    function search() {
        var tb = $('tb').querySelector('tbody');
        tb.innerHTML = '<tr><td colspan="12"><div class="mnr-load">' +
            '<span class="mnr-spin"></span>กำลังค้นหา…</div></td></tr>';

        M.api('estimate.list', {
            query: {
                q: $('q').value.trim(),
                status: $('st').value,
                operator: $('op').value,
                from: $('from').value,
                to: $('to').value,
                top: 500
            }
        }).then(function (d) {
            rows = d || [];
            paint();
            M.msg('topMsg', '', '');
        }).catch(function (e) {
            rows = [];
            tb.innerHTML = '';
            M.msg('topMsg', 'err', e.message);
            $('cnt').textContent = '';
        });
    }

    function sorted() {
        if (!sortKey || !sortDir) return rows;
        var num = NUMCOLS[sortKey];
        return rows.slice().sort(function (a, b) {
            var x = a[sortKey], y = b[sortKey];
            if (num) {
                x = Number(x || 0); y = Number(y || 0);
                return (x - y) * sortDir;
            }
            x = String(x === null || x === undefined ? '' : x);
            y = String(y === null || y === undefined ? '' : y);
            return x.localeCompare(y, 'th') * sortDir;
        });
    }

    function paintHead() {
        $('tb').querySelectorAll('th[data-sort]').forEach(function (th) {
            var base = th.textContent.replace(/[ ▲▼]+$/, '');
            th.textContent = base + (th.getAttribute('data-sort') === sortKey
                ? (sortDir === 1 ? ' ▲' : sortDir === -1 ? ' ▼' : '') : '');
        });
    }

    function paint() {
        paintHead();
        var list = sorted();
        var tb = $('tb').querySelector('tbody');

        if (!list.length) {
            tb.innerHTML = '<tr><td colspan="12"><div class="mnr-empty">' +
                'ไม่พบEORตามเงื่อนไขนี้</div></td></tr>';
            $('cnt').textContent = '';
            return;
        }

        var amt = 0, lines = 0;
        var h = '';
        for (var i = 0; i < list.length; i++) {
            var r = list[i];
            amt += Number(r.AmtTotal || 0);
            lines += Number(r.LineCount || 0);
            h += '<tr>' +
                '<td class="mono"><a href="MnR_Entry.aspx?no=' +
                encodeURIComponent(r.EstimateNo) + '">' + M.esc(r.EstimateNo) + '</a></td>' +
                '<td class="n">' + M.esc(r.RevisionNo) + '</td>' +
                '<td class="mono">' + M.esc(r.ContainerNo) + '</td>' +
                '<td>' + M.esc(r.OperatorCode) + '</td>' +
                '<td class="mono">' + M.esc(r.GateInNo) + '</td>' +
                '<td>' + M.d(r.EstimateDate) + '</td>' +
                '<td class="mono">' + M.esc(r.IsoSizeType) + '</td>' +
                '<td class="n">' + M.n0(r.LineCount) + '</td>' +
                '<td class="n">' + M.n2(r.AmtTotal) + '</td>' +
                '<td>' + (Number(r.IsApproved)
                    ? '<span class="mnr-tag sent">อนุมัติ</span>'
                    : '<span class="mnr-tag hold">รอตรวจ</span>') + '</td>' +
                '<td>' + M.tag(r.EdiStatus) + '</td>' +
                '<td>' + M.esc(r.CreateUser) + '</td>' +
                '</tr>';
        }
        tb.innerHTML = h;
        $('cnt').textContent = M.n0(list.length) + ' ใบ · ' + M.n0(lines) +
            ' รายการซ่อม · ยอดรวม ' + M.n2(amt) +
            (list.length >= 500 ? ' (แสดงได้สูงสุด 500 ใบ — กรองช่วงวันที่ให้แคบลง)' : '');
    }

    if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
    else init();

})();
