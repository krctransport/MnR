/* ============================================================================
   MnR_GateIn.js — ออกไฟล์ GATEIN ให้ตู้ที่ผ่าน AV แล้ว

   ที่มาของคิว
     Dcms.dbo.ContainerStatusD.AVStatus = 'Y'
     วันที่งานเสร็จ = AVDateTime  (ไปลงช่อง EIR_DATE ของเรคคอร์ด GATEIN)

   เลือกได้หลายตู้ → รวมเป็น "ไฟล์เดียว" บรรทัดละ 1 ตู้
   ตามรูปแบบ ONE_EDI_GUIDE_v107/Samples/GATEINsample.txt

   ★ ตู้ที่ออกไฟล์ไปแล้วจะออกซ้ำไม่ได้
     กันจริงที่ฐานข้อมูล — Report.dbo.MnR_EdiGateIn มี PK (GateInNo, ContainerNo)
     หน้านี้แค่ "ไม่แสดงให้ติ๊ก" ซึ่งเป็นความสะดวก ไม่ใช่ตัวกันของจริง
     ถ้ากันแค่ฝั่งหน้าจอ สองคนเปิดคนละจอแล้วกดพร้อมกันก็ส่งซ้ำได้
   ============================================================================ */
(function () {
    'use strict';

    var M = window.MnR;
    var $ = function (id) { return document.getElementById(id); };

    var D = null;
    var mode = 'NEW';

    function init() {
        M.applyScope();

        setRange(30);

        $('btnReload').addEventListener('click', load);
        $('from').addEventListener('change', load);
        $('to').addEventListener('change', load);
        $('btnBuild').addEventListener('click', function () { run(true); });
        $('btnPreview').addEventListener('click', function () { run(false); });

        document.querySelectorAll('#modeBtns [data-mode]').forEach(function (b) {
            b.addEventListener('click', function () {
                mode = this.getAttribute('data-mode');
                paintModeBtns();
                load();
            });
        });
        paintModeBtns();

        document.querySelectorAll('[data-range]').forEach(function (b) {
            b.addEventListener('click', function () {
                setRange(Number(this.getAttribute('data-range')));
                load();
            });
        });

        var qt = null;
        $('q').addEventListener('input', function () {
            clearTimeout(qt);
            qt = setTimeout(load, 350);
        });
        $('q').addEventListener('keydown', function (e) {
            if (e.key === 'Enter') { clearTimeout(qt); load(); }
        });
        /* วางหลายเลขจาก Excel/ไลน์แล้วค้นให้เลย ไม่ต้องรอ debounce ครบ
           paste ยิง input ตามมาอยู่แล้ว จึงต้องล้าง timer เดิมกันยิงซ้ำสองรอบ */
        $('q').addEventListener('paste', function () {
            clearTimeout(qt);
            qt = setTimeout(load, 60);
        });
        $('btnQClear').addEventListener('click', function () {
            $('q').value = '';
            load();
        });

        $('chkAll').addEventListener('change', function () {
            var on = this.checked;
            $('gnTb').querySelectorAll('tbody input.pk').forEach(function (c) { c.checked = on; });
            paintBtns();
        });

        load();
    }

    function setRange(days) {
        var to = new Date();
        var from = new Date();
        from.setDate(from.getDate() - days);
        $('from').value = M.ymd(from);
        $('to').value = M.ymd(to);
    }

    function paintModeBtns() {
        var c = (D && D.statusCount) || {};
        document.querySelectorAll('#modeBtns [data-mode]').forEach(function (b) {
            var k = b.getAttribute('data-mode');
            b.classList.toggle('primary', k === mode);
            var n = b.querySelector('b');
            if (n) n.textContent = (c[k] != null) ? '(' + M.n0(c[k]) + ')' : '';
        });
    }

    function load() {
        var tb = $('gnTb').querySelector('tbody');
        tb.innerHTML = '<tr><td colspan="10"><div class="mnr-load">' +
            '<span class="mnr-spin"></span>กำลังโหลด…</div></td></tr>';

        M.api('gatein.list', {
            query: {
                operator: 'ONE',
                from: $('from').value,
                to: $('to').value,
                mode: mode,
                q: $('q').value.trim()
            }
        })
            .then(function (d) {
                D = d;
                paintModeBtns();
                paintQInfo();
                paintRows();
                M.msg('topMsg', '', '');
            })
        ['catch'](function (e) {
            tb.innerHTML = '';
            paintBtns();
            M.msg('topMsg', 'err', e.message);
        });
    }

    /* ══════════════════════════════════════════════════════════════════
       แถบผลการค้น

       สองอย่างที่คนวางเลขตู้มาเป็นชุดต้องรู้ทันที
         1) ตอนค้น ช่วงวันที่ถูกข้าม — ไม่บอกไว้ คนจะงงว่าทำไมเจอตู้นอกช่วง
         2) เลขไหน "ไม่เจอเลย" — วางมา 10 เจอ 8 ถ้าไม่ชี้ให้ ต้องไล่กวาดตาเอง
       ══════════════════════════════════════════════════════════════════ */
    function paintQInfo() {
        var box = $('qInfo');
        var terms = (D && D.terms) || [];
        var clr = $('btnQClear');

        if (!terms.length) {
            box.style.display = 'none';
            box.innerHTML = '';
            clr.style.display = 'none';
            return;
        }
        clr.style.display = '';

        var miss = (D && D.notFound) || [];
        var found = terms.length - miss.length;

        var h = '<div class="mnr-msg' + (miss.length ? ' warn' : '') + '">' +
            '<strong>ค้น ' + terms.length + ' เลข</strong> · เจอ ' + found +
            (miss.length ? ' · ไม่เจอ ' + miss.length : '') +
            ' <span style="color:var(--text-faint)">— ค้นทุกช่วงเวลา ไม่สนช่วงวันที่ด้านบน</span>';

        if (miss.length) {
            h += '<div style="margin-top:6px">ไม่พบ : ';
            h += miss.map(function (x) {
                return '<code style="margin-right:6px">' + M.esc(x) + '</code>';
            }).join('');
            h += '</div><div style="margin-top:4px;color:var(--text-faint)">' +
                 'เลขเหล่านี้ยังไม่มีแถวที่ AVStatus = Y — ตู้อาจยังไม่ผ่าน AV ' +
                 'หรือเป็นของสายเรืออื่น</div>';
        }
        h += '</div>';

        box.innerHTML = h;
        box.style.display = '';
    }

    function paintRows() {
        var tb = $('gnTb').querySelector('tbody');
        var rows = (D && D.rows) || [];
        $('gnCount').textContent = M.n0(rows.length) + ' ตู้';
        $('chkAll').checked = false;

        if (!rows.length) {
            var searching = ((D && D.terms) || []).length > 0;
            var why;
            if (searching) {
                /* ค้นแล้วไม่เจอในโหมดนี้ มักเป็นเพราะตู้ส่งไปแล้ว ไม่ใช่ไม่มีตู้
                   ชี้ทางไปโหมดที่ถูกเลย ดีกว่าปล่อยให้เดาเอง */
                why = mode === 'NEW'
                    ? 'เลขที่ค้นไม่มีตู้ที่ "ยังไม่ส่ง" — ลองกดปุ่ม ทั้งหมด เพื่อดูว่าส่งไปแล้วหรือยัง'
                    : 'ไม่พบตู้ตามเลขที่ค้นในโหมดนี้';
            } else {
                why = mode === 'SENT'
                    ? 'ยังไม่มีตู้ที่ออกไฟล์ GATEIN ในช่วงวันที่นี้'
                    : 'ไม่มีตู้ที่ผ่าน AV และยังไม่ได้ออกไฟล์ในช่วงวันที่นี้';
            }
            tb.innerHTML = '<tr><td colspan="10"><div class="mnr-empty">' + why + '</div></td></tr>';
            paintBtns();
            return;
        }

        var h = '';
        for (var i = 0; i < rows.length; i++) {
            var r = rows[i];
            var sent = String(r.SentBatchNo || '').trim() !== '';
            /* ส่งแล้ว = ติ๊กไม่ได้ ไม่ใช่ซ่อนแถว — คนต้องเห็นว่าตู้นี้ไปกับ batch ไหนแล้ว */
            var key = M.esc(String(r.GateInNo || '') + '|' + String(r.ContainerFull || ''));
            h += '<tr' + (sent ? ' style="opacity:.55"' : '') + '>' +
                '<td>' + (sent
                    ? ''
                    : '<input type="checkbox" class="pk" style="width:22px;height:22px" ' +
                    'data-key="' + key + '" />') + '</td>' +
                '<td class="mono"><strong>' + M.esc(r.ContainerFull) + '</strong></td>' +
                '<td class="mono">' + M.esc(r.GateInNo) + '</td>' +
                '<td>' + M.esc(r.OperatorCode) + '</td>' +
                '<td>' + M.esc(r.SizeType) + '</td>' +
                '<td>' + M.esc(r.Grade) + '</td>' +
                '<td class="mono">' + M.esc(r.AvDateText) + '</td>' +
                '<td class="mono">' + (String(r.EstimateNo || '').trim()
                    ? M.esc(r.EstimateNo)
                    : '<span style="color:var(--text-faint)">ไม่มีใบประเมิน</span>') + '</td>' +
                '<td>' + (sent
                    ? '<span class="mnr-tag sent" title="batch ' + M.esc(r.SentBatchNo) +
                    ' เมื่อ ' + M.esc(r.SentDate) + '">ส่งแล้ว</span>'
                    : '<span class="mnr-tag">พร้อมส่ง</span>') + '</td>' +
                '<td></td>' +
                '</tr>';
        }
        tb.innerHTML = h;

        tb.querySelectorAll('input.pk').forEach(function (c) {
            c.addEventListener('change', paintBtns);
        });
        paintBtns();
    }

    function picked() {
        var out = [];
        $('gnTb').querySelectorAll('tbody input.pk:checked').forEach(function (c) {
            out.push(c.getAttribute('data-key'));
        });
        return out;
    }

    function paintBtns() {
        var n = picked().length;
        $('btnBuild').disabled = n === 0;
        $('btnBuild').textContent = n ? '⚡ สร้างไฟล์จาก ' + n + ' ตู้' : '⚡ สร้างไฟล์จากที่เลือก';
        $('btnPreview').disabled = n === 0;
        $('btnPreview').textContent = n ? '👁 ดูไฟล์ก่อน (' + n + ')' : '👁 ดูไฟล์ก่อน';
    }

    /* ======================================================================
       persist = false : ประกอบให้ดู ไม่เขียนดิสก์ ไม่ลงทะเบียน กดซ้ำได้
       persist = true  : เขียนไฟล์จริง + ลงทะเบียนกันออกซ้ำ ย้อนไม่ได้จากหน้านี้
       ====================================================================== */
    function run(persist) {
        var keys = picked();
        if (!keys.length) return;

        var go = persist
            ? M.confirm({
                icon: 'question',
                title: 'สร้างไฟล์ GATEIN',
                html: '<div style="line-height:1.8">' +
                    'จาก <strong>' + keys.length + ' ตู้</strong><br>' +
                    'รวมอยู่ในไฟล์เดียว บรรทัดละ 1 ตู้<br>' +
                    '<strong>ตู้เหล่านี้จะออกไฟล์ซ้ำอีกไม่ได้</strong></div>',
                confirmButtonText: 'สร้างไฟล์'
            })
            : Promise.resolve(true);

        go.then(function (ok) {
            if (!ok) return;
            var btn = persist ? $('btnBuild') : $('btnPreview');
            M.busy(btn, true, persist ? 'กำลังสร้าง' : 'กำลังประกอบ');
            $('buildOut').innerHTML = '<div class="mnr-load"><span class="mnr-spin"></span>' +
                'กำลังประกอบไฟล์…</div>';

            return M.api(persist ? 'gatein.build' : 'gatein.preview', {
                query: { operator: 'ONE' },
                body: { keys: keys }
            })
                .then(function (d) {
                    $('buildOut').innerHTML = renderOut(d, persist);
                    bindOut();
                    M.toast(persist ? 'สร้างไฟล์ GATEIN แล้ว' : 'ประกอบไฟล์ให้ดูแล้ว', 'ok');
                    if (persist) load();
                })
            ['catch'](function (e) {
                $('buildOut').innerHTML =
                    '<div class="mnr-msg err">' + M.esc(e.message) + '</div>' +
                    (e.data ? renderOut(e.data, persist) : '');
                bindOut();
                if (persist) load();
            })
                .then(function () { M.busy(btn, false); });
        });
    }

    /* ไฟล์ล่าสุดที่ประกอบได้ — เก็บไว้ให้ปุ่มดาวน์โหลด/คัดลอกหยิบใช้
       ไม่ฝังเนื้อไฟล์ลงใน attribute ของปุ่ม เพราะยาวหลักพันตัวอักษรต่อบรรทัด */
    var lastFile = null;

    function bindOut() {
        var box = $('buildOut');

        var dl = box.querySelector('[data-dl]');
        if (dl) {
            dl.addEventListener('click', function () {
                /* สร้างจริงแล้วและมีไฟล์บนดิสก์ = โหลดตัวจริงจากเซิร์ฟเวอร์
                   จะได้ไฟล์ไบต์ต่อไบต์เดียวกับที่จะส่งให้สายเรือ
                   ส่วนโหมดดูก่อน ยังไม่มีไฟล์บนดิสก์ จึงประกอบจากเนื้อที่ได้มา */
                if (lastFile && lastFile.onDisk && lastFile.batchNo) {
                    location.href = 'api_mnr.ashx?op=batch.file&batch=' +
                        encodeURIComponent(lastFile.batchNo);
                } else if (lastFile) {
                    M.download(lastFile.fileName || 'GATEIN.txt', lastFile.content || '');
                }
            });
        }

        var cp = box.querySelector('[data-cp]');
        if (cp) {
            cp.addEventListener('click', function () {
                if (lastFile) M.copy(lastFile.content || '');
            });
        }
    }

    function renderOut(d, persist) {
        var f = (d && d.files && d.files[0]) || null;
        if (!f) return '';

        lastFile = {
            fileName: f.fileName,
            batchNo: f.batchNo,
            content: f.content || '',
            /* เขียนลงดิสก์จริงเฉพาะตอน build และ FolderPath ตั้งไว้แล้วเท่านั้น */
            onDisk: !!(persist && f.filePath)
        };

        var errs = f.errors || [], warns = f.warnings || [];
        var h = '<section class="mnr-card"><header>' +
            '<h2>ผลการสร้างไฟล์ GATEIN</h2>' +
            (errs.length
                ? '<span class="mnr-tag reject">ข้าม ' + errs.length + ' ตู้</span>'
                : '<span class="mnr-tag sent">ครบทุกตู้</span>') +
            '<span style="flex:1"></span>' +
            (f.lineCount > 0
                ? '<button type="button" class="mnr-btn primary" data-dl>⬇ ดาวน์โหลดไฟล์</button> ' +
                  '<button type="button" class="mnr-btn" data-cp>📋 คัดลอก</button>'
                : '') +
            '</header><div class="body">';

        h += '<div class="mnr-kpis">' +
            kpi('จำนวนตู้ในไฟล์', M.n0(f.lineCount), 'บรรทัดละ 1 ตู้') +
            kpi('ความยาวต่อบรรทัด', M.n0(f.recordLength), 'ตัวอักษร ตามสเปก v1.07') +
            kpi('ขนาดไฟล์', M.n0(f.byteCount), 'ไบต์') +
            kpi('ชื่อไฟล์', M.esc(f.fileName || '—'),
                persist ? (f.filePath ? 'เขียนลงดิสก์แล้ว' : 'ยังไม่ได้เขียนดิสก์')
                    : 'ยังไม่ได้เขียนดิสก์ (โหมดดูก่อน)') +
            '</div>';


        if (errs.length) {
            h += '<div class="mnr-msg warn" style="margin-top:10px"><strong>ตู้ที่ถูกข้าม</strong>' +
                '<ul style="margin:6px 0 0 18px;padding:0">';
            errs.forEach(function (e) { h += '<li>' + M.esc(e) + '</li>'; });
            h += '</ul></div>';
        }
        if (warns.length) {
            h += '<div class="mnr-msg" style="margin-top:10px"><strong>ข้อสังเกต</strong>' +
                '<ul style="margin:6px 0 0 18px;padding:0">';
            warns.forEach(function (e) { h += '<li>' + M.esc(e) + '</li>'; });
            h += '</ul></div>';
        }

        /* เนื้อไฟล์ดิบ + ไม้บรรทัดนับตำแหน่งเหนือมัน (เหมือนหน้าเจนไฟล์ทดสอบ)
           ไม่มีไม้บรรทัด ตรวจด้วยตาว่าแต่ละช่องตรงคอลัมน์ไหมแทบไม่ได้เลย */
        if (f.content) {
            h += '<div style="margin-top:12px">' +
                '<div class="hint" style="margin-bottom:4px">เนื้อไฟล์' +
                (f.contentTruncated ? ' (แสดง 200 บรรทัดแรก)' : '') + '</div>' +
                '<div class="mnr-ruler">' +
                M.esc(M.ruler(Math.min(f.recordLength || 240, 240))) + '</div>' +
                '<div class="mnr-edi">' + M.esc(f.content) + '</div></div>';
        }

        h += '</div></section>';
        return h;
    }

    /* โครง kpi ต้องตรงกับ .mnr-kpi .lbl/.val/.sub ใน MnR.css */
    function kpi(label, value, sub) {
        return '<div class="mnr-kpi"><div class="lbl">' + M.esc(label) + '</div>' +
            '<div class="val">' + value + '</div>' +
            (sub ? '<div class="sub">' + M.esc(sub) + '</div>' : '') + '</div>';
    }

    if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', init);
    } else {
        init();
    }
})();
