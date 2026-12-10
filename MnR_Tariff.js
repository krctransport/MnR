/* ============================================================================
   MnR_Tariff.js — หน้าตารางราคามาตรฐาน

   ตารางนี้เป็นตัวที่หน้าคีย์ EOR ใช้เติมชั่วโมงและค่าวัสดุให้อัตโนมัติ
   ข้อมูลตั้งต้นสรุปจากใบที่ลานเคยคีย์จริง 521 บรรทัด (156 ใบ)

   สองเรื่องที่คนใช้หน้านี้ต้องเห็นเสมอ
     1) ชั่วโมงในตารางเป็น "ค่าเต็ม" ยังไม่หัก 10% — การลดเป็นเรื่องของ
        ตอนคีย์ ไม่ใช่ของตารางราคา ถ้าเก็บค่าหลังลดไว้จะลดซ้ำสองรอบ
     2) คอลัมน์ "อ้างอิง" บอกว่าราคานี้มาจากใบเก่ากี่ใบ เลขยิ่งมากยิ่งมั่นใจ
        แถวที่คนเพิ่มเองเป็น 0 ซึ่งไม่ได้แปลว่าผิด แค่ยังไม่มีหลักฐานรองรับ
   ============================================================================ */
(function () {
    'use strict';

    var M = window.MnR;
    var $ = function (id) { return document.getElementById(id); };

    var D = null;
    var kind = localStorage.getItem('mnr.tariff.kind') === 'REEFER' ? 'REEFER' : 'DRY';
    var editRow = null;

    var sortKey = 'CompCode';
    var sortDir = 1;

    function init() {
        M.applyScope();

        document.querySelectorAll('#kindBtns [data-kind]').forEach(function (b) {
            b.addEventListener('click', function () {
                kind = this.getAttribute('data-kind');
                localStorage.setItem('mnr.tariff.kind', kind);
                paintKindBtns();
                load();
            });
        });
        paintKindBtns();

        $('btnReload').addEventListener('click', load);
        $('btnAdd').addEventListener('click', function () { openSheet(null); });
        $('btnTrfOk').addEventListener('click', save);
        $('btnTrfDel').addEventListener('click', del);

        var qt = null;
        $('q').addEventListener('input', function () {
            clearTimeout(qt);
            qt = setTimeout(load, 350);
        });
        $('q').addEventListener('keydown', function (e) {
            if (e.key === 'Enter') { clearTimeout(qt); load(); }
        });

        document.querySelectorAll('#trfTb thead [data-sort]').forEach(function (th) {
            th.addEventListener('click', function () {
                var k = this.getAttribute('data-sort');
                if (sortKey === k) sortDir = -sortDir;
                else {
                    sortKey = k;
                    /* ตัวเลขเริ่มจากมากไปน้อย ข้อความเริ่มจาก ก-ฮ */
                    sortDir = (k === 'StdHours' || k === 'StdMaterial' ||
                               k === 'SourceCount' || k === 'Qty') ? -1 : 1;
                }
                paint();
            });
        });

        load();
    }

    function paintKindBtns() {
        var c = (D && D.counts) || null;
        document.querySelectorAll('#kindBtns [data-kind]').forEach(function (b) {
            var k = b.getAttribute('data-kind');
            b.classList.toggle('active', k === kind);
            var n = b.querySelector('b');
            if (n) n.textContent = (c && c[k] != null) ? '(' + M.n0(c[k]) + ')' : '';
        });
    }

    function load() {
        var tb = $('trfTb').querySelector('tbody');
        tb.innerHTML = '<tr><td colspan="13"><div class="mnr-load">' +
            '<span class="mnr-spin"></span>กำลังโหลด…</div></td></tr>';

        M.api('tariff.list', { query: { kind: kind, q: $('q').value.trim() } })
            .then(function (d) {
                D = d;
                paintKindBtns();
                paint();
                M.msg('topMsg', '', '');
            })['catch'](function (e) {
                tb.innerHTML = '';
                M.msg('topMsg', 'err', e.message);
            });
    }

    var NUMCOL = { Qty: 1, StdHours: 1, StdMaterial: 1, SourceCount: 1 };

    function paint() {
        var rows = ((D && D.rows) || []).slice();
        rows.sort(function (a, b) {
            var x = a[sortKey], y = b[sortKey];
            if (NUMCOL[sortKey]) { x = Number(x) || 0; y = Number(y) || 0; }
            else {
                x = String(x == null ? '' : x).toLowerCase();
                y = String(y == null ? '' : y).toLowerCase();
            }
            if (x < y) return -sortDir;
            if (x > y) return sortDir;
            return 0;
        });

        document.querySelectorAll('#trfTb thead [data-sort]').forEach(function (th) {
            var k = th.getAttribute('data-sort');
            th.classList.toggle('sorted', k === sortKey);
            th.setAttribute('data-dir', k === sortKey ? (sortDir === 1 ? 'asc' : 'desc') : '');
        });

        $('trfTitle').textContent = (kind === 'REEFER' ? 'ราคาตู้เย็น (Reefer)' : 'ราคาตู้แห้ง (Dry)');
        $('trfHint').textContent = rows.length ? rows.length + ' รายการ' : '';

        var tb = $('trfTb').querySelector('tbody');
        if (!rows.length) {
            tb.innerHTML = '<tr><td colspan="13"><div class="mnr-empty">' +
                (kind === 'REEFER'
                    ? 'ยังไม่มีราคาตู้เย็น — กด "เพิ่มรายการ" เพื่อเริ่มเก็บ'
                    : 'ไม่พบรายการที่ค้นหา') +
                '</div></td></tr>';
            return;
        }

        var h = '';
        rows.forEach(function (r) {
            var dim = (Number(r.Lenght) || Number(r.Width))
                ? M.n0(r.Lenght) + ' × ' + M.n0(r.Width)
                : '<span style="opacity:.35">เหมา</span>';
            h += '<tr' + (Number(r.IsActive) ? '' : ' class="off"') + '>' +
                '<td class="mono">' + anyTag(r.OperatorCode, 'ทุกสาย') + '</td>' +
                '<td class="mono">' + anyTag(r.LocationCode, 'ทุกตำแหน่ง') + '</td>' +
                '<td>' + M.esc(r.PartName || '') + '</td>' +
                '<td class="mono"><strong>' + M.esc(r.CompCode) + '</strong></td>' +
                '<td class="mono">' + M.esc(r.DamageCode) + '</td>' +
                '<td class="mono">' + M.esc(r.RepairCode) + '</td>' +
                '<td class="n">' + dim + '</td>' +
                '<td class="n">' + M.n0(r.Qty) + '</td>' +
                '<td class="n"><strong>' + Number(r.StdHours).toFixed(2) + '</strong></td>' +
                '<td class="n"><strong>' + M.n2(r.StdMaterial) + '</strong></td>' +
                '<td class="n">' + srcBadge(Number(r.SourceCount) || 0) + '</td>' +
                '<td style="white-space:normal;max-width:240px">' +
                    (r.TariffRef ? '<span class="mnr-tag">' + M.esc(r.TariffRef) + '</span> ' : '') +
                    M.esc(r.Remark || '') + '</td>' +
                '<td><button type="button" class="mnr-btn tiny" data-edit="' +
                    r.TariffId + '">แก้ไข</button></td>' +
                '</tr>';
        });
        tb.innerHTML = h;

        tb.querySelectorAll('[data-edit]').forEach(function (b) {
            b.addEventListener('click', function () {
                var id = Number(this.getAttribute('data-edit'));
                var row = null;
                (D.rows || []).forEach(function (x) { if (Number(x.TariffId) === id) row = x; });
                if (row) openSheet(row);
            });
        });
    }

    /* ช่องว่าง = ใช้ได้กับทุกค่า ไม่ใช่ "ยังไม่ได้กรอก"
       เขียนคำกำกับไว้เลย ไม่ปล่อยเป็นช่องว่างเปล่า ๆ ที่อ่านได้สองความหมาย */
    function anyTag(v, word) {
        var s = String(v == null ? '' : v).trim();
        if (s) return '<strong>' + M.esc(s) + '</strong>';
        return '<span class="trf-any">' + word + '</span>';
    }

    /* ป้ายบอกความน่าเชื่อถือ — ยิ่งเจอในใบเก่าบ่อย ยิ่งมั่นใจว่าราคานี้ใช้จริง
       0 = คนเพิ่มเอง ยังไม่มีใบไหนยืนยัน ไม่ได้แปลว่าผิด แต่ควรรู้ */
    function srcBadge(n) {
        if (!n) return '<span class="trf-src new" title="คนเพิ่มเอง ยังไม่มีใบเก่ายืนยัน">ใหม่</span>';
        var cls = n >= 10 ? 'hi' : (n >= 3 ? 'mid' : 'low');
        return '<span class="trf-src ' + cls + '" title="เจอในใบเก่า ' + n + ' ครั้ง">' + n + '</span>';
    }

    /* ---------------------------------------------------------------
       แผ่นเพิ่ม/แก้ไข
       --------------------------------------------------------------- */
    function openSheet(row) {
        editRow = row;
        $('trfSheetTitle').textContent = row ? 'แก้ไขรายการราคา' : 'เพิ่มรายการราคา';
        $('btnTrfDel').classList.toggle('mnr-hide', !row);
        M.msg('trfMsg', '', '');

        $('tKind').value = row ? (row.EquipKind || 'DRY') : kind;
        /* รายการใหม่ตั้งต้นเป็น ONE เพราะทั้งตารางเป็นราคาของ ONE
           ส่วน Location เว้นว่าง = ใช้ได้ทุกตำแหน่ง ซึ่งถูกเกือบทุกครั้ง */
        $('tOp').value = row ? (row.OperatorCode || '') : 'ONE';
        $('tLoc').value = row ? (row.LocationCode || '') : '';
        $('tPart').value = row ? (row.PartName || '') : '';
        $('tComp').value = row ? (row.CompCode || '') : '';
        $('tDmg').value = row ? (row.DamageCode || '') : '';
        $('tRpr').value = row ? (row.RepairCode || '') : '';
        $('tQty').value = row ? (Number(row.Qty) || 1) : 1;
        $('tLen').value = row ? (Number(row.Lenght) || 0) : 0;
        $('tWid').value = row ? (Number(row.Width) || 0) : 0;
        $('tHour').value = row ? Number(row.StdHours).toFixed(2) : '0.00';
        $('tMat').value = row ? Number(row.StdMaterial).toFixed(2) : '0.00';
        $('tRef').value = row ? (row.TariffRef || '') : '';
        $('tRemark').value = row ? (row.Remark || '') : '';
        $('tActive').value = row ? (Number(row.IsActive) ? '1' : '0') : '1';

        M.openSheet('trfSheet');
        setTimeout(function () { $(row ? 'tHour' : 'tComp').focus(); }, 60);
    }

    function num(v) {
        var x = parseFloat(String(v == null ? '' : v).replace(/,/g, ''));
        return isFinite(x) ? x : 0;
    }

    function save() {
        var body = {
            TariffId: editRow ? Number(editRow.TariffId) : 0,
            EquipKind: $('tKind').value,
            OperatorCode: $('tOp').value.trim().toUpperCase(),
            LocationCode: $('tLoc').value.trim().toUpperCase(),
            PartName: $('tPart').value.trim(),
            CompCode: $('tComp').value.trim().toUpperCase(),
            DamageCode: $('tDmg').value.trim().toUpperCase(),
            RepairCode: $('tRpr').value.trim().toUpperCase(),
            Qty: Math.max(1, Math.round(num($('tQty').value))),
            Lenght: num($('tLen').value),
            Width: num($('tWid').value),
            StdHours: num($('tHour').value),
            StdMaterial: num($('tMat').value),
            TariffRef: $('tRef').value.trim(),
            Remark: $('tRemark').value.trim(),
            IsActive: $('tActive').value === '1'
        };

        var miss = [];
        if (!body.CompCode) miss.push('Component');
        if (!body.DamageCode) miss.push('Damage');
        if (!body.RepairCode) miss.push('Repair');
        if (miss.length) {
            M.msg('trfMsg', 'warn', 'ยังกรอกไม่ครบ: ' + miss.join(', '));
            return;
        }
        /* ราคา 0 ทั้งสองช่องคือรายการที่ไม่คิดเงิน ซึ่งมีจริง (เช่น NR)
           แต่พบบ่อยกว่าว่าลืมกรอก จึงถามยืนยันก่อน ไม่บล็อก */
        var ask = (body.StdHours === 0 && body.StdMaterial === 0)
            ? M.confirm({
                icon: 'question',
                title: 'ชั่วโมงและค่าวัสดุเป็น 0',
                text: 'รายการนี้จะไม่คิดเงินเลย ใช่ที่ต้องการไหม',
                confirmButtonText: 'ใช่ บันทึก'
              })
            : Promise.resolve(true);

        ask.then(function (ok) {
            if (!ok) return;
            M.busy($('btnTrfOk'), true, 'กำลังบันทึก');
            return M.api('tariff.save', { body: body }).then(function () {
                M.closeSheet('trfSheet');
                M.toast(editRow ? 'แก้ไขแล้ว' : 'เพิ่มแล้ว', 'ok');
                /* เพิ่มรายการชนิดอื่น ให้สลับไปดูชนิดนั้นเลย
                   ไม่งั้นคนจะงงว่าเพิ่มแล้วทำไมไม่เห็นในตาราง */
                if (body.EquipKind !== kind) {
                    kind = body.EquipKind;
                    localStorage.setItem('mnr.tariff.kind', kind);
                    paintKindBtns();
                }
                load();
            })['catch'](function (e) {
                M.msg('trfMsg', 'err', e.message);
            }).then(function () {
                M.busy($('btnTrfOk'), false);
            });
        });
    }

    function del() {
        if (!editRow) return;
        M.confirm({
            icon: 'warning', danger: true,
            title: 'ลบรายการราคา',
            html: '<div style="text-align:left;line-height:1.8">' +
                    M.esc(editRow.CompCode) + ' ' + M.esc(editRow.DamageCode) + ' ' +
                    M.esc(editRow.RepairCode) +
                    (editRow.LocationCode ? ' ที่ ' + M.esc(editRow.LocationCode) : '') + '<br>' +
                    '<span style="font-size:13px;opacity:.8">' +
                      'หน้าคีย์ EOR จะไม่เติมราคานี้ให้อีก ใบที่คีย์ไปแล้วไม่กระทบ' +
                    '</span></div>',
            confirmButtonText: 'ลบ'
        }).then(function (ok) {
            if (!ok) return;
            M.api('tariff.delete', { query: { id: editRow.TariffId } }).then(function () {
                M.closeSheet('trfSheet');
                M.toast('ลบแล้ว', 'ok');
                load();
            })['catch'](function (e) {
                M.msg('trfMsg', 'err', e.message);
            });
        });
    }

    if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', init);
    } else {
        init();
    }
})();
