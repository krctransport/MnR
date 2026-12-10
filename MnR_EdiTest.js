/* ============================================================================
   MnR_EdiTest.js — หน้าเจนไฟล์ EDI ทดสอบ + ตัวแกะบรรทัด

   2 โหมด
     fake  → api_mnr.ashx?op=edi.test     สร้างจากข้อมูลสมมติ ไม่แตะฐานข้อมูล EOR
     real  → api_mnr.ashx?op=edi.preview  ประกอบจากใบจริง แต่ไม่เขียนดิสก์ ไม่เปลี่ยนสถานะ
   ทั้งสองโหมดดาวน์โหลดไฟล์ได้ เพื่อเอาไปให้สายเรือตรวจก่อนเปิดใช้งานจริง
   ============================================================================ */
(function () {
    'use strict';

    var M = window.MnR;
    var $ = function (id) { return document.getElementById(id); };
    var layouts = {};

    function init() {
        /* ซ่อนเมนูที่เฉพาะ KRC เห็นได้ — ทำก่อนอย่างอื่นเสมอ
           ถ้าทำทีหลัง เมนูจะวาบขึ้นมาแล้วหายไป ซึ่งดูเหมือนระบบพัง
           นี่เป็นแค่การไม่รกตา การกันจริงอยู่ที่ api_mnr.ashx */
        M.applyScope();
        M.api('operators').then(function (list) {
            var h = '';
            for (var i = 0; i < list.length; i++) {
                h += '<option value="' + M.esc(list[i].OperatorCode) + '">' +
                    M.esc(list[i].OperatorCode) + '</option>';
            }
            $('op').innerHTML = h || '<option value="ONE">ONE</option>';
        }).catch(function (e) { M.msg('topMsg', 'err', e.message); });

        document.querySelectorAll('input[name="mode"]').forEach(function (r) {
            r.addEventListener('change', function () { paintMode(); clearResult(); });
        });
        paintMode();

        $('op').addEventListener('change', clearResult);
        $('btnGen').addEventListener('click', generate);
        $('btnFindEor').addEventListener('click', findEor);
        $('findCon').addEventListener('keydown', function (e) {
            if ((e.which || e.keyCode) === 13) { if (e.preventDefault) e.preventDefault(); findEor(); }
        });
        $('btnPhase1').addEventListener('click', phase1);
        $('btnSample').addEventListener('click', showSampleRef);
        $('btnDecode').addEventListener('click', decode);
        $('decIn').addEventListener('input', paintDecLen);
        $('decRec').addEventListener('change', paintDecLen);
        $('seedCon').addEventListener('input', function () {
            this.value = this.value.toUpperCase().replace(/[^A-Z0-9]/g, '');
        });
    }

    function mode() {
        var el = document.querySelector('input[name="mode"]:checked');
        return el ? el.value : 'fake';
    }

    function paintMode() {
        var m = mode();
        document.querySelectorAll('.mnr-f.fake').forEach(function (el) {
            el.classList.toggle('mnr-hide', m !== 'fake');
        });
        document.querySelectorAll('.mnr-f.real').forEach(function (el) {
            el.classList.toggle('mnr-hide', m !== 'real');
        });
    }

    /* สลับแหล่งข้อมูลแล้วต้องล้างผลของเดิมทิ้ง
       ไม่งั้นจะเห็นไฟล์ที่สร้างจากข้อมูลสมมติค้างอยู่ตอนเลือกโหมด EOR จริง
       แล้วเข้าใจผิดว่านั่นคือผลของใบจริง ซึ่งอันตรายมากถ้าเอาไปส่งให้สายเรือ */
    function clearResult() {
        $('out').innerHTML = '';
        $('decOut').innerHTML = '';
        $('decIn').value = '';
        $('decLen').textContent = '';
        lastFiles = [];
        M.msg('topMsg', '', '');
    }

    /* ======================================================================
       เฟสที่ 1 ของการทดลองกับ ONE
       ตั้งค่าให้ตรงเงื่อนไขที่ ONE แจ้ง (3 ใบ, แนบเฉพาะ WESTIM + WESTIMDT)
       แล้วเรียกตัวสร้างชุดเดียวกับโหมดข้อมูลสมมติ ไม่ได้เขียนฐานข้อมูลหรือส่งออกที่ไหน
       ====================================================================== */
    function phase1() {
        var r = document.querySelector('input[name="mode"][value="fake"]');
        if (r) { r.checked = true; paintMode(); }
        $('cnt').value = '3';
        /* 2 บรรทัดต่อใบ ทำให้ไฟล์ WESTIMDT มี 6 บรรทัด พอให้ ONE ตรวจได้ว่า
           การผูกบรรทัดกับหัวใบด้วย TRNSXN + REVISION + LINE ถูกต้อง */
        $('nln').value = '2';

        /* ตรวจก่อนว่า depot code ที่ตั้งไว้เป็นรหัสของบัญชี EDI จริง */
        var op = $('op').value;
        M.api('config', { query: { operator: op } }).then(function (c) {
            var dep = String(c.DepotCode || '').trim().toUpperCase();
            if (dep !== 'THLCHKRCA') {
                M.msg('topMsg', 'warn',
                    'รหัสลานที่ตั้งไว้คือ "' + (dep || '(ยังไม่ได้ตั้ง)') + '" ' +
                    'แต่ ONE ให้ใช้ THLCHKRCA สำหรับบัญชี EDI — ' +
                    'ไปแก้ที่หน้า "ตั้งค่า EDI" ก่อน ไม่งั้นไฟล์ที่ส่งไปจะไม่ตรงบัญชี');
            } else {
                /* ตัวสร้างออกให้ 3 ไฟล์เสมอ แต่เฟส 1 ที่ ONE ขอคือ WESTIM + WESTIMDT
                   ต้องบอกให้ชัด ไม่งั้นแนบ GATEIN ไปด้วยแล้วถูกตีกลับว่าส่งเกิน */
                M.msg('topMsg', 'ok',
                    'รหัสลาน THLCHKRCA ถูกต้อง — สร้างไฟล์เฟส 1 ให้แล้ว ' +
                    'เฟสนี้แนบเฉพาะ WESTIM กับ WESTIMDT เท่านั้น ' +
                    '(ไฟล์ GATEIN ที่สร้างมาด้วยใช้ตอนลงทะเบียนบัญชี และตอนแจ้งวันซ่อมเสร็จ)');
            }
            generate();
        }).catch(function (e) {
            M.msg('topMsg', 'err', e.message);
        });
    }

    /* ======================================================================
       สร้างไฟล์
       ====================================================================== */
    function generate() {
        var btn = $('btnGen');
        var op = $('op').value;
        M.busy(btn, true, 'กำลังสร้าง');
        $('out').innerHTML = '<div class="mnr-load"><span class="mnr-spin"></span>กำลังประกอบไฟล์…</div>';

        var p;
        if (mode() === 'fake') {
            p = M.api('edi.test', {
                body: {
                    operator: op,
                    count: Math.max(1, Math.round(num($('cnt').value))),
                    lines: Math.max(1, Math.round(num($('nln').value))),
                    container: $('seedCon').value.trim()
                }
            });
        } else {
            p = M.api('edi.preview', {
                query: { operator: op, no: $('nos').value.trim() }
            });
        }

        p.then(function (d) {
            $('out').innerHTML = renderResult(d, mode() === 'fake');
            bindResult(d);
            M.toast('สร้างไฟล์เรียบร้อย', 'ok');
        }).catch(function (e) {
            /* ถึงจะ fail ก็ยังมี data ติดมา เพราะบางใบผ่านบางใบไม่ผ่าน — โชว์ให้เห็นทั้งหมด */
            if (e.data && e.data.files) {
                $('out').innerHTML = '<div class="mnr-msg err">' + M.esc(e.message) + '</div>' +
                    renderResult(e.data, mode() === 'fake');
                bindResult(e.data);
            } else {
                $('out').innerHTML = '<div class="mnr-msg err">' + M.esc(e.message) + '</div>';
            }
        }).then(function () { M.busy(btn, false); });
    }

    var lastFiles = [];

    function renderResult(d, isFake) {
        lastFiles = d.files || [];
        var h = '';

        if (isFake) {
            h += '<div class="mnr-msg info">สร้างจากข้อมูลสมมติ ' + (d.estimateCount || 0) +
                ' ใบ × ' + (d.linesPerEstimate || 0) + ' บรรทัด — ' +
                'ไม่มีการเขียนลงฐานข้อมูลหรือดิสก์</div>';
        } else {
            h += '<div class="mnr-msg info">ประกอบจากEORจริง ' + (d.estimateCount || 0) +
                ' ใบ — ยังไม่ได้เขียนดิสก์ และสถานะใบไม่เปลี่ยน ' +
                'ถ้าจะส่งจริงให้ไปกดที่หน้า Monitor</div>';
        }

        if (d.errors && d.errors.length) {
            h += '<div class="mnr-msg err"><div><div>พบปัญหา ' + d.errors.length + ' จุด</div><ul>';
            for (var i = 0; i < d.errors.length; i++) h += '<li>' + M.esc(d.errors[i]) + '</li>';
            h += '</ul></div></div>';
        }
        if (d.warnings && d.warnings.length) {
            h += '<div class="mnr-msg warn"><div><div>ข้อควรระวัง ' + d.warnings.length + ' จุด</div><ul>';
            for (var j = 0; j < d.warnings.length; j++) h += '<li>' + M.esc(d.warnings[j]) + '</li>';
            h += '</ul></div></div>';
        }

        for (var k = 0; k < lastFiles.length; k++) {
            var f = lastFiles[k];
            var ok = (!f.errors || !f.errors.length) && f.lineCount > 0;
            h += '<section class="mnr-card">' +
                '<header>' +
                '<h2>' + M.esc(f.recordType) + '</h2>' +
                '<span class="hint">' + M.esc(f.fileName || '') + '</span>' +
                '<span style="flex:1"></span>' +
                (ok ? '<span class="mnr-tag sent">ผ่าน</span>'
                    : '<span class="mnr-tag reject">มีปัญหา</span>') +
                '</header>' +
                '<div class="body">' +
                '<div class="mnr-kpis" style="margin-bottom:12px">' +
                kpi('จำนวนบรรทัด', M.n0(f.lineCount), '') +
                kpi('ความยาวต่อบรรทัด', M.n0(f.recordLength), 'ตัวอักษร ตามสเปก') +
                kpi('ขนาดไฟล์', M.n0(f.byteCount), 'ไบต์') +
                '</div>';

            if (f.errors && f.errors.length) {
                h += '<div class="mnr-msg err"><div><ul>';
                for (var e = 0; e < f.errors.length; e++) h += '<li>' + M.esc(f.errors[e]) + '</li>';
                h += '</ul></div></div>';
            }

            h += '<div class="mnr-btns" style="margin-bottom:12px">' +
                '<button type="button" class="mnr-btn primary" data-dl="' + k + '">⬇ ดาวน์โหลด</button>' +
                '<button type="button" class="mnr-btn" data-cp="' + k + '">📋 คัดลอก</button>' +
                '<button type="button" class="mnr-btn ghost" data-dec="' + k + '">🔎 ส่งบรรทัดแรกไปแกะ</button>' +
                '</div>';

            /* ไม้บรรทัดนับตำแหน่งเหนือเนื้อไฟล์ — ไม่มีตัวนี้ตรวจคอลัมน์ด้วยตาไม่ได้เลย */
            h += '<div class="mnr-ruler">' + M.esc(M.ruler(Math.min(f.recordLength, 240))) + '</div>' +
                '<div class="mnr-edi">' + M.esc(f.content || '(ว่าง)') + '</div>';

            if (f.contentTruncated) {
                h += '<div class="note" style="margin-top:8px;color:var(--text-faint)">' +
                    'แสดงแค่ 200 บรรทัดแรก — ไฟล์ที่ดาวน์โหลดได้ก็เท่าที่แสดงนี้ ' +
                    'ถ้าต้องการครบทั้งไฟล์ให้สร้างจริงที่หน้า Monitor</div>';
            }
            h += '</div></section>';
        }
        return h;
    }

    function kpi(lbl, val, sub) {
        return '<div class="mnr-kpi"><div class="lbl">' + M.esc(lbl) + '</div>' +
            '<div class="val">' + val + '</div>' +
            (sub ? '<div class="sub">' + M.esc(sub) + '</div>' : '') + '</div>';
    }

    function bindResult() {
        $('out').querySelectorAll('[data-dl]').forEach(function (b) {
            b.addEventListener('click', function () {
                var f = lastFiles[Number(this.getAttribute('data-dl'))];
                M.download(f.fileName || 'edi.txt', f.content || '');
            });
        });
        $('out').querySelectorAll('[data-cp]').forEach(function (b) {
            b.addEventListener('click', function () {
                var f = lastFiles[Number(this.getAttribute('data-cp'))];
                M.copy(f.content || '');
            });
        });
        $('out').querySelectorAll('[data-dec]').forEach(function (b) {
            b.addEventListener('click', function () {
                var f = lastFiles[Number(this.getAttribute('data-dec'))];
                var first = String(f.content || '').replace(/\r/g, '').split('\n')[0] || '';
                $('decRec').value = f.recordType;
                $('decIn').value = first;
                paintDecLen();
                decode();
                $('decOut').scrollIntoView({ behavior: 'smooth', block: 'center' });
            });
        });
    }

    /* ======================================================================
       ตัวแกะบรรทัด
       ====================================================================== */
    function layout(rec) {
        if (layouts[rec]) return Promise.resolve(layouts[rec]);
        return M.api('layout', { query: { rec: rec } }).then(function (d) {
            layouts[rec] = d;
            return d;
        });
    }

    function paintDecLen() {
        var rec = $('decRec').value;
        var line = String($('decIn').value || '').replace(/[\r\n]+$/, '');
        layout(rec).then(function (d) {
            if (!line.length) {
                $('decLen').textContent = rec + ' ต้องยาว ' + d.recordLength + ' ตัวอักษร';
                return;
            }
            var diff = line.length - d.recordLength;
            $('decLen').textContent = 'วางมา ' + line.length + ' ตัวอักษร · สเปก ' + d.recordLength +
                (diff === 0 ? ' ✅ ตรง'
                    : diff > 0 ? ' ⚠️ เกิน ' + diff
                        : ' ⚠️ ขาด ' + (-diff) + ' (ช่องท้ายจะอ่านเป็นค่าว่าง)');
        }).catch(function () { });
    }

    function decode() {
        var rec = $('decRec').value;
        var line = String($('decIn').value || '').replace(/[\r\n]+$/, '');
        if (!line.length) { M.toast('วางบรรทัด EDI ลงในช่องก่อน', 'warn'); return; }

        layout(rec).then(function (d) {
            /* เติมช่องว่างให้ครบความยาวสเปก เพื่อ substring ไม่พลาดช่องท้าย */
            var s = line.length < d.recordLength
                ? line + ' '.repeat(d.recordLength - line.length)
                : line;

            var h = '<div class="mnr-tw" style="max-height:520px;overflow-y:auto">' +
                '<table class="mnr-tb"><thead><tr>' +
                '<th>#</th><th>ฟิลด์</th><th>ตำแหน่ง</th><th>ค่าที่อ่านได้</th>' +
                '<th>บังคับ</th><th>คำอธิบาย</th></tr></thead><tbody>';
            var blank = 0, filled = 0, miss = 0;

            for (var i = 0; i < d.fields.length; i++) {
                var f = d.fields[i];
                var raw = s.substr(f.pos - 1, f.width);
                var v = raw.trim();
                if (v.length) filled++; else blank++;
                /* ฟิลด์บังคับที่อ่านได้เป็นค่าว่าง = ไฟล์นี้สายเรือจะตีกลับ */
                var bad = (f.mou === 'M' && !v.length);
                if (bad) miss++;

                h += '<tr' + (bad ? ' style="background:var(--danger-soft)"' : '') + '>' +
                    '<td class="n">' + f.no + '</td>' +
                    '<td class="mono">' + M.esc(f.name) + '</td>' +
                    '<td class="n">' + f.pos + '–' + (f.pos + f.width - 1) + '</td>' +
                    '<td class="mono" style="white-space:pre">' +
                    (v.length ? '[' + M.esc(raw) + ']'
                        : '<span style="color:var(--text-faint)">(ว่าง)</span>') + '</td>' +
                    '<td>' + (f.mou === 'M' ? 'บังคับ' : f.mou === 'O' ? '-' : 'ไม่ใช้') + '</td>' +
                    '<td style="white-space:normal;max-width:320px">' + M.esc(f.desc) + '</td>' +
                    '</tr>';
            }
            h += '</tbody></table></div>';

            var head = miss > 0
                ? '<div class="mnr-msg err">ฟิลด์บังคับที่ยังว่าง ' + miss + ' ช่อง — ไฟล์นี้ยังส่งไม่ได้</div>'
                : '<div class="mnr-msg ok">ฟิลด์บังคับครบทุกช่อง</div>';
            head += '<div class="mnr-msg info">' + rec + ' · มีค่า ' + filled +
                ' ช่อง · ว่าง ' + blank + ' ช่อง · รวม ' + d.fields.length + ' ช่อง</div>';

            $('decOut').innerHTML = head + h;
        }).catch(function (e) {
            $('decOut').innerHTML = '<div class="mnr-msg err">' + M.esc(e.message) + '</div>';
        });
    }

    /* ไฟล์ตัวอย่างที่ ONE แนบมากับคู่มือ ใช้เป็นหลักอ้างอิงว่าตำแหน่งฟิลด์ถูก
       บรรทัดนี้คัดมาจาก WESTIMDTsample.txt ซึ่งยาว 386 ตัวอักษรพอดีตามสเปก */
    var SAMPLE = {
        /* ตัดมาท่อนละ 80 ตัวอักษร รวมแล้ว 386 ตัวอักษรพอดี ห้ามแก้ช่องว่าง */
        WESTIMDT: 'F        F        AABBBXYZA29338020080325NYKU3318463                            ' +
            '                                0.00 1AB  1FQMCOSKIXXX    0.00    0.00    0.00MM' +
            'T  0.0000           0.00ON                                                      ' +
            '                                                                                ' +
            '                                                                  '
    };

    function showSampleRef() {
        var line = SAMPLE.WESTIMDT;
        $('decRec').value = 'WESTIMDT';
        $('decIn').value = line;
        paintDecLen();
        decode();
        M.msg('topMsg', 'info',
            'นี่คือบรรทัดจากไฟล์ตัวอย่างที่ ONE แนบมากับคู่มือ (WESTIMDTsample.txt) ' +
            'ถ้าตารางด้านล่างแกะออกมาได้ค่าตรงทุกช่อง แปลว่าโครงสร้างที่ระบบใช้ตรงกับคู่มือ');
        $('decOut').scrollIntoView({ behavior: 'smooth', block: 'center' });
    }

    function num(v) {
        var x = parseFloat(String(v || '').replace(/,/g, ''));
        return isFinite(x) ? x : 0;
    }

    if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
    else init();


    /* ──────────────────────────────────────────────────────────────
       ค้นใบประเมินจากเลขตู้ แล้วให้เลือกว่าจะสร้างไฟล์ของใบไหน

       คนที่มาเจนไฟล์ถือเลขตู้มา ไม่ได้ถือเลขใบประเมิน (เลขใบระบบออกให้ทีหลัง)
       และตู้ใบหนึ่งมีได้หลาย EOR — ใบแก้ไข (revision) หรือเข้าลานคนละครั้ง
       จึงต้องเห็นทั้งหมดพร้อมวันที่/ยอด/สถานะ แล้วติ๊กเลือกเอง
       ไม่เดาให้ว่าใบไหน เพราะเลือกผิดคือส่งข้อมูลผิดใบให้สายเรือ
       ────────────────────────────────────────────────────────────── */
    function findEor() {
        var con = ($('findCon').value || '').trim().toUpperCase();
        var q = { operator: $('op').value };
        if (con) q.q = con;
        q.top = 50;

        var btn = $('btnFindEor');
        M.busy(btn, true, 'กำลังค้น');
        $('eorPick').innerHTML = '<div class="mnr-load"><span class="mnr-spin"></span>กำลังค้น…</div>';
        $('eorPickWrap').classList.remove('mnr-hide');

        M.api('estimate.list', { query: q }).then(function (rows) {
            if (!rows || !rows.length) {
                $('eorPick').innerHTML = '<div class="mnr-msg warn">' +
                    (con ? 'ไม่พบใบประเมินของตู้ ' + M.esc(con) : 'ไม่พบใบประเมินของสายเรือนี้') +
                    '</div>';
                return;
            }
            renderEorPick(rows);
        })['catch'](function (e) {
            $('eorPick').innerHTML = '<div class="mnr-msg err">' + M.esc(e.message) + '</div>';
        }).then(function () {
            M.busy(btn, false);
        });
    }

    function renderEorPick(rows) {
        var h = '<div class="mnr-tw"><table class="mnr-tb"><thead><tr>' +
                '<th style="width:34px"></th><th>เลขที่ EOR</th><th>ตู้</th><th>วันที่</th>' +
                '<th class="n">ยอด</th><th>สถานะ</th>' +
                '</tr></thead><tbody>';
        for (var i = 0; i < rows.length; i++) {
            var r = rows[i];
            var no = String(r.EstimateNo || '').trim();
            /* ใบที่ส่งไปแล้วยังเลือกได้ เพราะบางทีต้องสร้างซ้ำเพื่อส่งใหม่
               แต่ต้องเห็นสถานะชัด ๆ ก่อนตัดสินใจ ไม่ใช่เลือกไปแล้วค่อยรู้ */
            h += '<tr>' +
                 '<td><input type="checkbox" class="eorck" value="' + M.esc(no) + '" /></td>' +
                 '<td class="mono"><strong>' + M.esc(no) + '</strong></td>' +
                 '<td class="mono">' + M.esc((r.ContainerPrefix || '') + (r.ContainerNo || '')) + '</td>' +
                 '<td>' + M.dt(r.EstimateDate) + '</td>' +
                 '<td class="n">' + M.n2(r.AmtTotal) + '</td>' +
                 '<td>' + M.esc(r.EdiStatus || '') + '</td>' +
                 '</tr>';
        }
        h += '</tbody></table></div>' +
             '<div class="mnr-btns" style="margin-top:10px">' +
               '<button type="button" class="mnr-btn" id="eorAll">เลือกทั้งหมด</button>' +
               '<button type="button" class="mnr-btn ghost" id="eorNone">ไม่เลือกเลย</button>' +
             '</div>';
        $('eorPick').innerHTML = h;

        var boxes = $('eorPick').querySelectorAll('.eorck');
        function sync() {
            var pick = [];
            boxes.forEach(function (b) { if (b.checked) pick.push(b.value); });
            /* เขียนกลับลงช่อง "เลขที่ EOR" ซึ่งเป็นตัวที่ปุ่มสร้างไฟล์อ่านจริง
               ติ๊กเลือกจึงเป็นแค่ทางลัดของการพิมพ์เลขเอง ไม่ใช่กลไกแยกอีกชุด */
            $('nos').value = pick.join(',');
        }
        boxes.forEach(function (b) { b.addEventListener('change', sync); });
        $('eorAll').addEventListener('click', function () {
            boxes.forEach(function (b) { b.checked = true; });
            sync();
        });
        $('eorNone').addEventListener('click', function () {
            boxes.forEach(function (b) { b.checked = false; });
            sync();
        });

        /* เจอใบเดียวก็ติ๊กให้เลย ไม่ต้องให้แตะซ้ำ */
        if (boxes.length === 1) { boxes[0].checked = true; sync(); }
    }
})();
