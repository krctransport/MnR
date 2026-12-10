/* ============================================================================
   MnR_Config.js — หน้าตั้งค่าส่ง EDI
   อ่าน/เขียนผ่าน api_mnr.ashx?op=config และ config.save (ต้องสิทธิ์ ADMIN)
   พร้อมโชว์โครงสร้างฟิลด์จาก edi-layout.json ให้ตรวจย้อนกับคู่มือของ ONE ได้
   ============================================================================ */
(function () {
    'use strict';

    var M = window.MnR;
    var $ = function (id) { return document.getElementById(id); };

    /* ช่องที่เป็น input/select ธรรมดา — ชื่อ element id ตรงกับชื่อคอลัมน์ในตาราง */
    var TEXTS = ['ConfigName', 'DepotCode', 'LessorCode', 'ShopCode', 'TariffCode',
        'BaseCurrency', 'DefaultUom', 'FolderPath', 'ArchivePath', 'FilePattern',
        'FileEncoding', 'SftpHost', 'SftpUser', 'SftpRemoteDir', 'Remark',
        'UploadEmail', 'ReportEmail', 'AdminEmail', 'VendorCode',
        /* ส่งอีเมล — ONE รับไฟล์ทางนี้ทางเดียว */
        'SmtpHost', 'SmtpUser', 'SenderEmail', 'SenderName',
        'DataMailTo', 'MailCc', 'SubjectData', 'SubjectPhoto'];
    var NUMS = ['LabourRate', 'LabourTaxPct', 'MaterialTaxPct', 'SftpPort', 'SmtpPort'];
    var RADIOS = ['IsActive', 'Transport', 'LineEnding', 'PadTrailing', 'SendOnApprove', 'AutoSend'];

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
            /* เผื่อยังไม่มีสายเรือใดเลย ให้เพิ่มชุดใหม่ได้จากหน้านี้ */
            h += '<option value="__new">+ เพิ่มสายเรือใหม่…</option>';
            $('op').innerHTML = h;
            load();
        }).catch(function (e) { M.msg('topMsg', 'err', e.message); });

        $('op').addEventListener('change', function () {
            if (this.value === '__new') {
                var code = (prompt('รหัสสายเรือ (ตัวอักษรอังกฤษ เช่น ONE, MSK)') || '').trim().toUpperCase();
                if (!code) { this.selectedIndex = 0; return; }
                var o = document.createElement('option');
                o.value = code; o.textContent = code;
                this.insertBefore(o, this.options[this.options.length - 1]);
                this.value = code;
                clearForm();
                $('ConfigName').value = code;
                $('curOp').textContent = code + ' (ใหม่)';
                M.msg('topMsg', 'info', 'กรอกค่าแล้วกดบันทึก เพื่อสร้างชุดค่าตั้งของ ' + code);
                return;
            }
            load();
        });

        $('btnSave').addEventListener('click', save);
        $('btnMailTest').addEventListener('click', mailTest);
        $('btnReload').addEventListener('click', load);
        $('recSel').addEventListener('change', loadLayout);
        $('FilePattern').addEventListener('input', paintName);
        $('DepotCode').addEventListener('input', paintName);
        $('VendorCode').addEventListener('input', paintName);

        loadLayout();
    }

    function load() {
        var op = $('op').value;
        if (!op || op === '__new') return;
        $('curOp').textContent = op;
        M.msg('topMsg', '', '');

        M.api('config', { query: { operator: op } }).then(function (c) {
            for (var i = 0; i < TEXTS.length; i++) {
                var el = $(TEXTS[i]);
                if (el) el.value = c[TEXTS[i]] === null || c[TEXTS[i]] === undefined ? '' : String(c[TEXTS[i]]).trim();
            }
            for (var j = 0; j < NUMS.length; j++) {
                var e2 = $(NUMS[j]);
                if (e2) e2.value = c[NUMS[j]] === null || c[NUMS[j]] === undefined ? '' : c[NUMS[j]];
            }
            for (var k = 0; k < RADIOS.length; k++) setRadio(RADIOS[k], c[RADIOS[k]]);

            $('SftpPassword').value = '';
            $('pwState').textContent = c.HasSftpPassword
                ? 'มีรหัสผ่านเก็บไว้แล้ว — เว้นว่างไว้ถ้าไม่ต้องการเปลี่ยน'
                : 'ยังไม่ได้ตั้งรหัสผ่าน';

            /* รหัสผ่านอีเมลก็ไม่ส่งกลับมาเหมือนกัน บอกแค่ว่ามีเก็บไว้หรือยัง */
            $('SmtpPassword').value = '';
            $('smtpPwState').textContent = c.HasSmtpPassword
                ? 'มีรหัสผ่านเก็บไว้แล้ว — เว้นว่างไว้ถ้าไม่ต้องการเปลี่ยน'
                : 'ยังไม่ได้ตั้งรหัสผ่าน';
            $('SmtpSsl').value = (c.SmtpSsl === false || c.SmtpSsl === 0) ? '0' : '1';
            if (!$('SmtpPort').value) $('SmtpPort').value = '587';
            if (!$('SubjectData').value) $('SubjectData').value = 'ONE EDI Registration {DEPOT}';
            if (!$('SubjectPhoto').value) $('SubjectPhoto').value = '{DEPOT}-{EST}-{LINE}';
            mailPreview();

            $('curInfo').textContent = 'ลาน ' + (c.DepotCode || '—') +
                ' · เจ้าของตู้ ' + (c.LessorCode || '—') +
                ' · แก้ล่าสุด ' + (M.dt(c.UpdateDate) || M.dt(c.CreateDate) || '—') +
                ' โดย ' + ((c.UpdateUser || c.CreateUser || '—'));
            paintName();
        }).catch(function (e) {
            clearForm();
            M.msg('topMsg', 'warn', e.message + ' — กรอกค่าแล้วกดบันทึกเพื่อสร้างใหม่');
        });
    }

    function clearForm() {
        TEXTS.concat(NUMS).forEach(function (n) { if ($(n)) $(n).value = ''; });
        $('SftpPassword').value = '';
        $('FilePattern').value = '{REC}_{DEPOT}_{yyyy}{MM}{dd}{HH}{mm}{ss}.txt';
        $('BaseCurrency').value = 'THB';
        $('LabourTaxPct').value = '7';
        $('MaterialTaxPct').value = '7';
        $('SftpPort').value = '22';
        $('DefaultUom').value = 'MMT';
        $('FileEncoding').value = 'ASCII';
        paintName();
    }

    function setRadio(name, val) {
        var v = val;
        if (v === true) v = '1';
        else if (v === false) v = '0';
        else if (v === null || v === undefined) return;
        else v = String(v).trim();
        var el = document.querySelector('input[name="' + name + '"][value="' + v + '"]');
        if (el) el.checked = true;
    }

    function getRadio(name) {
        var el = document.querySelector('input[name="' + name + '"]:checked');
        return el ? el.value : '';
    }

    /* แสดงตัวอย่างชื่อไฟล์ที่จะได้จริง ให้เห็นผลก่อนบันทึก */
    function paintName() {
        var p = $('FilePattern').value || '';
        var d = new Date();
        var pad = function (n) { return String(n).padStart(2, '0'); };
        var out = p.replace(/\{REC\}/g, 'WESTIM')
            .replace(/\{DEPOT\}/g, ($('DepotCode').value || 'DEPOT').toUpperCase())
            .replace(/\{yyyy\}/g, d.getFullYear())
            .replace(/\{MM\}/g, pad(d.getMonth() + 1))
            .replace(/\{dd\}/g, pad(d.getDate()))
            .replace(/\{HH\}/g, pad(d.getHours()))
            .replace(/\{mm\}/g, pad(d.getMinutes()))
            .replace(/\{ss\}/g, pad(d.getSeconds()))
            .replace(/\{SEQ\}/g, '00001');
        $('nameSample').textContent = 'ตัวอย่างชื่อไฟล์ที่จะได้: ' + (out || '(ยังไม่ได้กำหนด)');

        /* หัวเรื่องอีเมลส่งรูป — รหัสผู้ขายคือ 4 ตัวท้ายของรหัสลานถ้าไม่ได้กรอกไว้ */
        var dep = ($('DepotCode').value || '').toUpperCase();
        var ven = ($('VendorCode').value || '').toUpperCase() || dep.slice(-4);
        var el = $('subjSample');
        if (el) el.textContent = ven ? ('  ตัวอย่าง: ' + ven + '-' + dep + '00001-1') : '';
    }

    function save() {
        var op = $('op').value;
        if (!op || op === '__new') { M.toast('เลือกสายเรือก่อน', 'warn'); return; }
        if (!$('DepotCode').value.trim()) {
            M.msg('topMsg', 'err', 'ต้องใส่รหัสลาน (DepotCode) — ระบบใช้ค่านี้ออกเลขที่ EORและใส่ในไฟล์ EDI');
            $('DepotCode').focus();
            return;
        }

        var body = { OperatorCode: op };
        TEXTS.forEach(function (n) { if ($(n)) body[n] = $(n).value.trim(); });
        NUMS.forEach(function (n) { if ($(n)) body[n] = num($(n).value); });
        RADIOS.forEach(function (n) { body[n] = getRadio(n); });
        /* ส่งรหัสผ่านไปเฉพาะเมื่อกรอกใหม่ — ค่าว่างฝั่งเซิร์ฟเวอร์แปลว่า "ไม่เปลี่ยน" */
        if ($('SftpPassword').value) body.SftpPassword = $('SftpPassword').value;
        if ($('SmtpPassword').value) body.SmtpPassword = $('SmtpPassword').value;
        body.SmtpSsl = ($('SmtpSsl').value === '1');

        var btn = $('btnSave');
        M.busy(btn, true, 'กำลังบันทึก');
        M.api('config.save', { body: body }).then(function () {
            M.msg('topMsg', 'ok', 'บันทึกค่าตั้งของ ' + op + ' แล้ว');
            M.toast('บันทึกแล้ว', 'ok');
            /* ล้างรหัส CEDEX ที่แคชไว้ เพราะค่าตั้งต้นอย่างหน่วยวัดอาจเปลี่ยน */
            try { sessionStorage.clear(); } catch (e) { }
            load();
        }).catch(function (e) {
            M.msg('topMsg', 'err', e.message);
        }).then(function () { M.busy(btn, false); });
    }

    /* ======================================================================
       อีเมล
       ====================================================================== */

    /* สรุปให้เห็นว่าถ้าส่งจริงจะออกไปจากใคร ถึงใคร หัวเรื่องว่าอะไร
       อ่านจากฝั่งเซิร์ฟเวอร์ ไม่ใช่จากช่องบนหน้าจอ เพื่อให้เห็นค่าที่บันทึกไว้จริง
       (ค่าที่พิมพ์ค้างไว้แต่ยังไม่กดบันทึก จะไม่ถูกใช้ตอนส่ง) */
    function mailPreview() {
        var op = $('op').value;
        if (!op || op === '__new') return;

        M.api('mail.preview', { query: { operator: op } }).then(function (d) {
            var rows =
                '<tr><th>ส่งจาก</th><td>' + M.esc(d.senderEmail || '(ยังไม่ได้ตั้ง)') +
                    (d.senderName ? ' (' + M.esc(d.senderName) + ')' : '') + '</td></tr>' +
                '<tr><th>ไฟล์ EDI ส่งถึง</th><td>' + M.esc(d.dataMailTo || '(ยังไม่ได้ตั้ง)') + '</td></tr>' +
                (d.mailCc ? '<tr><th>สำเนาถึง</th><td>' + M.esc(d.mailCc) + '</td></tr>' : '') +
                '<tr><th>หัวเรื่องไฟล์ EDI</th><td class="mono">' + M.esc(d.subjectDataSample) + '</td></tr>' +
                '<tr><th>หัวเรื่องอีเมลรูป</th><td class="mono">' + M.esc(d.subjectPhotoSample) + '</td></tr>' +
                '<tr><th>เซิร์ฟเวอร์</th><td>' + M.esc(d.smtpHost || '(ยังไม่ได้ตั้ง)') +
                    ':' + M.esc(d.smtpPort) + (d.smtpSsl ? ' · เข้ารหัส' : ' · ไม่เข้ารหัส') + '</td></tr>';

            var h = '<div class="mnr-tw"><table class="mnr-kv">' + rows + '</table></div>';
            if (!d.ready) {
                h = '<div class="mnr-msg warn"><div><div>ยังส่งอีเมลไม่ได้ — ขาด ' +
                    M.esc((d.missing || []).join(', ')) + '</div></div></div>' + h;
            }
            $('mailPrev').innerHTML = h;
        })['catch'](function (e) {
            $('mailPrev').innerHTML = '<div class="mnr-msg err">' + M.esc(e.message) + '</div>';
        });
    }

    /* ส่งอีเมลทดสอบจริง ไปหาที่อยู่ที่เราระบุเอง ไม่ใช่ของสายเรือ
       ใช้ค่าที่ "บันทึกไว้แล้ว" เสมอ จึงต้องกดบันทึกก่อนถ้าเพิ่งแก้ค่า */
    function mailTest() {
        var op = $('op').value;
        if (!op || op === '__new') { M.toast('เลือกสายเรือก่อน', 'warn'); return; }

        var to = ($('testTo').value || '').trim();
        if (!to) {
            M.toast('ใส่อีเมลปลายทางที่จะใช้ทดสอบก่อน', 'warn');
            $('testTo').focus();
            return;
        }

        var btn = $('btnMailTest');
        M.busy(btn, true, 'กำลังส่ง');
        M.api('mail.test', {
            body: {
                operator: op,
                to: to,
                /* เว้นว่าง = ใช้ผู้ส่งที่บันทึกไว้ ไม่ส่ง key ที่เป็นค่าว่างไปให้สับสน */
                from: ($('testFrom').value || '').trim(),
                kind: $('testKind').value
            }
        }).then(function (d) {
            M.msg('topMsg', 'ok',
                'ส่งอีเมลทดสอบแล้ว — จาก ' + d.from + ' ถึง ' + d.to +
                ' หัวเรื่อง "' + d.subject + '"' +
                (d.attachmentCount ? ' แนบไฟล์ ' + d.attachmentCount + ' ไฟล์' : ''));
            M.toast('ส่งแล้ว — ไปเช็คกล่องขาเข้า', 'ok', 4000);
        })['catch'](function (e) {
            /* ข้อความจาก SMTP มักยาวและเป็นอังกฤษ แสดงเต็ม ๆ เพราะเป็นเบาะแสเดียว
               ที่บอกได้ว่าติดที่รหัสผ่าน พอร์ต หรือเซิร์ฟเวอร์ปฏิเสธ relay */
            M.msg('topMsg', 'err', e.message);
        }).then(function () {
            M.busy(btn, false);
            mailPreview();
        });
    }
    /* ======================================================================
       โครงสร้างฟิลด์ EDI
       ====================================================================== */
    function loadLayout() {
        var rec = $('recSel').value;
        var tb = $('layoutTb').querySelector('tbody');
        tb.innerHTML = '<tr><td colspan="7"><div class="mnr-load"><span class="mnr-spin"></span></div></td></tr>';

        M.api('layout', { query: { rec: rec } }).then(function (d) {
            var m = 0, o = 0, u = 0;
            var h = '';
            for (var i = 0; i < d.fields.length; i++) {
                var f = d.fields[i];
                if (f.mou === 'M') m++; else if (f.mou === 'O') o++; else u++;
                var w = f.width + (f.dec ? ',' + f.dec : '');
                h += '<tr>' +
                    '<td class="n">' + f.no + '</td>' +
                    '<td class="mono">' + M.esc(f.name) + '</td>' +
                    '<td class="n">' + f.pos + '–' + (f.pos + f.width - 1) + '</td>' +
                    '<td class="n">' + w + '</td>' +
                    '<td>' + typeName(f.type) + '</td>' +
                    '<td>' + mouTag(f.mou) + '</td>' +
                    '<td style="white-space:normal;max-width:360px">' + M.esc(f.desc) + '</td>' +
                    '</tr>';
            }
            tb.innerHTML = h;
            $('layoutInfo').textContent =
                rec + ' — 1 บรรทัดยาว ' + d.recordLength + ' ตัวอักษร · ' +
                d.fields.length + ' ฟิลด์ (บังคับ ' + m + ' · ไม่บังคับ ' + o + ' · ไม่ใช้ ' + u + ')';
        }).catch(function (e) {
            tb.innerHTML = '';
            $('layoutInfo').textContent = e.message;
        });
    }

    function typeName(t) {
        return { C: 'C ตัวอักษร', N: 'N ตัวเลข', D: 'D วันที่', L: 'L T/F' }[t] || t;
    }

    function mouTag(m) {
        if (m === 'M') return '<span class="mnr-tag reject">บังคับ</span>';
        if (m === 'O') return '<span class="mnr-tag new">ไม่บังคับ</span>';
        return '<span class="mnr-tag hold">ไม่ใช้</span>';
    }

    function num(v) {
        var x = parseFloat(String(v || '').replace(/,/g, ''));
        return isFinite(x) ? x : 0;
    }

    if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
    else init();

})();
