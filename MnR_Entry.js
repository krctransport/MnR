/* ============================================================================
   MnR_Entry.js — ตรรกะหน้าคีย์ EOR (Estimate & Repair Order)

   แนวคิดการคีย์ที่เลือกใช้ และเหตุผล
   ----------------------------------------------------------------------------
   1) เริ่มจาก "เลขตู้" ไม่ใช่เลขใบงาน
      คนคีย์ยืนอยู่หน้าตู้จริง สิ่งที่อ่านได้ทันทีคือเลขตู้ ระบบจึงเอาเลขตู้
      ไปค้น Gate-In แล้วเติมหัวใบให้เองทั้งหมด (สายเรือ ขนาด น้ำหนัก เรือ เที่ยว)
      เหลือให้คนยืนยันไม่กี่ช่อง
   2) ตรวจเช็คดิจิตตู้ทันทีที่พิมพ์ครบ 11 ตัว
      พิมพ์ผิดตัวเดียวแล้วคีย์ไปทั้งใบ = ต้องลบทิ้งทำใหม่ จับให้ได้ตั้งแต่ต้น
   3) บรรทัดซ่อมคีย์ในแผ่นเลื่อนขึ้นจากล่าง เลือกด้วยการ "แตะชิป" ทุกช่อง
      บนมือถือ dropdown ต้องแตะ 2-3 ครั้งและบังจอ ชิปแตะครั้งเดียวเห็นทุกตัวเลือก
      ลำดับชิปเรียงตามที่ช่างเดินตรวจจริง: อยู่ตรงไหน → ชิ้นอะไร → เสียแบบไหน → ซ่อมยังไง
   4) ยอดรวมติดล่างจอตลอดเวลา ไม่ต้องเลื่อนลงไปดู
   5) ยอดที่ฝั่งนี้คำนวณใช้ "แสดงให้ดูเท่านั้น" ตอนบันทึก เซิร์ฟเวอร์คำนวณใหม่เองเสมอ
      จากบรรทัดที่ส่งไป — ตัวเลขเงินต้องไม่เชื่อค่าที่มาจากเบราว์เซอร์
   ============================================================================ */
(function () {
    'use strict';

    var M = window.MnR;

    /* สถานะทั้งหน้าอยู่ใน 2 ตัวนี้ */
    var H = {};        /* หัวใบ */
    var L = [];        /* บรรทัดซ่อม */
    var editIdx = -1;  /* บรรทัดที่กำลังแก้ -1 = เพิ่มใหม่ */
    var codes = null;
    var cfgCache = {};
    var me = {};       /* ข้อมูลคนที่ login — ใช้ SubCode เติมช่องหมายเหตุ */

    var $ = function (id) { return document.getElementById(id); };

    /* ======================================================================
       เริ่มต้น
       ====================================================================== */
    function init() {
        /* ซ่อนเมนูที่เฉพาะ KRC เห็นได้ ก่อนอย่างอื่นเสมอ
           ถ้าทำทีหลัง ผู้ใช้จะเห็นเมนูวาบขึ้นมาแล้วหายไป 
           ซึ่งดูเหมือนระบบพัง */
        M.applyScope();
        initConMeta();
        $('estDate').value = M.ymd();

        M.api('operators').then(function (list) {
            var h = '';
            for (var i = 0; i < list.length; i++) {
                if (!list[i].IsActive) continue;
                h += '<option value="' + M.esc(list[i].OperatorCode) + '">' +
                    M.esc(list[i].OperatorCode) + ' — ' + M.esc(list[i].ConfigName) + '</option>';
            }
            $('op').innerHTML = h || '<option value="">ยังไม่ได้ตั้งค่าสายเรือใด</option>';
            if (!h) {
                M.msg('topMsg', 'warn',
                    'ยังไม่มีสายเรือที่ตั้งค่า EDI ไว้ — ไปตั้งที่หน้า "ตั้งค่า EDI" ก่อน');
            }
            return loadCodesFor($('op').value);
        }).catch(function (e) {
            M.msg('topMsg', 'err', e.message);
        });

        /* ใครกำลังใช้งานอยู่ — เอา SubCode มาเติมช่องหมายเหตุให้ตามผู้รับเหมาที่ login */
        M.api('me').then(function (d) {
            me = d || {};
            if (me.subCode) {
                /* เติมเฉพาะตอนที่ยังว่าง จะได้ไม่ทับค่าที่คนคีย์พิมพ์เอง
                   และไม่ทับของใบเดิมที่โหลดมาแก้ */
                if (!$('note').value) $('note').value = me.subCode;
            }
        }).catch(function () { /* อ่านไม่ได้ก็ไม่เป็นไร คนคีย์พิมพ์เองได้ */ });

        /* โหลดใบเดิมมาแก้ ถ้ามี ?no= ใน URL */
        var no = new URLSearchParams(location.search).get('no');
        if (no) loadEstimate(no);

        bind();
    }

    function loadCodesFor(op) {
        return M.codes(op).then(function (d) {
            codes = d;
            return M.api('config', { query: { operator: op } });
        }).then(function (cfg) {
            cfgCache[op] = cfg;
            if (!H.EstimateNo) {
                /* ค่าตั้งต้นจาก config ของสายเรือ ให้คนคีย์ไม่ต้องกรอกซ้ำทุกใบ */
                if (!$('rate').value) $('rate').value = M.n2(cfg.LabourRate || 0);
                $('curr').value = cfg.BaseCurrency || 'THB';
                $('ltax').value = (cfg.LabourTaxPct != null ? cfg.LabourTaxPct : 7);
                $('mtax').value = (cfg.MaterialTaxPct != null ? cfg.MaterialTaxPct : 0);
            }
        }).catch(function (e) {
            M.msg('topMsg', 'err', e.message);
        });
    }

    function bind() {
        $('btnFind').addEventListener('click', findContainer);
        $('btnClear').addEventListener('click', resetAll);
        $('btnAddLine').addEventListener('click', addLine);
        $('btnLineOk').addEventListener('click', commitLine);
        $('btnLineDel').addEventListener('click', deleteLine);
        $('btnSave').addEventListener('click', function () { save(false); });
        $('btnDraft').addEventListener('click', function () { save(true); });
        $('btnReset').addEventListener('click', resetAll);
        $('btnPrint').addEventListener('click', openSlip);
        $('btnSortLines').addEventListener('click', askSortLines);
        $('btnApprove').addEventListener('click', approve);
        $('op').addEventListener('change', function () { loadCodesFor(this.value); });

        /* ── หุบ/กางการ์ด EOR Info. ──
           หุบไว้ตั้งแต่แรก เพราะข้อมูลหัวใบส่วนใหญ่ระบบเติมให้เองตอนค้นตู้
           คนคีย์จึงไม่ได้แตะทุกใบ การกางค้างไว้ดันรายการซ่อม (ซึ่งเป็นงานจริง)
           ตกไปอยู่ท้ายจอ ต้องเลื่อนผ่านทุกรอบ
           สรุปย่อบนหัวการ์ดทำให้รู้ได้โดยไม่ต้องกางว่าข้างในกรอกอะไรไว้ */
        $('headToggle').addEventListener('click', toggleHead);
        $('headToggle').addEventListener('keydown', function (e) {
            var k = e.which || e.keyCode;
            if (k === 13 || k === 32) { if (e.preventDefault) e.preventDefault(); toggleHead(); }
        });

        /* ปุ่มกล้องทุกปุ่มในหน้า ผูกครั้งเดียวแบบ delegate
           ปุ่มในตารางคีย์ถูกวาดใหม่ทุกครั้งที่ renderGrid() จึงผูกตรง ๆ ไม่ได้
           ตัวปุ่มบอกเองว่าเป็นรูปอะไรผ่าน data-kind และบรรทัดไหนผ่าน data-row */
        document.addEventListener('click', function (e) {
            var btn = e.target.closest ? e.target.closest('[data-shot]') : null;
            if (!btn) return;
            if (e.preventDefault) e.preventDefault();
            askShot(btn);
        });

        /* ตรวจเลขตู้ระหว่างพิมพ์ */
        $('con').addEventListener('input', function () {
            this.value = this.value.toUpperCase().replace(/[^A-Z0-9]/g, '');
            checkCon();
            /* ครบ 11 ตัวและเช็คดิจิตผ่าน ค้นให้เลยไม่ต้องให้กดปุ่ม */
            if (this.value.length === 11 && M.conValid(this.value)) findContainer();
        });
        $('con').addEventListener('keydown', function (e) {
            if (e.key === 'Enter') { e.preventDefault(); findContainer(); }
        });

        /* MM/YY ใส่ทับขีดให้เอง ลดการพิมพ์ */
        $('built').addEventListener('input', function () {
            var v = this.value.replace(/[^0-9]/g, '');
            if (v.length > 2) v = v.substring(0, 2) + '/' + v.substring(2, 4);
            this.value = v;
        });

        /* คิดยอดบรรทัดสดในแผ่น */
        ['lnRep', 'lnHrs', 'lnMat'].forEach(function (id) {
            $(id).addEventListener('input', paintLineCalc);
        });

        /* ──────────────────────────────────────────────────────────────
           เตือนก่อนออกจากหน้าทั้งที่ยังไม่บันทึก

           ⚠ กล่อง "Leave site?" ของเบราว์เซอร์ เปลี่ยนหน้าตาไม่ได้เลย
             เบราว์เซอร์ตั้งใจล็อกไว้ เพราะถ้าเว็บวาดเองได้ จะมีคนทำกล่องปลอม
             หลอกไม่ให้ผู้ใช้ปิดแท็บ และ beforeunload ก็รอ Promise ไม่ได้
             จึงเรียก SweetAlert ที่ทำงานแบบ async ตรงนั้นไม่ได้

           ทางออก: ดักที่ "การกดลิงก์ในเว็บ" ซึ่งเป็นทางออกจากหน้าที่คนใช้จริง
           เกือบทุกครั้ง (เมนูบน แถบเมนูล่าง ลิงก์ในตาราง) แล้วถามด้วยกล่องสวย
           ส่วน beforeunload เก็บไว้เป็นตาข่ายรองสำหรับการปิดแท็บ/กดรีเฟรช
           ซึ่งเป็นกรณีที่เบราว์เซอร์ไม่ยอมให้เราแทรกอะไรได้เลย
           ────────────────────────────────────────────────────────────── */
        document.addEventListener('click', function (e) {
            if (!e.target.closest) return;
            var a = e.target.closest('a[href]');
            if (!a) return;
            if (!isDirty()) return;

            /* ลิงก์ที่ไม่ได้พาออกจากหน้า — ปล่อยผ่าน */
            var href = a.getAttribute('href') || '';
            if (!href || href.charAt(0) === '#') return;
            if (a.target && a.target !== '_self') return;
            if (/^(mailto:|tel:|javascript:)/i.test(href)) return;
            if (e.metaKey || e.ctrlKey || e.shiftKey || e.button !== 0) return;

            e.preventDefault();
            askLeave(function () { location.href = a.href; });
        }, true);

        window.addEventListener('beforeunload', function (e) {
            /* ตาข่ายรองสำหรับปิดแท็บ/รีเฟรช — หน้าตาเปลี่ยนไม่ได้ตามที่อธิบายข้างบน */
            if (!isDirty()) return;
            e.preventDefault();
            e.returnValue = '';
        });
    }

    var dirty = false;
    function markDirty() { dirty = true; }

    /* "ยังมีของที่ยังไม่ได้เก็บ" = ข้อมูลที่คีย์ค้าง หรือรูปที่ถ่ายแล้วยังไม่อัปโหลด */
    function isDirty() { return dirty || pending.length > 0; }

    /* กล่องถามก่อนออกจากหน้า — บอกให้ชัดว่ากำลังจะเสียอะไร
       รูปที่ถ่ายไว้แล้วยังไม่บันทึกนับแยก เพราะกู้คืนไม่ได้เลย ต้องเดินไปถ่ายใหม่ */
    function askLeave(go) {
        var lost = [];
        if (L.length) lost.push('รายการซ่อม ' + L.length + ' บรรทัด');
        if (pending.length) lost.push('รูปที่ถ่ายไว้ ' + pending.length + ' รูป');

        M.confirm({
            icon: 'warning',
            danger: true,
            title: 'ออกจากหน้านี้?',
            html: '<div style="text-align:left;line-height:1.75">' +
                    'ยังไม่ได้บันทึก ออกไปตอนนี้ข้อมูลจะหายทั้งหมด' +
                    (lost.length
                        ? '<div style="margin-top:10px;padding:10px 12px;border-radius:10px;' +
                          'background:#fee2e2;color:#991b1b;font-weight:700">' +
                          'ที่จะหาย: ' + M.esc(lost.join(' · ')) + '</div>'
                        : '') +
                    '<div style="margin-top:10px;font-size:13.5px;color:#475569">' +
                      'ถ้ายังคีย์ไม่เสร็จ กด "อยู่ต่อ" แล้วกดปุ่ม Draft เพื่อเก็บงานไว้ก่อนได้' +
                    '</div>' +
                  '</div>',
            confirmButtonText: 'ออกไปเลย',
            cancelButtonText: 'อยู่ต่อ'
        }).then(function (ok) {
            if (!ok) return;
            /* ปิด beforeunload ไว้ ไม่งั้นจะโดนถามซ้ำด้วยกล่องของเบราว์เซอร์อีกรอบ */
            dirty = false;
            pending = [];
            go();
        });
    }

    /* ======================================================================
       ขั้นที่ 1 — ค้นตู้
       ====================================================================== */
    /* บอกเฉพาะตอนที่มีอะไรต้องเตือน
       ถูกต้องแล้วไม่ต้องขึ้นข้อความชมตัวเอง — ขอบช่องเขียวพอแล้ว
       ข้อความที่ขึ้นทุกครั้งไม่ว่าถูกหรือผิด คนจะเลิกอ่านภายในวันเดียว */
    function checkCon() {
        var v = $('con').value;
        var note = $('conNote');
        var el = $('con');
        el.classList.remove('bad', 'ok');

        function hide() { note.classList.add('mnr-hide'); note.textContent = ''; }
        function show(msg) { note.classList.remove('mnr-hide'); note.textContent = msg; }

        if (v.length === 0) { hide(); return; }
        if (v.length < 11) { hide(); return; }

        if (M.conValid(v)) { el.classList.add('ok'); hide(); return; }

        var cd = M.checkDigit(v);
        el.classList.add('bad');
        show(cd >= 0
            ? 'เช็คดิจิตไม่ตรง ตัวสุดท้ายควรเป็น ' + cd + ' — ตรวจดูอีกครั้ง'
            : 'รูปแบบไม่ใช่เลขตู้ (ตัวอักษร 4 ตัว + เลข 7 ตัว)');
    }

    function findContainer() {
        var con = $('con').value.trim();
        if (!con) { M.toast('ใส่เลขตู้ก่อน', 'warn'); $('con').focus(); return; }

        var btn = $('btnFind');
        M.busy(btn, true, 'กำลังค้น');
        $('findResult').innerHTML = '<div class="mnr-load"><span class="mnr-spin"></span>กำลังค้นหา…</div>';

        M.api('lookup', { query: { container: con } }).then(function (rows) {
            if (!rows.length) {
                notFound(con);
                return;
            }
            /* ตู้ที่มี EOR ของผู้รับเหมารายอื่นอยู่แล้ว — หยุดตรงนี้
               ปล่อยให้คีย์ต่อจะได้ใบซ้ำของตู้เดียวกันจากสองเจ้า แล้วสายเรือ
               ได้ใบประเมินสองใบของแผลเดียวกัน ซึ่งแก้ทีหลังยากมาก
               คน KRC ไม่โดนกั้น เพราะต้องดูได้ทุกราย */
            var clash = otherSubEor(rows);
            if (clash) { blockedByOtherSub(con, clash); return; }

            $('findResult').innerHTML = renderFound(rows);
            /* เจอใบเดียว เลือกให้เลย ไม่ต้องให้แตะซ้ำ */
            if (rows.length === 1) pick(rows[0]);
        }).catch(function (e) {
            $('findResult').innerHTML = '<div class="mnr-msg err">' + M.esc(e.message) + '</div>';
        }).then(function () {
            M.busy(btn, false);
        });
    }

    /* ======================================================================
       ไม่พบตู้
       เงื่อนไขค้นคือ ContainerStatus <> 'GO' คือ "ยังอยู่ในลาน"
       ไม่พบจึงมีได้ 3 สาเหตุ ซึ่งต้องบอกให้ครบ ไม่ใช่แค่ว่า "ไม่พบ"
       แล้วปล่อยให้คนคีย์เดาว่าพิมพ์ผิดหรือข้อมูลยังไม่เข้า
       ไม่บล็อกการคีย์ต่อ — ข้อมูล Gate-In เข้าช้ากว่าตู้ถึงลานเป็นเรื่องปกติ
       แต่ต้องให้เขา "ตั้งใจเลือก" ที่จะคีย์มือ ไม่ใช่ไหลไปเองโดยไม่รู้ตัว
       ====================================================================== */
    /* หาแถวที่มี EOR อยู่แล้วและเจ้าของเป็นผู้รับเหมาคนละรายกับที่ login
       คืน null เมื่อไม่มีปัญหา หรือเมื่อคนที่ login เป็น KRC (ดูได้ทุกราย) */
    function otherSubEor(rows) {
        /* ยังโหลดข้อมูลผู้ใช้ไม่เสร็จ = ยังไม่รู้ว่าเราเป็นใคร อย่าเพิ่งตัดสิน
           ถ้าบล็อกตอนนี้จะบล็อกคน KRC ไปด้วยในจังหวะที่หน้าเพิ่งเปิด
           ไม่ใช่ช่องโหว่ เพราะฝั่งเซิร์ฟเวอร์กัน estimate.get ไว้อีกชั้น */
        if (!me || !me.subCode || me.isKrc) return null;
        var mine = (me.subCode || '').toUpperCase();
        for (var i = 0; i < rows.length; i++) {
            var r = rows[i];
            var est = (r.ExistingEstimateNo || '').trim();
            if (!est) continue;
            var owner = (r.ExistingSubCode || '').trim().toUpperCase();
            if (owner && owner !== mine) {
                return { est: est, owner: owner, con: r.FullNo };
            }
        }
        return null;
    }

    function blockedByOtherSub(con, c) {
        $('findResult').innerHTML = '';
        M.alert({
            icon: 'warning',
            title: 'ตู้ของผู้รับเหมารายอื่น',
            html: '<div style="text-align:left;line-height:1.8">' +
                    '<table class="mnr-kv">' +
                      '<tr><th>เลขตู้</th><td>' + M.esc(c.con || con) + '</td></tr>' +
                      '<tr><th>เลขที่ EOR</th><td>' + M.esc(c.est) + '</td></tr>' +
                      '<tr><th>ผู้รับเหมา</th><td><b>' + M.esc(c.owner) + '</b></td></tr>' +
                    '</table>' +
                    '<div style="margin-top:12px">' +
                      'ตู้นี้มีใบ EOR ของผู้รับเหมา <b>' + M.esc(c.owner) + '</b> อยู่แล้ว ' +
                      'คุณจึงดูหรือแก้ไขใบนี้ไม่ได้' +
                    '</div>' +
                    '<div style="margin-top:8px;font-size:13px;opacity:.8">' +
                      'ถ้าคิดว่าเป็นความผิดพลาด กรุณาแจ้งฝ่าย M&amp;R ของ KRC' +
                    '</div>' +
                  '</div>',
            confirmButtonText: 'เข้าใจแล้ว'
        });
        M.msg('topMsg', 'warn',
            'ตู้ ' + M.esc(c.con || con) + ' เป็นของผู้รับเหมา ' + M.esc(c.owner) +
            ' — ดู EOR ไม่ได้');
    }

    function notFound(con) {
        $('findResult').innerHTML = '';

        var body =
            '<div style="text-align:left">' +
              '<table class="mnr-kv"><tr><th>เลขตู้ที่ค้น</th><td>' + M.esc(con) + '</td></tr>' +
              '<tr><th>เงื่อนไข</th><td style="font-family:var(--font);font-weight:600">' +
                 'ตู้ที่ยังอยู่ในลาน (ContainerStatus ไม่ใช่ GO)</td></tr></table>' +
              '<div style="margin-top:14px;font-weight:700">เป็นไปได้ว่า</div>' +
              '<ul style="margin:6px 0 0;padding-left:22px;line-height:1.75">' +
                '<li>พิมพ์เลขตู้ผิด</li>' +
                '<li>ตู้ทำออกไปแล้ว (สถานะ GO) จึงคีย์ EOR ไม่ได้</li>' +
                '<li>ข้อมูล Gate-In ยังไม่เข้าระบบ</li>' +
              '</ul>' +
            '</div>';

        M.alert({
            icon: 'warning',
            title: 'ไม่พบตู้ในลาน',
            html: body,
            confirmButtonText: 'แก้เลขตู้'
        }).then(function () {
            $('con').focus();
            $('con').select();
        });

        /* ซ่อนแถบเหลือง "คีย์ด้วยมือต่อไป" ใต้ช่องค้นตามที่สั่ง
           กล่องแจ้งเตือนด้านบนบอกครบแล้วว่าไม่พบตู้และเป็นเพราะอะไร
           แถบนี้พูดเรื่องเดิมซ้ำอีกรอบและกินพื้นที่หัวหน้าจอ

           ปุ่มคีย์มือถูกถอดออกไปด้วย — ตู้ที่ไม่อยู่ในลานไม่ควรมี EOR
           ถ้าวันหลังต้องการกลับมา ให้เอาโค้ดเดิมจาก git history */
    }

    var found = [];

    function renderFound(rows) {
        found = rows;
        var h = '<div class="mnr-tw"><table class="mnr-tb"><thead><tr>' +
            '<th>ตู้</th><th>Gate-In</th><th>วันเข้าลาน</th><th>สายเรือ</th>' +
            '<th>ISO</th><th>Built</th><th>เกรด</th><th>สถานะ</th><th>Gate In</th>' +
            '<th>EOR เดิม</th><th></th>' +
            '</tr></thead><tbody>';
        for (var i = 0; i < rows.length; i++) {
            var r = rows[i];
            h += '<tr class="click" data-pick="' + i + '">' +
                /* เลข EOR เดิมแสดงเป็นกิ่งใต้เลขตู้ด้วย
                   คอลัมน์ "EOR เดิม" อยู่ไกลสุดทางขวา บนมือถือต้องเลื่อนไปดู
                   ซึ่งแปลว่าคนคีย์ไม่เห็น แล้วคีย์ใบซ้ำโดยไม่รู้ตัว
                   เอามาไว้ใต้เลขตู้ซึ่งเป็นคอลัมน์แรกที่ถูกล็อกไว้ จึงเห็นเสมอ */
                '<td class="mono">' + M.esc(r.FullNo) +
                    (r.ExistingEstimateNo
                        ? '<a class="eorbranch" href="?no=' +
                          encodeURIComponent(r.ExistingEstimateNo) + '">มี EOR แล้ว: ' +
                          M.esc(r.ExistingEstimateNo) + '</a>'
                        : '') +
                '</td>' +
                '<td class="mono">' + M.esc(r.GateInNo) + '</td>' +
                '<td>' + M.dt(r.GateInDate) + '</td>' +
                '<td>' + M.esc(r.OperatorCode) + '</td>' +
                '<td class="mono">' + M.esc(r.IsoCode ||
                    (String(r.ContainerSize || '') + String(r.ContainerType || ''))) + '</td>' +
                '<td class="mono">' + M.esc(r.BuiltMMYY || '-') + '</td>' +
                '<td>' + M.esc(r.ContainerGrade) + '</td>' +
                '<td>' + M.esc(r.ContainerStatus) + '</td>' +
                '<td>' + M.esc(r.GateInType || '') + '</td>' +
                '<td class="mono">' +
                (r.ExistingEstimateNo
                    ? '<a href="?no=' + encodeURIComponent(r.ExistingEstimateNo) + '">' +
                    M.esc(r.ExistingEstimateNo) + '</a>'
                    : '<span style="color:var(--text-faint)">—</span>') +
                '</td>' +
                '<td><button type="button" class="mnr-btn primary" data-pick="' + i + '" ' +
                'style="min-height:38px;font-size:14px">เลือก</button></td>' +
                '</tr>';
        }
        return h + '</tbody></table></div>';
    }

    document.addEventListener('click', function (e) {
        if (!e.target.closest) return;

        /* กิ่ง "มี EOR แล้ว" เป็นลิงก์ซ้อนอยู่ในแถวที่คลิกแล้วเลือกตู้
           ถ้าไม่หยุดไว้ตรงนี้ การแตะกิ่งจะทำสองอย่างพร้อมกัน — เลือกตู้เป็นใบใหม่
           แล้วค่อยเปลี่ยนหน้าไปใบเดิม ซึ่งเสี่ยงว่าข้อมูลที่เพิ่งเซ็ตจะค้างปนกัน
           ปล่อยให้ลิงก์ทำงานของมันไปอย่างเดียว */
        if (e.target.closest('a.eorbranch')) return;

        var t = e.target.closest('[data-pick]');
        if (!t) return;
        var i = Number(t.getAttribute('data-pick'));
        if (found[i]) pick(found[i]);
    });

    /* ──────────────────────────────────────────────────────────────
       สถานะตู้ + หมายเหตุ จากตาราง Containers ของระบบลาน

       เก็บไว้ใน conMeta (ไม่ใช่ช่องกรอก) เพราะเป็นข้อมูลของ "ตัวตู้"
       ไม่ใช่ของใบประเมิน แก้ที่นี่ไม่ได้ และไม่ได้บันทึกลง EstimateH
       เวลาเปิดใบเก่ามาดู จะดึงใหม่จาก Containers เสมอ — ข้อมูลจึงสดตลอด
       และไม่ต้องเพิ่มคอลัมน์ในฐานข้อมูล
       ────────────────────────────────────────────────────────────── */
    var conMeta = { status: '', remark: '', customer: '', sizeType: '' };

    function setConMeta(status, remark, customer, size, type) {
        conMeta.status = String(status || '').trim();
        conMeta.remark = String(remark || '').trim();
        conMeta.customer = String(customer || '').trim();
        /* ขนาด+ชนิดตู้จาก Containers เช่น 40 + HC = 40HC
           ใช้พิมพ์ต่อท้ายรหัส ISO บนใบ (45G1 / 40HC) เพราะคนหน้างาน
           อ่าน 40HC ออกทันที ส่วน 45G1 ต้องเปิดตารางแปลง */
        conMeta.sizeType = (String(size || '').trim() + String(type || '').trim()).toUpperCase();

        var any = false;
        if (conMeta.status) {
            $('conStat').textContent = conMeta.status;
            $('conStatWrap').classList.remove('mnr-hide');
            any = true;
        } else {
            $('conStatWrap').classList.add('mnr-hide');
        }

        if (conMeta.customer) {
            $('conCust').textContent = conMeta.customer;
            $('conCust').title = conMeta.customer;
            $('conCustWrap').classList.remove('mnr-hide');
            any = true;
        } else {
            $('conCustWrap').classList.add('mnr-hide');
        }

        if (conMeta.remark) {
            $('conRemark').textContent = conMeta.remark;
            /* หมายเหตุยาว ๆ ให้ชี้เมาส์อ่านเต็มได้ ตัวกล่องยังคุมความสูงไว้ */
            $('conRemark').title = conMeta.remark;
            $('conRemarkWrap').classList.remove('mnr-hide');
            any = true;
        } else {
            $('conRemarkWrap').classList.add('mnr-hide');
        }

        $('conMeta').classList.toggle('mnr-hide', !any);

        /* สรุปย่อบนปุ่มตอนหุบ — ให้ยังเห็นสถานะตู้โดยไม่ต้องกาง
           หมายเหตุไม่เอามาใส่เพราะยาวเกินปุ่ม ใช้จุดสีเหลืองบอกว่ามีแทน */
        var sum = [];
        if (conMeta.status) sum.push(conMeta.status);
        if (conMeta.customer) sum.push(conMeta.customer);
        $('conSum').textContent = sum.join(' · ');
        $('conMeta').classList.toggle('has-remark', !!conMeta.remark);
    }

    /* หุบ/กางแถบข้อมูลตู้ (มีผลเฉพาะจอแคบ — จอกว้างกางอยู่แล้วเสมอ)
       จำสถานะไว้ คนที่ชอบดูหมายเหตุตลอดจะได้ไม่ต้องกดทุกครั้งที่เปิดใบใหม่ */
    var LS_CONMETA = 'mnr.conmeta.open';

    function initConMeta() {
        var box = $('conMeta');
        var btn = $('conToggle');
        if (!box || !btn) return;

        function paint(open) {
            box.classList.toggle('open', open);
            btn.setAttribute('aria-expanded', open ? 'true' : 'false');
        }
        paint(localStorage.getItem(LS_CONMETA) === '1');

        btn.addEventListener('click', function () {
            var open = !box.classList.contains('open');
            localStorage.setItem(LS_CONMETA, open ? '1' : '0');
            paint(open);
        });
    }

    function pick(r) {
        H.ContainerPrefix = r.ContainerPrefix;
        H.ContainerNo = r.ContainerNo;
        $('con').value = (r.FullNo || '').toUpperCase();
        $('gin').value = r.GateInNo || '';
        setConMeta(r.ContainerStatus, r.Remark, r.CustomerName,
                   r.ContainerSize, r.ContainerType);

        if (r.OperatorCode) {
            var sel = $('op');
            for (var i = 0; i < sel.options.length; i++) {
                if (sel.options[i].value === r.OperatorCode) { sel.selectedIndex = i; break; }
            }
            loadCodesFor(sel.value);
        }
        /* ---- รหัส ISO ----
           ใช้ Containers.IsoCode ก่อน เพราะเป็นรหัสที่ลานคีย์ไว้จริง
           ไม่มีค่อยประกอบเองจากขนาด+ชนิด (เช่น 22 + 10 = 2210) */
        var iso = String(r.IsoCode || '').trim().toUpperCase();
        if (!iso && r.ContainerSize && r.ContainerType) {
            iso = (String(r.ContainerSize) + String(r.ContainerType)).toUpperCase();
        }
        if (iso) $('iso').value = iso.substring(0, 4);

        /* เกรดตู้จากระบบลาน — ค่านี้ถูกดึงมาตั้งแต่ตอนค้นแล้ว (โชว์ในตารางผลค้นหา)
           แต่ไม่เคยถูกเขียนลงช่อง Grading คนคีย์จึงต้องพิมพ์เองทั้งที่ระบบรู้อยู่
           เติมให้เฉพาะตอนที่ช่องยังว่าง จะได้ไม่ทับค่าที่คนแก้ไว้เอง */
        if (r.ContainerGrade && !$('grading').value.trim()) {
            $('grading').value = String(r.ContainerGrade).trim();
        }

        /* ---- ประเภทตู้ ---- อ่านจากรหัส ISO ตัวที่ 3 */
        var eq = equipFromIso(iso);
        var eqEl = document.querySelector('input[name="equip"][value="' + eq + '"]');
        if (eqEl) eqEl.checked = true;

        /* ---- วันที่ตู้เข้าลาน ---- */
        /* ช่อง <input type="date"> เก็บได้แค่วัน แต่ EDI ส่งเวลาด้วย (TERM_TIME)
           จึงเก็บค่า datetime เต็มไว้ แล้วตอนบันทึกค่อยเลือกว่าจะส่งตัวไหน */
        H.GateInRaw = r.GateInDate || '';
        if (r.GateInDate) $('ginDate').value = M.d(r.GateInDate);

        /* ---- เดือน/ปีที่ผลิต ----
           API แปลง YearBuild (MMYY) เป็น MM/YY มาให้แล้ว
           ถ้าแปลงไม่ได้จะได้ค่าว่าง ปล่อยให้คนคีย์เติมเอง เพราะ EDI บังคับช่องนี้ */
        if (r.BuiltMMYY) $('built').value = r.BuiltMMYY;

        /* Gate In — ระบบไล่หาให้แล้วจาก ReservationH.RepoContainer ตอนค้น */
        if (r.GateInType) $('ginType').value = r.GateInType;

        if (r.MaxGrossWeight) $('mgw').value = M.n2(r.MaxGrossWeight);
        if (r.VesselVoyage) {
            /* Gate-In เก็บเรือกับเที่ยวรวมกันในช่องเดียว แยกที่ช่องว่างสุดท้าย */
            var s = String(r.VesselVoyage).trim();
            var k = s.lastIndexOf(' ');
            if (k > 0) { $('vessel').value = s.substring(0, k); $('voy').value = s.substring(k + 1); }
            else $('vessel').value = s;
        }
        if (!$('csc').value) $('csc').value = 'ACEP';

        showHeader();
        markDirty();

        /* ไม่ขึ้นข้อความเตือนด้านบนแล้ว — ซ้ำกับกิ่ง "มี EOR แล้ว" ใต้เลขตู้
           ซึ่งอยู่ติดกับข้อมูลที่เกี่ยวข้องจริงและเห็นตลอดเวลา
           ข้อความด้านบนต้องเลื่อนขึ้นไปอ่าน และกินที่ถาวรแม้อ่านแล้ว */
    }

    /* ประเภทตู้จากรหัส ISO size/type 4 ตัว — ตัวที่ 3 บอกกลุ่มชนิดตู้
         แบบตัวอักษร (ISO 6346 ปัจจุบัน)  G = ตู้แห้ง, R/H = ตู้เย็น, T = แทงค์
         แบบตัวเลข (รหัสเก่าที่ลานยังใช้)  1x = ตู้แห้ง, 3x = ตู้เย็น, 7x/8x = แทงค์
       เดาไม่ได้ให้เป็น RG ซึ่งเป็นตู้ส่วนใหญ่ของลาน แล้วคนคีย์แก้เองได้ */
    function equipFromIso(iso) {
        var s = String(iso || '').toUpperCase();
        if (s.length < 3) return 'RG';
        var c = s.charAt(2);
        if (c === 'R' || c === 'H') return 'RF';
        if (c === 'T') return 'RT';
        if (c === '3') return 'RF';
        if (c === '7' || c === '8') return 'RT';
        return 'RG';
    }

    /* ──────────────────────────────────────────────────────────────
       ปุ่ม "บันทึกร่าง" ใช้ได้เฉพาะใบที่ยังไม่เคยบันทึกจริง

       ใบใหม่ที่ยังไม่มีเลข            → กดได้
       ใบที่เปิดมาแก้และสถานะเป็น DRAFT → กดได้ (ยังเป็นร่างอยู่)
       ใบที่บันทึกจริงไปแล้ว            → ซ่อนปุ่ม

       ซ่อนแทนที่จะปล่อยให้กดแล้วค่อยขึ้น error เพราะปุ่มที่กดแล้วไม่เคยสำเร็จ
       ไม่ควรมีให้เห็น ส่วนฝั่งเซิร์ฟเวอร์ก็กันไว้อีกชั้นอยู่แล้ว เผื่อมีคนยิง API ตรง
       ────────────────────────────────────────────────────────────── */
    function paintDraftBtn(status) {
        var b = $('btnDraft');
        if (!b) return;
        var st = String(status || '').trim().toUpperCase();
        var canDraft = (!H.EstimateNo) || st === 'DRAFT' || st === '';
        b.classList.toggle('mnr-hide', !canDraft);
    }

    function toggleHead(force) {
        var card = $('cardHead');
        var on = (typeof force === 'boolean') ? force : !card.classList.contains('open');
        card.classList.toggle('open', on);
        $('headToggle').setAttribute('aria-expanded', on ? 'true' : 'false');
        if (!on) paintHeadSum();
    }

    /* สรุปย่อบนหัวการ์ดตอนหุบ — บอกเท่าที่ต้องรู้ว่าข้างในกรอกครบหรือยัง
       จะได้ไม่ต้องกางออกมาดูทุกครั้งแค่จะเช็กว่าใส่ ISO กับ Built แล้วหรือยัง */
    function paintHeadSum() {
        var el = $('headSum');
        if (!el) return;
        var bits = [];
        if ($('iso').value) bits.push($('iso').value.toUpperCase());
        if ($('built').value) bits.push('Built ' + $('built').value);
        if ($('ginType').value) bits.push($('ginType').value);
        el.textContent = bits.join(' · ');
    }

    function showHeader() {
        ['cardHead', 'cardLines', 'cardSum', 'foot', 'shotBar'].forEach(function (id) {
            $(id).classList.remove('mnr-hide');
        });
        /* การ์ดโผล่มาในสภาพหุบ — เห็นรายการซ่อมทันทีโดยไม่ต้องเลื่อนผ่านหัวใบ
           กดหัวการ์ดเมื่อต้องแก้ข้อมูลหัวใบ */
        paintHeadSum();
        recalc();
    }

    /* ======================================================================
       แผ่นคีย์บรรทัดซ่อม
       ====================================================================== */
    function openLine(idx) {
        if (!codes) { M.toast('ยังโหลดรหัสไม่เสร็จ รอสักครู่', 'warn'); return; }
        editIdx = idx;
        var ln = idx >= 0 ? L[idx] : defaultLine();

        $('sheetTitle').textContent = idx >= 0 ? 'แก้รายการที่ ' + (idx + 1) : 'เพิ่มรายการซ่อม';
        $('btnLineDel').classList.toggle('mnr-hide', idx < 0);

        buildLoc(ln.LocationCode);
        buildPartCmp(ln.PartName, ln.CompCode);
        fillSel('lnDmg', codes.DMG, ln.DamageCode, true);
        fillSel('lnRpr', codes.RPR, ln.RepairCode, true);
        fillSel('lnTyp', codes.TYP, ln.DamageType, true);
        fillSel('lnAcc', codes.ACC || [], ln.Party || 'O', true);
        fillSel('lnUom', codes.UOM, ln.UnitOfMeasure, true);

        $('lnRep').value = ln.RepeatQty || 1;
        $('lnLen').value = ln.Lenght || 0;
        $('lnWid').value = ln.Width || 0;
        $('lnHgt').value = ln.Height || 0;
        $('lnHrs').value = ln.Manhours || 0;
        $('lnMat').value = ln.Material || 0;
        $('lnNote').value = ln.LineNote || '';

        /* เลือกวิธีซ่อมแล้วเติมชั่วโมง/ค่าของมาตรฐานให้ ถ้าคนคีย์ยังไม่ได้ใส่เอง */
        $('lnRpr').onchange = applyStd;
        $('lnCmp').onchange = applyStd;

        paintLinePhoto(idx, ln);
        paintLineCalc();
        M.openSheet('lineSheet');
    }

    /* เติม <option> จากรายการรหัส — ใช้ซ้ำทุกช่องในแผ่น */
    function fillSel(id, list, cur, withName) {
        var el = $(id);
        if (!el) return;
        var h = '<option value="">—</option>';
        list = list || [];
        for (var i = 0; i < list.length; i++) {
            var c = list[i].Code;
            var nm = list[i].NameTh || list[i].NameEn || '';
            h += '<option value="' + M.esc(c) + '"' +
                 (String(cur || '').toUpperCase() === String(c).toUpperCase() ? ' selected' : '') +
                 '>' + M.esc(withName && nm ? (c + ' — ' + nm) : c) + '</option>';
        }
        el.innerHTML = h;
    }

    /* ======================================================================
       Part -> Component สองชั้น
       ชิ้นส่วนตามมาตรฐาน ISO 9897 มี 809 รหัส เอามาเรียงเป็นชิปให้เลือกไม่ไหว
       สเปกจัดกลุ่มไว้ให้แล้วด้วยช่อง Part (Door / Panel / Rail & Post / ...)
       เลือก Part ก่อนจึงเหลือ 5-111 รหัส และยังกรองตามชนิดตู้ได้อีกชั้น
       (ตู้แห้งไม่ต้องเห็นชิ้นส่วนของเครื่องทำความเย็น)
       ====================================================================== */
    function cmpPool() {
        var all = (codes && codes.CMP) || [];
        var eq = M.chipValue(document, 'equip') || 'RG';
        /* ตู้แห้งใช้ชิ้นส่วนหมวด Container ตู้เย็นใช้ได้ทั้ง Reefer และ Thermal ด้วย */
        var pool = all.filter(function (c) {
            var cat = (c.CategoryName || '').toLowerCase();
            if (!cat) return true;
            if (eq === 'RF') return true;
            return cat === 'container';
        });
        /* กรองแล้วไม่เหลืออะไรเลย แปลว่าข้อมูลรหัสไม่เป็นไปตามที่คาด
           (เช่นยังไม่ได้ลงรหัส ISO 9897 หรือ CategoryName ว่างทั้งตาราง)
           ให้ใช้ทั้งหมดแทนที่จะโชว์ตัวเลือกว่างเปล่าโดยไม่บอกอะไรเลย */
        return pool.length ? pool : all;
    }

    function buildPartCmp(partName, compCode) {
        var pool = cmpPool();

        var parts = [];
        var seen = {};
        for (var i = 0; i < pool.length; i++) {
            var p = pool[i].PartName || '';
            if (!p || seen[p]) continue;
            seen[p] = 1;
            parts.push(p);
        }
        parts.sort(function (a, b) { return a.localeCompare(b); });

        var h = '<option value="">— เลือก Part —</option>';
        for (var j = 0; j < parts.length; j++) {
            h += '<option value="' + M.esc(parts[j]) + '">' + M.esc(parts[j]) + '</option>';
        }
        $('lnPart').innerHTML = h;
        $('lnPart').value = partName || '';

        $('lnPart').onchange = function () { fillCmp(''); };
        fillCmp(compCode);
    }

    function fillCmp(compCode) {
        var part = $('lnPart').value;
        var pool = cmpPool().filter(function (c) { return (c.PartName || '') === part; });

        if (!part) {
            $('lnCmp').innerHTML = '<option value="">— เลือก Part ก่อน —</option>';
            $('cmpHint').textContent = 'เลือก Part ก่อน';
            return;
        }
        var h = '<option value="">— เลือก Component —</option>';
        for (var i = 0; i < pool.length; i++) {
            h += '<option value="' + M.esc(pool[i].Code) + '">' +
                 M.esc(pool[i].Code) + ' — ' + M.esc(pool[i].NameEn) + '</option>';
        }
        $('lnCmp').innerHTML = h;
        $('lnCmp').value = compCode || '';
        $('cmpHint').textContent = pool.length + ' รหัสในกลุ่ม ' + part;
    }

    /* ======================================================================
       ตัวประกอบรหัสตำแหน่ง 4 ตัวอักษร (ONE EDI Appendix II)
         ตัวที่ 1  ด้านของตู้        R L T B F D U X I E     (CodeKind 'LF')
         ตัวที่ 2  ส่วนของด้านนั้น    H T B G L R X           (CodeKind 'LP')
         ตัวที่ 3  ช่วงแรกที่เสียหาย
         ตัวที่ 4  ช่วงสุดท้าย        เสียหายช่วงเดียวใส่ N

       จำนวนช่วงขึ้นกับด้านและความยาวตู้
         หัวตู้ (F) / ท้ายตู้ (D)                 4 ช่วง  1-4
         ด้านข้าง หลังคา พื้น ใต้ท้อง  ตู้ 20 ฟุต   5 ช่วง  1-5
                                        ตู้ 40 ฟุต  10 ช่วง  1-9 แล้ว 0
       ความยาวตู้อ่านจากตัวแรกของรหัส ISO ในหัวใบ (2 = 20 ฟุต, 4 = 40 ฟุต)
       ====================================================================== */

    /* รหัสรวบยอดที่สเปกกำหนดตายตัว ใช้ตรง ๆ ไม่ต้องประกอบ */
    var LOC_ALL = ['IXXX', 'EXXX', 'XXXX'];

    function isFortyFoot() {
        var iso = ($('iso').value || '').trim().toUpperCase();
        var c = iso.charAt(0);
        /* รหัส ISO ตัวแรกบอกความยาว: 1=10ft 2=20ft 3=30ft 4=40ft L=45ft */
        return c === '3' || c === '4' || c === 'L' || c === 'M';
    }

    /* ด้านหัวและท้ายตู้แบ่งเป็น 4 ช่วงตามเสา/ครึ่งซ้ายขวา ไม่ใช่แบ่งตามความยาว */
    function sectionsFor(face) {
        if (face === 'F' || face === 'D') {
            return [
                { v: '1', t: '1 — เสามุมซ้าย' },
                { v: '2', t: '2 — ครึ่งซ้าย' },
                { v: '3', t: '3 — ครึ่งขวา' },
                { v: '4', t: '4 — เสามุมขวา' }
            ];
        }
        if (isFortyFoot()) {
            /* สิบช่วง เลข 1-9 แล้วช่วงที่สิบใช้เลข 0 ตามสเปก */
            return ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'].map(function (x, i) {
                return { v: x, t: x + ' — ช่วงที่ ' + (i + 1) };
            });
        }
        return ['1', '2', '3', '4', '5'].map(function (x, i) {
            return { v: x, t: x + ' — ช่วงที่ ' + (i + 1) };
        });
    }

    function buildLoc(current) {
        fillSel('lnLocF', codes.LF || [], '', true);
        fillSel('lnLocP', codes.LP || [], '', true);

        $('lnLocF').onchange = function () { paintSections('', 'N'); syncFromParts(); };
        $('lnLocP').onchange = syncFromParts;
        $('lnSec1').onchange = syncFromParts;
        $('lnSec2').onchange = syncFromParts;

        /* พิมพ์รหัสเองได้เลย แล้วช่องเลือกทั้ง 4 ปรับตามให้ */
        $('lnLocCode').oninput = function () {
            this.value = this.value.toUpperCase().replace(/[^A-Z0-9]/g, '').substring(0, 4);
            syncFromCode();
        };

        $('lnLocCode').value = String(current || '').toUpperCase();
        syncFromCode();
    }

    /* รหัส -> ช่องเลือก */
    function syncFromCode() {
        var c = $('lnLocCode').value;
        paintSections(c.charAt(2) || '', c.charAt(3) || 'N');
        $('lnLocF').value = c.charAt(0) || '';
        $('lnLocP').value = c.charAt(1) || '';
        $('lnSec1').value = c.charAt(2) || '';
        $('lnSec2').value = c.charAt(3) || 'N';
        paintLoc();
    }

    /* ช่องเลือก -> รหัส */
    function syncFromParts() {
        var c = ($('lnLocF').value || '') + ($('lnLocP').value || '') +
                ($('lnSec1').value || '') + ($('lnSec2').value || '');
        if (c.length === 4) $('lnLocCode').value = c;
        paintLoc();
    }

    function clearRadio(name) {
        document.querySelectorAll('input[name="' + name + '"]').forEach(function (el) {
            el.checked = false;
        });
    }

    function paintSections(sel1, sel2) {
        var face = $('lnLocF').value;
        var list = sectionsFor(face);
        var h1 = '<option value="">—</option>';
        var h2 = '<option value="N">N — ช่วงเดียว</option>';
        for (var i = 0; i < list.length; i++) {
            h1 += '<option value="' + list[i].v + '">' + M.esc(list[i].t) + '</option>';
            h2 += '<option value="' + list[i].v + '">' + M.esc(list[i].t) + '</option>';
        }
        $('lnSec1').innerHTML = h1;
        $('lnSec2').innerHTML = h2;
        $('lnSec1').value = sel1 || '';
        $('lnSec2').value = sel2 || 'N';

        $('secHint').textContent = (face === 'F' || face === 'D')
            ? 'หัว/ท้ายตู้ แบ่ง 4 ช่วง มองจากด้านประตูเข้าไป'
            : (isFortyFoot() ? 'ตู้ยาว แบ่ง 10 ช่วง นับจากด้านประตู'
                             : 'ตู้สั้น แบ่ง 5 ช่วง นับจากด้านประตู');
    }

    /* ประกอบรหัสจากที่เลือกไว้ แล้วบอกให้ชัดว่ายังขาดอะไร */
    function currentLoc() {
        var c = ($('lnLocCode').value || '').toUpperCase();
        return c.length === 4 ? c : '';
    }

    /* บอกทันทีว่ารหัสที่ได้ถูกหรือยัง และแปลเป็นภาษาคนให้ด้วย
       ไม่ต้องรอไปเจอตอนกดบันทึก */
    function paintLoc() {
        var c = currentLoc();
        var el = $('locName');
        el.className = 'hintx';
        if (!c) { el.textContent = 'พิมพ์รหัส 4 ตัว หรือเลือกด้านล่าง'; return; }

        if (c === 'IXXX' || c === 'EXXX' || c === 'XXXX') {
            el.classList.add('ok');
            el.textContent = '✓ ' + (M.codeName('LOC', c) || 'รหัสรวบยอด');
            return;
        }
        var f = M.codeName('LF', c.charAt(0));
        var p = M.codeName('LP', c.charAt(1));
        if (!f || !p) {
            el.classList.add('bad');
            el.textContent = '✕ รหัสไม่ถูกต้อง (ด้าน + ส่วน + ช่วงแรก + ช่วงสุดท้าย)';
            return;
        }
        el.classList.add('ok');
        el.textContent = '✓ ' + f + ' · ' + p + ' · ช่วง ' + c.charAt(2) +
                         (c.charAt(3) === 'N' ? ' (ช่วงเดียว)' : ' ถึง ' + c.charAt(3));
    }

    /* ใช้ตารางคีย์ทุกขนาดจอ รวมถึงมือถือ

       เดิมมือถือใช้แผ่นเลื่อนซ้อนขึ้นมาทีละแถว เพราะคิดว่า 15 ช่องเรียงแถวเดียว
       บนจอแคบกดไม่ไหว แต่พอใช้จริงกลับช้ากว่า เพราะต้องเปิด-ปิดแผ่นทุกแถว
       และมองไม่เห็นแถวอื่นเลยว่าคีย์อะไรไปแล้ว

       ตารางเลื่อนซ้ายขวาได้ โดยล็อกคอลัมน์เลขแถวกับหัวตารางไว้ จึงรู้ตลอดว่า
       กำลังคีย์แถวไหน ช่องอะไร — เหมือนที่คนคีย์คุ้นเคยจากหน้าจอ PC
       แผ่นเลื่อนยังอยู่ ใช้ตอนแตะแก้รายการจากมุมมองการ์ด (หน้า EOR ทั้งหมด) */
    function useGrid() {
        return true;
    }

    /* ──────────────────────────────────────────────────────────────
       โหมดคีย์ทีละแถวบนมือถือ

       ตารางมี 15 คอลัมน์ บนจอมือถือจึงต้องเลื่อนซ้ายขวาตลอดเวลาที่คีย์
       ซึ่งทำให้ลืมว่าช่องไหนยังไม่ได้ใส่ และเลื่อนพลาดไปแถวอื่นได้ง่าย

       วิธีแก้: แถวที่กำลังคีย์อยู่จะ "กาง" ออกเป็นฟอร์มแนวตั้ง ชื่อช่องอยู่ซ้าย
       ค่าอยู่ขวา เรียงลงมาทีละบรรทัด เห็นครบทุกช่องในหน้าจอเดียวโดยไม่ต้องเลื่อน
       กด "เสร็จ" แล้วยุบกลับเป็นแถวตารางตามเดิม เพื่อให้เห็นภาพรวมทุกแถว

       จอกว้าง (≥1040px) ไม่ต้องกาง เพราะเห็นครบทั้งแถวอยู่แล้ว
       ────────────────────────────────────────────────────────────── */
    var editRow = -1;

    function narrow() {
        return window.matchMedia('(max-width: 1039px)').matches;
    }

    function openRow(i) {
        if (!narrow()) return;
        editRow = i;
        renderGrid();
        var tr = $('lnTb').querySelector('tr[data-i="' + i + '"]');
        if (tr) {
            tr.scrollIntoView({ behavior: 'smooth', block: 'start' });
            var first = tr.querySelector('[data-f="LocationCode"]');
            if (first) first.focus();
        }
    }

    function closeRow() {
        editRow = -1;
        renderGrid();
    }

    function addLine() {
        if (!codes) { M.toast('ยังโหลดรหัสไม่เสร็จ รอสักครู่', 'warn'); return; }
        if (!useGrid()) { openLine(-1); return; }

        L.push(defaultLine());
        markDirty();
        renderLines();
        recalc();

        /* มือถือ: กางแถวใหม่เป็นฟอร์มแนวตั้งทันที จะได้คีย์ได้เลยโดยไม่ต้องเลื่อน
           จอกว้าง: โฟกัสช่องแรกของแถวใหม่ พิมพ์ต่อได้เลยไม่ต้องเอื้อมไปคลิก */
        if (narrow()) { openRow(L.length - 1); return; }

        var rows = $('lnTb').querySelectorAll('tbody tr[data-i]');
        var last = rows[rows.length - 1];
        if (last) {
            last.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
            var first = last.querySelector('[data-f="LocationCode"]');
            if (first) first.focus();
        }
    }

    function defaultLine() {
        var cfg = cfgCache[$('op').value] || {};
        return {
            LocationCode: '', PartName: '', CompCode: '', DamageCode: '', RepairCode: '',
            DamageType: 'DMG', Party: 'O', RepeatQty: 1,
            Lenght: 0, Width: 0, Height: 0,
            UnitOfMeasure: cfg.DefaultUom || 'MMT',
            Manhours: 0, Material: 0, LineNote: ''
        };
    }

    /* ชั่วโมง/ค่าของมาตรฐานจากตารางรหัส — เติมเฉพาะช่องที่ยังเป็น 0
       เพราะถ้าทับค่าที่คนคีย์ใส่เอง จะเป็นการแก้ตัวเลขเงินของเขาโดยไม่บอก */
    function applyStd() {
        var rpr = $('lnRpr').value;
        var cmp = $('lnCmp').value;
        var std = pickStd(codes.RPR, rpr) || pickStd(codes.CMP, cmp);
        if (!std) return;
        if (Number($('lnHrs').value) === 0 && std.StdHours) $('lnHrs').value = std.StdHours;
        if (Number($('lnMat').value) === 0 && std.StdMaterial) $('lnMat').value = std.StdMaterial;
        paintLineCalc();
    }

    /* เติมค่ามาตรฐานให้แถวในตาราง แล้วเขียนกลับลงช่องให้เห็นทันที
       ค่ามาตรฐานมาจากตาราง Report.dbo.MnR_Code (คอลัมน์ StdHours / StdMaterial)
       ซึ่งตอนนี้ยังว่างทั้งหมด — ต้องนำเข้าตารางค่าแรง/ค่าของของสายเรือก่อน
       จึงจะเติมให้อัตโนมัติได้ ระหว่างนี้คนคีย์กรอกเองตามใบราคาของสายเรือ */
    /* ──────────────────────────────────────────────────────────────
       เติมชั่วโมง/ค่าวัสดุจากตารางราคา (MnR_Tariff)

       ตารางนั้นสรุปจากใบที่ลานเคยคีย์จริง จึงแม่นกว่าค่ามาตรฐานใน
       ตารางรหัส (MnR_Code) ซึ่งยังว่างอยู่ทั้งหมด

       เติมเฉพาะช่องที่ยังเป็น 0 — ไม่ทับตัวเลขที่คนคีย์ใส่เอง
       การทับค่าที่คนตั้งใจพิมพ์ คือการแก้ตัวเลขเงินของเขาโดยไม่บอก

       ชั่วโมงในตารางเป็นค่าเต็ม ยังไม่หัก 10% — ถ้าบรรทัดนี้ต้องลด
       กฎในแถบตรวจจะเตือนให้เอง ไม่หักให้อัตโนมัติ เพราะการหักขึ้นกับว่า
       บรรทัดไหนในกลุ่มได้เต็ม ซึ่งเปลี่ยนไปเรื่อยระหว่างที่ยังคีย์ไม่เสร็จ
       ────────────────────────────────────────────────────────────── */
    function applyTariff(ln, tr) {
        if (!ln || !ln.CompCode || !ln.DamageCode || !ln.RepairCode) return;
        /* ยังไม่ระบุชั่วโมง = ยังไม่ถึงเวลาหาค่าวัสดุ
           ชั่วโมงเป็นสิ่งที่คนคีย์ตัดสิน เพราะขึ้นกับว่าบรรทัดนี้ได้ลด 10% ไหม */
        if (!num(ln.Manhours)) return;
        /* มีค่าวัสดุแล้วไม่ต้องไปถาม ไม่ทับตัวเลขที่คนคีย์ใส่เอง */
        if (num(ln.Material) > 0) return;

        var isReefer = /^RF/i.test(txt('cat')) || /^R/i.test(txt('iso').charAt(2) || '');
        M.api('tariff.find', {
            query: {
                kind: isReefer ? 'REEFER' : 'DRY',
                /* ชื่อ oper ไม่ใช่ op — op เป็นชื่อคำสั่งของ API เอง */
                oper: txt('op') || 'ONE',
                /* ส่งตำแหน่งไปด้วย เผื่อแผลนี้มีราคายกเว้นเฉพาะตำแหน่ง
                   ไม่มีก็ตกไปใช้ราคากลางของแผล ซึ่งเป็นกรณีปกติ */
                location: ln.LocationCode || '',
                comp: ln.CompCode, damage: ln.DamageCode, repair: ln.RepairCode,
                length: num(ln.Lenght), width: num(ln.Width),
                qty: Math.max(1, Math.round(num(ln.RepeatQty))),
                hours: num(ln.Manhours)
            }
        }).then(function (d) {
            if (!d || !d.found) return;
            if (num(ln.Material) > 0 || !(Number(d.material) > 0)) return;

            ln.Material = Number(d.material);
            var m = tr && tr.querySelector('[data-f="Material"]');
            if (m) {
                m.value = String(ln.Material);
                /* เทสีเขียวอ่อนไว้ ให้เห็นว่าตัวเลขนี้ระบบเติมให้ ไม่ใช่คนพิมพ์
                   คงสีไว้จนกว่าจะมีคนแก้ช่องนี้เอง (ตัวล้างอยู่ที่ตัวจัดการ input) */
                m.classList.add('autofill');
                /* ย้ายเคอร์เซอร์มาที่ช่องค่าวัสดุและเลือกข้อความไว้
                   คนคีย์จะได้เห็นว่าเติมอะไรให้ และพิมพ์ทับได้ทันทีถ้าไม่ตรง */
                try { m.focus(); m.select(); } catch (e) { }
            }

            /* บอกเสมอว่าเติมให้จากไหน ไม่เติมเงียบ ๆ
               ถ้าไม่บอก คนจะไม่รู้ว่าตัวเลขนี้มาจากระบบหรือตัวเองพิมพ์ไว้
               แล้วจะไม่ตรวจซ้ำกับใบงานจริง */
            var how = (d.match === 'exact') ? 'ตรงทุกเงื่อนไข'
                    : (d.match === 'size') ? 'ตรงรหัสและขนาด'
                    : 'ตรงเฉพาะรหัส (ไม่ระบุขนาด)';
            /* ราคายกเว้นเฉพาะตำแหน่งเป็นของหายาก ต้องบอกให้รู้ว่าใช้แถวไหน
               ไม่งั้นคนจะงงว่าทำไมแผลเดียวกันคนละตำแหน่งได้ราคาต่างกัน */
            if (d.locMatch && d.location) how += ' · ราคาเฉพาะตำแหน่ง ' + d.location;
            /* ชั่วโมงที่คีย์เป็นค่าหลังลดแล้ว — ยืนยันให้เห็นว่าระบบเข้าใจตรงกัน */
            if (d.discounted) how += ' · ชั่วโมงลด 10% แล้ว (เต็ม ' +
                                     Number(d.hours).toFixed(2) + ')';
            M.toast('เติม ค่าวัสดุ ' + M.n2(ln.Material) + ' จากตารางราคา — ' + how +
                    (d.sourceCount ? ' · เคยคีย์ ' + d.sourceCount + ' ใบ' : ''),
                    d.match === 'exact' ? 'ok' : 'warn', 4200);

            paintGridCalc();
            recalc();
        })['catch'](function () {
            /* หาราคาไม่ได้ไม่ใช่เรื่องคอขาดบาดตาย คนคีย์เองได้อยู่แล้ว
               ไม่รบกวนด้วยข้อความ error กลางทางที่เขากำลังพิมพ์อยู่ */
        });
    }

    function applyStdRow(ln, tr) {
        applyTariff(ln, tr);
        if (!codes || !tr) return;
        var std = pickStd(codes.RPR, ln.RepairCode) || pickStd(codes.CMP, ln.CompCode);
        if (!std) return;

        /* ไม่เติมชั่วโมงให้ — ชั่วโมงขึ้นกับว่าบรรทัดนี้ได้ลด 10% หรือไม่
           ซึ่งคนคีย์เท่านั้นที่ตัดสินได้ เติมให้แล้วเขาจะเผลอปล่อยผ่าน
           แล้วค่าแรงออกมาผิดโดยไม่มีใครทักท้วง */
        if (!ln.Material && std.StdMaterial) {
            ln.Material = Number(std.StdMaterial);
            var m = tr.querySelector('[data-f="Material"]');
            if (m) { m.value = ln.Material; m.classList.add('autofill'); }
        }
        paintGridCalc();
        recalc();
    }

    function pickStd(list, code) {
        if (!list || !code) return null;
        for (var i = 0; i < list.length; i++) {
            if (String(list[i].Code).toUpperCase() === String(code).toUpperCase()) {
                return (list[i].StdHours || list[i].StdMaterial) ? list[i] : null;
            }
        }
        return null;
    }

    function paintLineCalc() {
        var rate = num($('rate').value);
        var lab = r2(num($('lnHrs').value) * rate);
        var mt = r2(num($('lnMat').value));
        $('lnCalc').textContent = M.n2(lab + mt);
    }

    function commitLine() {
        var ln = {
            LocationCode: currentLoc(),
            PartName: $('lnPart').value,
            CompCode: $('lnCmp').value,
            DamageCode: $('lnDmg').value,
            RepairCode: $('lnRpr').value,
            DamageType: $('lnTyp').value || 'DMG',
            UnitOfMeasure: $('lnUom').value,
            Party: $('lnAcc').value || 'O',
            RepeatQty: Math.max(1, Math.round(num($('lnRep').value))),
            Lenght: num($('lnLen').value),
            Width: num($('lnWid').value),
            Height: num($('lnHgt').value),
            Manhours: num($('lnHrs').value),
            Material: num($('lnMat').value),
            LineNote: $('lnNote').value.trim()
        };

        var miss = [];
        if (!ln.LocationCode) miss.push('ตำแหน่งบนตู้ (เลือกด้าน + ส่วน + ช่วง ให้ครบ)');
        if (!ln.PartName) miss.push('Part');
        if (!ln.CompCode) miss.push('Component');
        if (!ln.DamageCode) miss.push('ลักษณะความเสียหาย');
        if (!ln.RepairCode) miss.push('วิธีซ่อม');
        /* สเปก EDI บังคับหน่วยวัดเมื่อมีขนาด — เตือนตรงนี้ก่อนจะไปเจอตอนส่งไฟล์ */
        if ((ln.Lenght > 0 || ln.Width > 0) && !ln.UnitOfMeasure) miss.push('หน่วยวัด (เพราะใส่ขนาดไว้)');
        if (miss.length) { M.toast('ยังไม่ได้เลือก: ' + miss.join(', '), 'warn', 5000); return; }

        /* ---- กันคีย์บรรทัดซ้ำ ----
           ตรวจตั้งแต่ตอนกดบันทึกรายการ ไม่ปล่อยให้เข้าตารางไปก่อน
           เพราะถ้าเข้าไปแล้วค่อยเตือนตอนกดบันทึกใบ คนต้องย้อนมาหาว่า
           บรรทัดไหนซ้ำกับบรรทัดไหน ซึ่งเสียเวลากว่ากันตั้งแต่ตรงนี้

           เทียบ ตำแหน่ง + ชิ้นส่วน + ความเสียหาย + วิธีซ่อม + ขนาด
           ไม่เทียบชั่วโมง/ค่าวัสดุ เพราะบรรทัดที่คีย์ซ้ำมักมีตัวเลขต่างกันนิดหน่อย
           ตอนแก้บรรทัดเดิมต้องข้ามตัวมันเอง ไม่งั้นจะฟ้องว่าซ้ำกับตัวเอง */
        if (window.MnR && MnR.rules) {
            var k = MnR.rules.dupKey(ln);
            for (var di = 0; di < L.length; di++) {
                if (di === editIdx) continue;
                if (MnR.rules.dupKey(L[di]) !== k) continue;
                if (MnR.rules.dupAllowed(ln.CompCode)) continue;

                M.alert({
                    icon: 'warning',
                    title: 'รายการนี้คีย์ไปแล้ว',
                    html: '<div style="text-align:left;line-height:1.8">' +
                            'ซ้ำกับ <b>บรรทัดที่ ' + (di + 1) + '</b><br>' +
                            '<table class="mnr-kv" style="margin-top:8px">' +
                              '<tr><th>ตำแหน่ง</th><td>' + M.esc(ln.LocationCode) + '</td></tr>' +
                              '<tr><th>ชิ้นส่วน</th><td>' + M.esc(ln.CompCode) + '</td></tr>' +
                              '<tr><th>เสียหาย / ซ่อม</th><td>' +
                                 M.esc(ln.DamageCode) + ' / ' + M.esc(ln.RepairCode) + '</td></tr>' +
                              '<tr><th>ขนาด</th><td>' + ln.Lenght + ' × ' + ln.Width + '</td></tr>' +
                            '</table>' +
                            '<div style="margin-top:10px;font-size:13px;opacity:.85">' +
                              'ถ้าเป็นแผลเดียวกันหลายจุด ให้ใส่จำนวนที่ช่อง Repeat ' +
                              'แทนการคีย์หลายบรรทัด' +
                            '</div>' +
                          '</div>',
                    confirmButtonText: 'กลับไปแก้'
                });
                return;
            }
        }

        if (editIdx >= 0) L[editIdx] = ln; else L.push(ln);
        markDirty();
        M.closeSheet('lineSheet');
        renderLines();
        recalc();
        M.toast(editIdx >= 0 ? 'แก้รายการแล้ว' : 'เพิ่มรายการแล้ว', 'ok', 1800);
    }

    function deleteLine() {
        if (editIdx < 0) return;
        L.splice(editIdx, 1);
        dropPendingLine(editIdx);
        markDirty();
        M.closeSheet('lineSheet');
        renderLines();
        recalc();
        M.toast('ลบรายการแล้ว', 'ok', 1800);
    }

    function renderLines() {
        renderGrid();
        renderCards();
    }

    /* ======================================================================
       ตารางคีย์รายการซ่อม (จอกว้าง)
       คีย์ทั้งแถวในบรรทัดเดียวแบบหน้าจอ SeaOnline — เร็วกว่าสำหรับคนนั่งคีย์
       ทุกช่องเขียนกลับเข้าอาเรย์ L ทันทีที่เปลี่ยน ไม่มีปุ่ม "ตกลง" ให้ลืมกด
       วาดใหม่ทั้งตารางเฉพาะตอนเพิ่ม/ลบแถว — ตอนพิมพ์ไม่วาดใหม่
       ไม่งั้นช่องที่กำลังพิมพ์จะเสียโฟกัสทุกตัวอักษร
       ====================================================================== */
    function renderGrid() {
        var tb = $('lnTb');
        if (!tb) return;
        var body = tb.querySelector('tbody');

        /* กำลังกางแถวไหนอยู่ ให้ทั้งตารางเปลี่ยนโหมด
           ตารางปกติถูกบังคับความกว้าง 1180px เพื่อให้ 16 คอลัมน์เรียงได้
           ฟอร์มที่กางอยู่ข้างในจึงถูกบีบให้แคบตามคอลัมน์แรกไปด้วย
           ต้องปลดความกว้างนั้นทิ้งตอนกาง ฟอร์มถึงจะกินเต็มจอได้ */
        tb.classList.toggle('editing', editRow >= 0);
        var wrap = tb.closest('.mnr-lg-wrap');
        if (wrap) wrap.classList.toggle('editing-wrap', editRow >= 0);

        if (!L.length) {
            body.innerHTML = '<tr><td colspan="16"><div class="mnr-empty">' +
                'ยังไม่มีรายการซ่อม — กดปุ่มด้านล่างเพื่อเพิ่มแถวแรก</div></td></tr>';
            return;
        }

        var h = '';
        for (var i = 0; i < L.length; i++) h += gridRow(L[i], i);
        body.innerHTML = h;
        bindGrid();
        paintGridCalc();
    }

    function selOpts(list, cur, withCode) {
        var h = '<option value=""></option>';
        for (var i = 0; i < list.length; i++) {
            var c = list[i].Code;
            var lbl = withCode ? (c + ' — ' + (list[i].NameEn || '')) : c;
            h += '<option value="' + M.esc(c) + '"' +
                 (String(cur || '').toUpperCase() === String(c).toUpperCase() ? ' selected' : '') +
                 '>' + M.esc(lbl) + '</option>';
        }
        return h;
    }

    /* ชื่อเต็มของรหัสในชุดที่กำหนด — ใช้แสดงใต้ช่องเลือกในตาราง */
    function nameOfCmp(code) {
        if (!code) return '';
        var pool = cmpPool();
        for (var i = 0; i < pool.length; i++) {
            if (String(pool[i].Code).toUpperCase() === String(code).toUpperCase()) {
                return pool[i].NameEn || '';
            }
        }
        return '';
    }

    /* ──────────────── ไอคอนในแถว ────────────────
       วาดด้วย SVG เพื่อให้คุมสีได้จาก CSS (fill="currentColor")
       อีโมจิทำไม่ได้เพราะเป็นฟอนต์สี ระบายสีทับไม่ได้ และรูปทรงต่างกันทุก OS
       ขนาด 18px ลงในปุ่ม 34px พอดี ไม่ชนขอบ */
    var ICON_CAM =
        '<svg class="ic" viewBox="0 0 24 24" width="18" height="18" aria-hidden="true">' +
          '<path fill="currentColor" d="M9.4 4a1 1 0 0 0-.83.45L7.7 5.8a1 1 0 0 1-.83.45H5A2.5 2.5 0 0 0 2.5 8.75v8.1A2.5 2.5 0 0 0 5 19.35h14a2.5 2.5 0 0 0 2.5-2.5v-8.1A2.5 2.5 0 0 0 19 6.25h-1.87a1 1 0 0 1-.83-.45l-.87-1.35A1 1 0 0 0 14.6 4z"/>' +
          '<circle cx="12" cy="12.6" r="3.6" fill="#fff" opacity=".92"/>' +
          '<circle cx="12" cy="12.6" r="2.1" fill="currentColor"/>' +
        '</svg>';

    var ICON_BIN =
        '<svg class="ic" viewBox="0 0 24 24" width="18" height="18" aria-hidden="true">' +
          '<path fill="currentColor" d="M9.2 2.8h5.6a1 1 0 0 1 1 1v1h3.4a1 1 0 1 1 0 2H4.8a1 1 0 0 1 0-2h3.4v-1a1 1 0 0 1 1-1z"/>' +
          '<path fill="currentColor" d="M6.3 8.6h11.4l-.84 11a2.2 2.2 0 0 1-2.2 2.03H9.34a2.2 2.2 0 0 1-2.2-2.03z"/>' +
          '<path stroke="#fff" stroke-width="1.5" stroke-linecap="round" opacity=".85" d="M10.2 11.6v6.4M13.8 11.6v6.4"/>' +
        '</svg>';
    function gridRow(ln, i) {
        var c = codes || {};
        var loc = ln.LocationCode || '';

        /* รายชื่อ Part จากชุดรหัสที่กรองตามชนิดตู้แล้ว */
        var pool = cmpPool();
        var parts = [], seen = {};
        for (var k = 0; k < pool.length; k++) {
            var pn = pool[k].PartName || '';
            if (!pn || seen[pn]) continue;
            seen[pn] = 1; parts.push(pn);
        }
        parts.sort(function (a, b) { return a.localeCompare(b); });

        var partOpt = '<option value=""></option>';
        for (var a = 0; a < parts.length; a++) {
            partOpt += '<option value="' + M.esc(parts[a]) + '"' +
                       (parts[a] === ln.PartName ? ' selected' : '') + '>' +
                       M.esc(parts[a]) + '</option>';
        }

        var cmpList = pool.filter(function (x) { return (x.PartName || '') === ln.PartName; });
        var cmpOpt = selOpts(cmpList, ln.CompCode, true);

        return '<tr data-i="' + i + '"' + (editRow === i ? ' class="edit"' : '') + '>' +
            '<td class="rn"><span class="n">' + (i + 1) + '</span></td>' +
            '<td data-lab="Location"><input class="mnr-in loc4row" data-f="LocationCode" maxlength="4" ' +
                 'placeholder="DB2N" autocomplete="off" spellcheck="false" ' +
                 'value="' + M.esc(loc) + '" title="พิมพ์รหัส 4 ตัว — ด้าน+ส่วน+ช่วงแรก+ช่วงสุดท้าย" /></td>' +
            '<td data-lab="Part"><select class="mnr-sel" data-f="PartName">' + partOpt + '</select></td>' +
            /* ช่องเลือกตัดข้อความที่ยาวเกินความกว้างคอลัมน์เสมอ ไม่ว่าจะขยายแค่ไหน
               (ชื่อชิ้นส่วนยาวถึง "Door complete with hardware")
               จึงให้ช่องเลือกแสดงเท่าที่พอดี แล้วเขียนชื่อเต็มไว้บรรทัดล่าง
               ขยายคอลัมน์อย่างเดียวจะดันตารางให้กว้างขึ้นโดยยังตัดคำอยู่ดี */
            '<td data-lab="Component"><select class="mnr-sel" data-f="CompCode">' + cmpOpt + '</select>' +
                '<span class="cellsub" data-cmpname>' + M.esc(nameOfCmp(ln.CompCode)) + '</span></td>' +
            '<td data-lab="Damage"><select class="mnr-sel" data-f="DamageCode">' + selOpts(c.DMG || [], ln.DamageCode) + '</select></td>' +
            '<td data-lab="Repair"><select class="mnr-sel" data-f="RepairCode">' + selOpts(c.RPR || [], ln.RepairCode) + '</select></td>' +
            '<td data-lab="Type"><select class="mnr-sel" data-f="DamageType">' + selOpts(c.TYP || [], ln.DamageType) + '</select></td>' +
            '<td data-lab="Account"><select class="mnr-sel" data-f="Party">' + selOpts(c.ACC || [], ln.Party) + '</select></td>' +
            '<td data-lab="Repeat"><input class="mnr-in num" data-f="RepeatQty" inputmode="numeric" value="' + (ln.RepeatQty || 1) + '" /></td>' +
            '<td data-lab="Length"><input class="mnr-in num" data-f="Lenght" inputmode="decimal" value="' + (ln.Lenght || 0) + '" /></td>' +
            '<td data-lab="Width"><input class="mnr-in num" data-f="Width" inputmode="decimal" value="' + (ln.Width || 0) + '" /></td>' +
            '<td data-lab="Hour"><input class="mnr-in num" data-f="Manhours" inputmode="decimal" value="' + Number(ln.Manhours || 0).toFixed(2) + '" /></td>' +
            '<td data-lab="Labour"><span class="ro" data-labour>0.00</span></td>' +
            '<td data-lab="Material"><input class="mnr-in num" data-f="Material" inputmode="decimal" value="' + (ln.Material || 0) + '" /></td>' +
            /* ใช้ SVG ไม่ใช่อีโมจิ — อีโมจิวาดด้วยฟอนต์สีในตัว กำหนดสีจาก CSS ไม่ได้
               และหน้าตาเพี้ยนไปตามระบบปฏิบัติการ SVG คุมสีกับรูปทรงได้เองทั้งหมด */
            '<td data-lab="Picture"><div style="display:flex;gap:5px">' +
                '<button type="button" data-shot class="rowbtn cam' + (shotCount(i) ? ' has' : '') +
                   '" data-kind="LINE" data-row="' + i + '" title="' +
                   (ln.PhotoPath ? 'มีรูปแล้ว — ถ่ายใหม่ทับได้' : (ln._pend ? 'ถ่ายไว้แล้ว — จะอัปโหลดตอนบันทึก' : 'ถ่ายรูปแผล หรือเลือกจากคลังภาพ')) + '">' +
                   ICON_CAM +
                   /* ป้ายตัวเลขบอกว่าบรรทัดนี้มีกี่รูป — บรรทัดหนึ่งแนบได้หลายใบ
                      ไม่มีตัวเลขกำกับจะแยกไม่ออกว่าถ่ายไปแล้วกี่มุม */
                   (shotCount(i) > 1 ? '<span class="cnt">' + shotCount(i) + '</span>' : '') +
                '</button>' +
                '<button type="button" class="rowbtn del" data-del="' + i + '" title="ลบแถวนี้">' +
                   ICON_BIN +
                '</button>' +
            '</div></td>' +
            /* ปุ่มปิดฟอร์ม — โผล่เฉพาะตอนกางอยู่ (CSS ซ่อนไว้ในโหมดตาราง)
               วางไว้ท้ายสุดเพื่อให้เป็นสิ่งสุดท้ายที่นิ้วเจอหลังคีย์ครบ */
            '<td class="rowdone" data-lab=""><button type="button" class="mnr-btn primary" ' +
                 'data-done="' + i + '">เสร็จ</button></td>' +
            '</tr>';
    }

    function bindGrid() {
        var tb = $('lnTb');

        /* ช่องทั่วไป — เขียนกลับเข้า L ทันที */
        /* ──────────────────────────────────────────────────────────────
           จัดรูปตัวเลขตอนออกจากช่อง

           คนคีย์พิมพ์ ".5" หรือ ".25" เป็นปกติ เพราะเร็วกว่าพิมพ์ "0.5"
           แต่ถ้าปล่อยไว้แบบนั้น ค่าที่เห็นกับค่าที่เก็บดูไม่เหมือนกัน
           และ ".5" ในช่องที่คนอื่นมาอ่านต่อ ตีความผิดได้ว่าเป็น 5

           จัดรูปตอน blur ไม่ใช่ตอนพิมพ์ — จัดระหว่างพิมพ์จะไปขยับเคอร์เซอร์
           ของคนที่กำลังพิมพ์อยู่ ซึ่งน่ารำคาญกว่าปัญหาที่แก้
             ชั่วโมง  ทศนิยม 2 ตำแหน่งเสมอ   .5 -> 0.50   2 -> 2.00
             อื่น ๆ   เติม 0 นำหน้าให้         .25 -> 0.25  007 -> 7
           ────────────────────────────────────────────────────────────── */
        tb.querySelectorAll('[data-f="Manhours"], [data-f="Material"], ' +
                            '[data-f="Lenght"], [data-f="Width"], [data-f="RepeatQty"]')
          .forEach(function (el) {
            el.addEventListener('blur', function () {
                var f = this.getAttribute('data-f');
                var i = Number(this.closest('tr').getAttribute('data-i'));
                var ln = L[i];
                if (!ln) return;

                var v = num(this.value);
                if (f === 'RepeatQty') v = Math.max(1, Math.round(v));
                ln[f] = v;
                this.value = (f === 'Manhours') ? v.toFixed(2) : String(v);

                /* ขนาดกับจำนวนเป็นส่วนหนึ่งของราคา พอกรอกเสร็จต้องหาราคาใหม่
                   เดิมหาเฉพาะตอนเปลี่ยนรหัส ซึ่งคนคีย์รหัสก่อนแล้วค่อยใส่ขนาด
                   (ลำดับปกติของการคีย์) ตอนที่หา ขนาดยังเป็น 0 อยู่ จึงไม่เจอ
                   แถวราคาที่ระบุขนาด แล้วช่องค่าวัสดุค้างเป็น 0 ตลอด

                   ทำตอน blur ไม่ใช่ตอนพิมพ์ — พิมพ์ "120" จะยิง API 3 ครั้ง
                   (1, 12, 120) ซึ่งสองครั้งแรกเป็นขนาดที่ไม่มีใครตั้งใจคีย์ */
                applyStdRow(ln, this.closest('tr'));

                paintGridCalc();
                recalc();
            });
        });

        /* ตำแหน่งก็มีผลกับราคา เพราะมีราคาเฉพาะตำแหน่งได้
           อยู่คนละช่องกับกลุ่มตัวเลข จึงผูกแยก */
        tb.querySelectorAll('[data-f="LocationCode"]').forEach(function (el) {
            el.addEventListener('blur', function () {
                var i = Number(this.closest('tr').getAttribute('data-i'));
                if (L[i]) applyStdRow(L[i], this.closest('tr'));
            });
        });

        tb.querySelectorAll('[data-f]').forEach(function (el) {
            var ev = (el.tagName === 'SELECT') ? 'change' : 'input';
            el.addEventListener(ev, function () {
                var i = Number(this.closest('tr').getAttribute('data-i'));
                var f = this.getAttribute('data-f');
                var ln = L[i];
                if (!ln) return;

                if (f === 'LocationCode') {
                    /* บังคับตัวพิมพ์ใหญ่และตัดอักขระอื่นทิ้งระหว่างพิมพ์
                       เขียนค่ากลับลงช่องด้วย คนคีย์จะได้เห็นผลทันที */
                    var v = this.value.toUpperCase().replace(/[^A-Z0-9]/g, '').substring(0, 4);
                    if (this.value !== v) this.value = v;
                    ln[f] = v;
                    this.classList.toggle('bad', v.length > 0 && !locOk(v));
                }
                else if (f === 'RepeatQty') ln[f] = Math.max(1, Math.round(num(this.value)));
                else if (f === 'Lenght' || f === 'Width' || f === 'Manhours' || f === 'Material') {
                    ln[f] = num(this.value);
                    /* คนพิมพ์ทับเองแล้ว สีเขียว "ระบบเติมให้" จึงไม่จริงอีกต่อไป */
                    if (f === 'Material') this.classList.remove('autofill');
                }
                else ln[f] = this.value;

                /* เลือกชิ้นส่วนหรือวิธีซ่อมแล้ว เติมชั่วโมง/ค่าของมาตรฐานให้
                   เดิมทำเฉพาะในแผ่นคีย์ (applyStd) ซึ่งตอนนี้ไม่ได้ใช้แล้ว
                   เพราะคีย์ในตารางทุกเครื่อง ช่อง Material จึงค้างเป็น 0 ตลอด
                   แล้วยอดรวมออกมาน้อยกว่าที่ควรเป็น
                   เติมเฉพาะช่องที่ยังเป็น 0 — ไม่ทับตัวเลขที่คนคีย์ใส่เอง */
                if (f === 'CompCode' || f === 'RepairCode' || f === 'DamageCode') {
                    applyStdRow(ln, this.closest('tr'));
                }

                /* เปลี่ยน Part แล้วรายการ Component ต้องเปลี่ยนตาม และของเดิมใช้ไม่ได้แล้ว */
                if (f === 'PartName') {
                    ln.CompCode = '';
                    var cell = this.closest('tr').querySelector('[data-f="CompCode"]');
                    var sub = cmpPool().filter(function (x) { return (x.PartName || '') === ln.PartName; });
                    cell.innerHTML = selOpts(sub, '', true);
                }

                /* บรรทัดชื่อเต็มใต้ช่อง Component ต้องตามค่าที่เลือกเสมอ */
                if (f === 'PartName' || f === 'CompCode') {
                    var cap = this.closest('tr').querySelector('[data-cmpname]');
                    if (cap) cap.textContent = nameOfCmp(ln.CompCode);
                }

                markDirty();
                paintGridCalc();
                recalc();
            });
        });


        tb.querySelectorAll('[data-del]').forEach(function (b) {
            b.addEventListener('click', function () {
                var i = Number(this.getAttribute('data-del'));
                M.confirm({
                    icon: 'warning', danger: true,
                    title: 'ลบรายการที่ ' + (i + 1),
                    text: 'ลบแล้วเลขแถวที่เหลือจะเลื่อนขึ้น',
                    confirmButtonText: 'ลบ'
                }).then(function (ok) {
                    if (!ok) return;
                    L.splice(i, 1);
                    dropPendingLine(i);
                    if (editRow === i) editRow = -1;
                    else if (editRow > i) editRow--;
                    markDirty();
                    renderLines();
                    recalc();
                });
            });
        });

        /* ปุ่มกล้องในแถวไม่ต้องผูกที่นี่แล้ว — ผูกแบบ delegate ไว้ที่ document ครั้งเดียว
           เพราะตารางถูกวาดใหม่ทั้งก้อนทุกครั้งที่แก้ค่า การผูกซ้ำทุกรอบเปลืองเปล่า */

        tb.querySelectorAll('[data-done]').forEach(function (b) {
            b.addEventListener('click', function () { closeRow(); });
        });

        /* แตะที่เลขแถวเพื่อกางแถวนั้นขึ้นมาคีย์ — ใช้เลขแถวเป็นปุ่มเพราะเป็นที่ว่าง
           ที่กดได้โดยไม่บังช่องกรอก และอยู่ตำแหน่งเดิมเสมอแม้เลื่อนตารางไปทางขวา
           (คอลัมน์เลขแถวถูกล็อกไว้ติดขอบซ้าย) */
        tb.querySelectorAll('td.rn').forEach(function (td) {
            td.addEventListener('click', function () {
                var i = Number(this.closest('tr').getAttribute('data-i'));
                if (editRow === i) closeRow(); else openRow(i);
            });
        });
    }

    /* คำนวณค่าแรงของแต่ละแถวใหม่ โดยไม่แตะ DOM ส่วนที่คนกำลังพิมพ์อยู่ */
    function paintGridCalc() {
        var tb = $('lnTb');
        if (!tb) return;
        var rate = num($('rate').value);
        tb.querySelectorAll('tbody tr[data-i]').forEach(function (tr) {
            var ln = L[Number(tr.getAttribute('data-i'))];
            if (!ln) return;
            var cell = tr.querySelector('[data-labour]');
            if (cell) cell.textContent = M.n2(r2(ln.Manhours * rate));
            tr.classList.toggle('bad', !lineOk(ln));
        });
    }

    /* รหัสตำแหน่งถูกโครงสร้างไหม — ใช้กฎเดียวกับฝั่งเซิร์ฟเวอร์
       ด้าน(1) + ส่วน(1) + ช่วงแรก(1) + ช่วงสุดท้าย(1) หรือรหัสรวบยอด 3 ตัว */
    var LOC_F = 'RLTBFDUXIE', LOC_P = 'HTBGLRX';

    function locOk(c) {
        c = String(c || '').toUpperCase();
        if (c === 'IXXX' || c === 'EXXX' || c === 'XXXX') return true;
        if (c.length !== 4) return false;
        if (LOC_F.indexOf(c.charAt(0)) < 0) return false;
        if (LOC_P.indexOf(c.charAt(1)) < 0) return false;
        if (!/[0-9X]/.test(c.charAt(2))) return false;
        return /[0-9NX]/.test(c.charAt(3));
    }

    function lineOk(ln) {
        return !!(locOk(ln.LocationCode) && ln.PartName && ln.CompCode && ln.DamageCode &&
                  ln.RepairCode && ln.DamageType && ln.Party);
    }

    function renderCards() {
        var host = $('lines');
        if (!L.length) {
            host.innerHTML = '<div class="mnr-empty">ยังไม่มีรายการซ่อม — กดปุ่มด้านล่างเพื่อเพิ่ม</div>';
            $('lineCount').textContent = 'ยังไม่มีรายการ';
            return;
        }
        var rate = num($('rate').value);
        var h = '';
        for (var i = 0; i < L.length; i++) {
            var ln = L[i];
            var amt = r2(ln.Manhours * rate) + r2(ln.Material);
            /* บรรทัดเดียวพอ — รหัสล้วน ๆ อ่านเร็วกว่าคำแปล และไม่ทำให้รายการยาวเกินจอ
               (คำอธิบายยาว ๆ ใต้แต่ละแถวแบบหน้าจอ SeaOnline ตัดออกตามที่ขอ)
               รายละเอียดเต็มดูได้ตอนแตะเข้าไปแก้ */
            var what = ln.LocationCode + ' · ' + ln.CompCode + ' · ' +
                       ln.DamageCode + ' → ' + ln.RepairCode +
                       '  [' + (ln.DamageType || '') + ']';
            var dim = (ln.Lenght || ln.Width || ln.Height)
                ? '  ' + ln.Lenght + '×' + ln.Width + (ln.Height ? '×' + ln.Height : '') + ' ' + ln.UnitOfMeasure
                : '';
            h += '<div class="mnr-line">' +
                '<div class="head" data-edit="' + i + '">' +
                '<span class="no">' + (i + 1) + '</span>' +
                '<span class="what">' + M.esc(what) + M.esc(dim) + '</span>' +
                '<span class="cam' + (ln.PhotoPath ? ' has' : '') + '" title="' +
                   (ln.PhotoPath ? 'มีรูปแล้ว' : 'ยังไม่มีรูป') + '">📷</span>' +
                '<span class="amt">' + M.n2(amt) + '</span>' +
                '</div>' +
                '</div>';
        }
        host.innerHTML = h;
        $('lineCount').textContent = L.length + ' รายการ';
    }

    document.addEventListener('click', function (e) {
        var t = e.target.closest ? e.target.closest('[data-edit]') : null;
        if (t) openLine(Number(t.getAttribute('data-edit')));
    });

    /* ======================================================================
       รูปถ่าย
       ใช้ <input type="file" accept="image/*"> ไม่ล็อกเป็นกล้องอย่างเดียว
       คนคีย์จึงเลือกได้เองว่าจะถ่ายใหม่ หรือหยิบรูปที่ถ่ายไว้แล้วจากคลังภาพ
       (เคยใส่ capture="environment" ซึ่งบังคับเปิดกล้องทันที ถ่ายไว้ก่อนแล้วใช้ไม่ได้)
       ย่อรูปตั้งแต่ในเบราว์เซอร์ก่อนส่ง เพราะรูปจากกล้องมือถือใบละ 3-8 MB
       ส่งดิบ ๆ บนเน็ตลานตู้คือรอเป็นนาที ย่อแล้วเหลือหลักร้อย KB
       (เซิร์ฟเวอร์ย่อซ้ำอีกชั้นอยู่แล้ว ตรงนี้ทำเพื่อ "เวลาอัปโหลด" ล้วน ๆ)
       ====================================================================== */
    var SHOT_SIZE = 400;

    /* ย่อเป็นจตุรัส 400x400 ตั้งแต่ในเบราว์เซอร์
       ตัดกลางภาพ ไม่ยืด เพราะตู้ที่ถูกยืดจะดูบิดเบี้ยวและรอยเสียหายผิดสัดส่วน

       ย่อทีเดียวจาก 3000px เหลือ 400px จะได้ภาพนุ่มและขอบแตก
       canvas ของเบราว์เซอร์ใช้วิธีสุ่มจุด ไม่ได้เฉลี่ยจุดที่ถูกตัดทิ้ง
       จึงย่อทีละครึ่งจนใกล้ขนาดเป้าหมายก่อน (step-down)
       วิธีนี้ทุกจุดในภาพต้นฉบับมีส่วนร่วมกับผลลัพธ์ ภาพจึงคมกว่าชัดเจน */
    function shrink(file) {
        return new Promise(function (resolve, reject) {
            var fr = new FileReader();
            fr.onerror = function () { reject(new Error('อ่านไฟล์รูปไม่ได้')); };
            fr.onload = function () {
                var img = new Image();
                img.onerror = function () { reject(new Error('ไฟล์นี้ไม่ใช่รูปภาพ')); };
                img.onload = function () {
                    /* กรอบจตุรัสที่ใหญ่ที่สุดกลางภาพต้นฉบับ */
                    var side = Math.min(img.width, img.height);
                    var sx = Math.round((img.width - side) / 2);
                    var sy = Math.round((img.height - side) / 2);

                    var cur = document.createElement('canvas');
                    cur.width = side;
                    cur.height = side;
                    var cx = cur.getContext('2d');
                    cx.imageSmoothingEnabled = true;
                    cx.imageSmoothingQuality = 'high';
                    cx.drawImage(img, sx, sy, side, side, 0, 0, side, side);

                    /* ย่อทีละครึ่งจนเหลือไม่เกินสองเท่าของขนาดเป้าหมาย */
                    var cs = side;
                    while (cs > SHOT_SIZE * 2) {
                        var half = Math.max(SHOT_SIZE, Math.round(cs / 2));
                        var tmp = document.createElement('canvas');
                        tmp.width = half;
                        tmp.height = half;
                        var tc = tmp.getContext('2d');
                        tc.imageSmoothingEnabled = true;
                        tc.imageSmoothingQuality = 'high';
                        tc.drawImage(cur, 0, 0, cs, cs, 0, 0, half, half);
                        cur = tmp;
                        cs = half;
                    }

                    var out = document.createElement('canvas');
                    out.width = SHOT_SIZE;
                    out.height = SHOT_SIZE;
                    var oc = out.getContext('2d');
                    oc.imageSmoothingEnabled = true;
                    oc.imageSmoothingQuality = 'high';
                    oc.drawImage(cur, 0, 0, cs, cs, 0, 0, SHOT_SIZE, SHOT_SIZE);

                    /* 0.92 สูงกว่าค่าปกติ เพราะ 400px เล็กอยู่แล้ว
                       บีบแรงกว่านี้รอยร้าว/สนิมจะเละจนดูไม่ออกว่าเสียหายตรงไหน
                       (เซิร์ฟเวอร์ยังเน้นขอบให้อีกชั้นก่อนเก็บลงดิสก์) */
                    resolve(out.toDataURL('image/jpeg', 0.92));
                };
                img.src = fr.result;
            };
            fr.readAsDataURL(file);
        });
    }

    /* ──────────────────────────────────────────────────────────────
       กดปุ่มกล้อง → ถามว่าจะ "ถ่ายรูป" หรือ "เลือกจากคลังภาพ"
       ถ่ายรูป = เปิดกล้องในหน้าเว็บ (M.cam) ถ่ายรัว ๆ เห็นรูปที่ถ่ายไปแล้ว
                 ลบทิ้งได้ แล้วกดตกลงทีเดียว — แบบเดียวกับหน้า TakePhotoSub
       คลังภาพ = เปิดตัวเลือกไฟล์ของเครื่องตามปกติ

       รูปที่ได้จากสองทางเป็น File เหมือนกัน จึงเข้าท่ออัปโหลดเดิมได้เลย
       ────────────────────────────────────────────────────────────── */
    /* ──────────────────────────────────────────────────────────────
       รูปของใบนี้

       หนึ่งบรรทัดซ่อมมีได้หลายรูป เก็บเป็นรายชื่อไฟล์คั่นด้วยจุลภาคใน
       EstimateD.PhotoPath  ("LINE_007_01.jpg,LINE_007_02.jpg")
       ค่าที่บันทึกไว้แต่เดิมเป็น path เต็ม จึงตัดเอาเฉพาะชื่อไฟล์ท้ายสุด
       ────────────────────────────────────────────────────────────── */
    function nameOnly(s) {
        var v = String(s || '').trim();
        var k = Math.max(v.lastIndexOf('\\\\'), v.lastIndexOf('/'));
        return k >= 0 ? v.substring(k + 1) : v;
    }

    function namesOf(raw) {
        var out = [];
        String(raw || '').split(',').forEach(function (x) {
            var n = nameOnly(x);
            if (n && out.indexOf(n) < 0) out.push(n);
        });
        return out;
    }

    /* URL ของรูปที่เก็บไว้แล้ว — ให้ API อ่านไฟล์จาก share ส่งมาให้
       ต่อ t= เวลาไว้กันเบราว์เซอร์แคชรูปเก่าหลังถ่ายทับ */
    function shotUrl(name) {
        return 'api_mnr.ashx?op=photo.view&estimateNo=' + encodeURIComponent(H.EstimateNo) +
               '&name=' + encodeURIComponent(name) + '&t=' + Date.now();
    }

    /* รูปทั้งหมดที่ผูกกับปุ่มที่กด — รวมทั้งที่อยู่บนเซิร์ฟเวอร์แล้วและที่ยังรอส่ง
       รูปตู้  = หน้าตู้ + ป้าย CSC
       รูปแผล = ทุกใบของบรรทัดนั้น */
    function shotsFor(kind, rowIdx) {
        var out = [];

        if (kind === 'BOX') {
            /* รูปตู้ไม่จำกัดจำนวน เก็บเป็นรายชื่อไฟล์ใน EstimateH.PhotoFront
               ใบเก่าที่บันทึกก่อนเปลี่ยนมาแบบนี้ มีรูป CSC แยกอยู่อีกช่อง
               จึงเอามาต่อท้ายให้ด้วย ไม่งั้นรูปที่เคยถ่ายไว้จะหายไปจากสายตา */
            namesOf(H.PhotoFront).forEach(function (n, i) {
                out.push({
                    kind: 'BOX', seq: 0, row: 0, name: n,
                    cap: 'รูปตู้ที่ ' + (i + 1), src: shotUrl(n)
                });
            });
            if (H.PhotoCsc) {
                out.push({
                    kind: 'CSC', seq: 0, row: 0, name: nameOnly(H.PhotoCsc),
                    cap: 'ป้าย CSC', src: shotUrl(nameOnly(H.PhotoCsc))
                });
            }
            pending.forEach(function (s) {
                if (s.kind !== 'BOX') return;
                out.push({
                    kind: 'BOX', seq: 0, row: 0, pend: s,
                    cap: 'รูปตู้ (ยังไม่ได้บันทึก)', src: s.dataUrl
                });
            });
            return out;
        }

        var ln = L[rowIdx];
        if (ln) {
            namesOf(ln.PhotoPath).forEach(function (n, i) {
                out.push({
                    kind: 'LINE', seq: rowIdx + 1, row: rowIdx, name: n,
                    cap: 'แผลบรรทัดที่ ' + (rowIdx + 1) + ' · รูปที่ ' + (i + 1),
                    src: shotUrl(n)
                });
            });
        }
        /* รูปที่ยังไม่ได้อัปโหลดต่อท้าย — ยังไม่มีชื่อไฟล์ ดูได้จาก dataUrl */
        pending.forEach(function (s, i) {
            if (s.kind !== 'LINE' || s.rowIdx !== rowIdx) return;
            out.push({
                kind: 'LINE', seq: rowIdx + 1, row: rowIdx, pend: s,
                cap: 'แผลบรรทัดที่ ' + (rowIdx + 1) + ' (ยังไม่ได้บันทึก)',
                src: s.dataUrl
            });
        });
        return out;
    }

    /* รูปที่รออัปโหลดของช่องนั้น (ใช้กับรูปตู้ซึ่งมีช่องละใบ) */
    function pendingItem(kind, rowIdx) {
        for (var i = 0; i < pending.length; i++) {
            var s = pending[i];
            if (s.kind !== kind) continue;
            if (kind === 'LINE' && s.rowIdx !== rowIdx) continue;
            return {
                kind: kind, seq: (kind === 'LINE') ? rowIdx + 1 : 0, row: rowIdx, pend: s,
                cap: (kind === 'LINE' ? 'แผลบรรทัดที่ ' + (rowIdx + 1)
                                      : (kind === 'FRONT' ? 'หน้าตู้' : 'ป้าย CSC')) + ' (ยังไม่ได้บันทึก)',
                src: s.dataUrl
            };
        }
        return null;
    }

    /* ลบรูปหนึ่งใบ — ยังไม่ได้อัปโหลดก็แค่เอาออกจากคิว ไม่ต้องกวนเซิร์ฟเวอร์ */
    function removeShot(it) {
        if (it.pend) {
            var k = pending.indexOf(it.pend);
            if (k >= 0) pending.splice(k, 1);
            syncPendFlag(it.row);
            renderLines();
            paintPhotoHint();
            M.toast('ลบรูปแล้ว', 'ok', 1800);
            return Promise.resolve();
        }

        return M.api('photo.delete', {
            body: { estimateNo: H.EstimateNo, kind: it.kind, seq: it.seq, name: it.name }
        }).then(function () {
            if (it.kind === 'CSC') H.PhotoCsc = '';
            if (it.kind === 'BOX') {
                H.PhotoFront = namesOf(H.PhotoFront)
                    .filter(function (n) { return n !== it.name; }).join(',');
            }
            if (it.kind === 'LINE' && L[it.row]) {
                var left = namesOf(L[it.row].PhotoPath).filter(function (n) { return n !== it.name; });
                L[it.row].PhotoPath = left.join(',');
            }
            renderLines();
            paintPhotoHint();
            M.toast('ลบรูปแล้ว', 'ok', 1800);
        })['catch'](function (e) {
            M.alert({ icon: 'error', title: 'ลบรูปไม่สำเร็จ', text: e.message });
        });
    }

    /* ธง _pend บอกว่าบรรทัดนี้มีรูปรออัปโหลดอยู่ ใช้ระบายสีปุ่มในตาราง */
    function syncPendFlag(rowIdx) {
        if (!L[rowIdx]) return;
        var has = pending.some(function (s) { return s.kind === 'LINE' && s.rowIdx === rowIdx; });
        if (has) L[rowIdx]._pend = 1; else delete L[rowIdx]._pend;
    }

    /* จำนวนรูปที่ผูกกับปุ่มนั้น ใช้ขึ้นป้ายตัวเลขบนปุ่มในตาราง */
    function shotCount(rowIdx) {
        var ln = L[rowIdx];
        var n = ln ? namesOf(ln.PhotoPath).length : 0;
        pending.forEach(function (s) { if (s.kind === 'LINE' && s.rowIdx === rowIdx) n++; });
        return n;
    }
    /* ──────────────────────────────────────────────────────────────
       กดปุ่มกล้อง → เมนูสามทาง

         ถ่ายรูป          เปิดกล้องในหน้าเว็บ ถ่ายรัว ๆ ได้หลายใบ
         เลือกจากคลังภาพ  เลือกได้ทีละหลายรูป
         ดูรูปที่แนบไว้    เปิดดูใบใหญ่ เลื่อนดูทีละใบ ลบทิ้งได้

       เดิมกดแล้วถ้ามีรูปอยู่จะเด้งไปหน้าดูรูปเลย ทำให้ "ถ่ายเพิ่ม" ไม่ได้
       ต้องลบของเดิมก่อนซึ่งไม่มีใครอยากทำ เมนูนี้จึงให้เลือกเองทุกครั้ง
       ────────────────────────────────────────────────────────────── */
    function askShot(btn) {
        var kind = btn.getAttribute('data-kind');
        var rowAttr = btn.getAttribute('data-row');
        var rowIdx = (rowAttr !== null && rowAttr !== '') ? Number(rowAttr)
                   : (editIdx >= 0 ? editIdx : L.length);

        var have = shotsFor(kind, rowIdx);
        var title = (kind === 'BOX') ? 'รูปตู้' : 'รูปแผลบรรทัดที่ ' + (rowIdx + 1);

        /* ไม่จำกัดจำนวนรูปทั้งรูปตู้และรูปแผล — จะถ่ายกี่มุมก็เรื่องของหน้างาน
           เพดานเดียวที่มีคือ 99 ใบต่อช่อง ซึ่งฝั่งเซิร์ฟเวอร์กันไว้ให้แล้ว */
        var items = [
            { key: 'cam', icon: '📸', label: 'ถ่ายรูป', sub: 'เปิดกล้อง ถ่ายได้หลายใบรวดเดียว' },
            { key: 'lib', icon: '🖼️', label: 'เลือกจากคลังภาพ', sub: 'เลือกได้ทีละหลายรูป' }
        ];
        if (have.length) {
            items.push({
                key: 'view', icon: '🏞️',
                label: 'ดูรูปที่แนบไว้ (' + have.length + ')',
                sub: 'เลื่อนดูทีละใบ ลบทิ้งได้'
            });
        }

        M.sheetChoice({ title: title, items: items }).then(function (key) {
            if (key === 'view') {
                M.lightbox.open(have, 0, function (it) { removeShot(it); });
                return;
            }
            if (key !== 'cam' && key !== 'lib') return;

            M.photo({ how: key, max: 0, title: title }).then(function (files) {
                if (!files || !files.length) return;
                files.reduce(function (chain, f) {
                    return chain.then(function () { return sendShot(btn, f, kind, rowIdx); });
                }, Promise.resolve());
            });
        });
    }
    /* ──────────────────────────────────────────────────────────────
       รูปที่ถ่ายก่อนกดบันทึก

       รูปบนเซิร์ฟเวอร์เก็บในโฟลเดอร์ที่ตั้งชื่อจากเลขที่ EOR ซึ่งยังไม่มี
       จนกว่าจะบันทึก เดิมจึงบังคับให้บันทึกก่อนถึงจะถ่ายได้ — แต่ลำดับนั้น
       สวนทางกับการทำงานจริง คนตรวจตู้ยืนอยู่หน้าตู้ ถ่ายรูปก่อนแล้วค่อยคีย์

       จึงพักรูปไว้ในหน่วยความจำก่อน (ย่อเป็น 400x400 เรียบร้อยแล้ว)
       พอบันทึกได้เลขใบเมื่อไหร่ ค่อยยิงขึ้นไปทั้งชุดให้เองโดยไม่ต้องสั่ง
       ────────────────────────────────────────────────────────────── */
    var pending = [];

    /* ──────────────────────────────────────────────────────────────
       ชื่อโฟลเดอร์/ไฟล์รูปของบรรทัดซ่อม — ตั้งจาก "เนื้อหาของแผล"

         BL1N_FPP_BR_SN          ตำแหน่ง_ชิ้นส่วน_ความเสียหาย_วิธีซ่อม
         BL1N_FPP_BR_SN_1044     ต่อด้วยราคา เมื่อสี่รหัสซ้ำกับบรรทัดอื่น

       ทำไมไม่ใช้เลขบรรทัด: เลขบรรทัดเปลี่ยนได้เมื่อกดเรียงลำดับหรือลบแถว
       โฟลเดอร์ LINE_001 จึงกลายเป็นของอีกแผลหนึ่งทั้งที่ไฟล์ไม่ได้ย้ายไปไหน
       ชื่อที่มาจากตัวแผลเองจะติดไปกับแผลเสมอ

       ⚠ ราคาเป็นค่าที่แก้ได้ตลอด ถ้าแก้หลังถ่ายรูปแล้ว ชื่อไฟล์เดิมจะไม่ตรง
         ราคาใหม่ (ระบบยังทำงานถูก เพราะยึดชื่อไฟล์จากคอลัมน์ PhotoPath)
         จึงใช้ราคาเฉพาะตอนที่จำเป็นต้องแยกความต่างเท่านั้น ไม่ใส่ทุกใบ
       ────────────────────────────────────────────────────────────── */
    function photoKey(rowIdx) {
        var ln = L[rowIdx];
        if (!ln) return '';

        function part(v) {
            return String(v == null ? '' : v).toUpperCase().replace(/[^A-Z0-9]/g, '');
        }
        var p = [part(ln.LocationCode), part(ln.CompCode),
                 part(ln.DamageCode), part(ln.RepairCode)];
        /* ขาดรหัสตัวใดตัวหนึ่ง = ตั้งชื่อตามเนื้อหาไม่ได้
           ปล่อยให้เซิร์ฟเวอร์ถอยไปใช้ LINE_nnn แบบเดิม */
        for (var i = 0; i < p.length; i++) if (!p[i]) return '';
        /* ส่งแค่สี่รหัส ไม่ต่อราคา
           กรณีสองบรรทัดคิดชื่อได้เหมือนกัน (GRS ตำแหน่งเดียวกัน) ฝั่งเซิร์ฟเวอร์
           จะเติม _2 _3 ให้เอง แล้วตรึงไว้ด้วยชื่อไฟล์ที่บันทึกไปแล้ว
           ทำที่เซิร์ฟเวอร์เพราะมันเห็นว่าบรรทัดอื่นจองชื่อไหนไปแล้วบ้างจริง ๆ
           ส่วนฝั่งนี้เห็นแค่ข้อมูลที่ยังไม่ได้บันทึก */
        return p.join('_');
    }


    /* บันทึกเสร็จแล้วมีเลขใบ — ส่งรูปที่ค้างอยู่ขึ้นไปทีเดียว */
    function flushPending() {
        if (!pending.length || !H.EstimateNo) return Promise.resolve();
        var queue = pending.slice(0);
        pending = [];
        M.toast('กำลังอัปโหลดรูปที่ถ่ายไว้ ' + queue.length + ' รูป…', 'info', 2200);

        return queue.reduce(function (chain, s) {
            return chain.then(function () {
                return M.api('photo.upload', {
                    body: {
                        estimateNo: H.EstimateNo, kind: s.kind,
                        seq: (s.kind === 'LINE') ? s.rowIdx + 1 : 0,
                        key: (s.kind === 'LINE') ? photoKey(s.rowIdx) : '',
                        data: s.dataUrl
                    }
                }).then(function (d) {
                    if (s.kind === 'BOX') {
                        H.PhotoFront = (d.names && d.names.length)
                            ? d.names.join(',') : nameOnly(d.path);
                    }
                    if (s.kind === 'LINE' && L[s.rowIdx]) {
                        L[s.rowIdx].PhotoPath = (d.names && d.names.length)
                            ? d.names.join(',') : nameOnly(d.path);
                        delete L[s.rowIdx]._pend;
                    }
                })['catch'](function (err) {
                    /* ส่งไม่ผ่านใบไหน เอากลับเข้าคิวไว้ ให้ลองใหม่ตอนบันทึกครั้งหน้า
                       ดีกว่าทิ้งรูปที่คนอุตส่าห์เดินไปถ่ายมาแล้วเงียบ ๆ */
                    pending.push(s);
                    M.toast('อัปโหลดรูปไม่สำเร็จ: ' + err.message, 'err');
                });
            });
        }, Promise.resolve()).then(function () {
            renderLines();
            paintPhotoHint();
            if (!pending.length) M.toast('อัปโหลดรูปครบแล้ว', 'ok', 2000);
        });
    }

    /* ลบแถวไหน รูปที่รอส่งของแถวนั้นต้องหายตามไปด้วย
       และแถวที่อยู่ถัดลงไปเลื่อนเลขขึ้นหนึ่ง ไม่งั้นรูปจะไปโผล่ผิดแถว
       ซึ่งแย่กว่ารูปหาย เพราะมันดูเหมือนถูกต้องจนกว่าจะมีคนสังเกตเห็น */
    function dropPendingLine(i) {
        pending = pending.filter(function (s) {
            return !(s.kind === 'LINE' && s.rowIdx === i);
        });
        pending.forEach(function (s) {
            if (s.kind === 'LINE' && s.rowIdx > i) s.rowIdx--;
        });
    }

    /* _pend เป็นธงของฝั่งหน้าจอล้วน ๆ อย่าส่งขึ้นไปปนกับข้อมูลจริง */
    function linesForSave() {
        return L.map(function (ln) {
            var o = {}, k;
            for (k in ln) if (Object.prototype.hasOwnProperty.call(ln, k) && k !== '_pend') o[k] = ln[k];
            return o;
        });
    }

    /* ส่งรูปหนึ่งใบ — มีเลขใบแล้วยิงขึ้นเลย ยังไม่มีก็พักไว้ในคิว */
    function sendShot(tile, file, kind, rowIdx) {
        var seq = (kind === 'LINE') ? rowIdx + 1 : 0;

        tile.classList.add('busy');
        /* ปุ่มในตารางคีย์เป็นไอคอนล้วน ไม่มีข้อความให้เปลี่ยน — บอกสถานะด้วย .busy พอ */
        var cap = tile.querySelector('.tx') || tile.querySelector('.cap');
        var capWas = cap ? cap.textContent : '';
        if (cap) cap.textContent = 'กำลังส่ง…';

        return shrink(file).then(function (dataUrl) {
            /* ยังไม่มีเลขใบ — เก็บไว้ก่อน แล้วแสดงผลให้เหมือนส่งสำเร็จทุกอย่าง
               คนถ่ายไม่ต้องรู้ว่าเบื้องหลังรูปอยู่ที่ไหน รู้แค่ว่า "ติดแล้ว" */
            if (!H.EstimateNo) {
                /* ทุกชนิดสะสมได้หมด ไม่มีช่องตายตัวให้ต้องแทนที่อีกแล้ว */
                pending.push({ kind: kind, rowIdx: rowIdx, dataUrl: dataUrl });
                if (cap) showShot(tile, dataUrl, capWas);
                else tile.classList.add('has');
                if (kind === 'LINE') { syncPendFlag(rowIdx); renderLines(); }
                paintPhotoHint();
                markDirty();
                /* ไม่แจ้งเตือนตอนเก็บรูป — รูปย่อขึ้นในปุ่มและตัวนับขยับให้เห็นอยู่แล้ว
                   ป้ายที่เด้งซ้ำทุกใบตอนเลือกมาหลายรูป บังจอจนคีย์งานต่อไม่ได้ */
                return null;
            }

            return M.api('photo.upload', {
                body: {
                    estimateNo: H.EstimateNo, kind: kind, seq: seq,
                    key: (kind === 'LINE') ? photoKey(rowIdx) : '',
                    data: dataUrl
                }
            }).then(function (d) {
                if (cap) showShot(tile, dataUrl, capWas);
                else tile.classList.add('has');
                if (kind === 'LINE' && L[rowIdx]) {
                    /* เซิร์ฟเวอร์คืนรายชื่อไฟล์ทั้งหมดของบรรทัดนั้นกลับมา
                       เชื่อของเซิร์ฟเวอร์เสมอ เพราะมันเป็นคนตั้งเลขลำดับรูป */
                    L[rowIdx].PhotoPath = (d.names && d.names.length)
                        ? d.names.join(',') : nameOnly(d.path);
                    renderLines();
                }
                if (kind === 'BOX') {
                    H.PhotoFront = (d.names && d.names.length)
                        ? d.names.join(',') : nameOnly(d.path);
                }
                /* ไม่แจ้งทีละรูปเช่นกัน — เลือกมา 9 รูปก็จะได้ป้าย 9 อันซ้อนบังจอ
                   รูปย่อที่ขึ้นในปุ่มกับตัวนับบอกผลชัดกว่าป้ายที่หายไปใน 2 วินาที */
                paintPhotoHint();
            });
        }).catch(function (err) {
            if (cap) cap.textContent = capWas;
            M.alert({ icon: 'error', title: 'แนบรูปไม่สำเร็จ', text: err.message });
        }).then(function () {
            tile.classList.remove('busy');
        });
    }

    /* ชิปถ่ายรูปข้างเลขตู้ — ใส่รูปย่อไว้ในชิปเลย เห็นทันทีว่าถ่ายอะไรไป */
    function showShot(tile, src, cap) {
        var img = tile.querySelector('img');
        if (!img) {
            img = document.createElement('img');
            tile.insertBefore(img, tile.firstElementChild.nextSibling);
        }
        img.src = src;
        tile.classList.add('has');
        var tx = tile.querySelector('.tx') || tile.querySelector('.cap');
        if (tx) tx.textContent = cap + ' ✓';
    }

    /* ใบที่โหลดมาแก้ รูปอยู่บน share ที่เบราว์เซอร์เปิดตรง ๆ ไม่ได้
       จึงบอกแค่ว่า "มีแล้ว" ไม่พยายามโหลดภาพมาแสดง */
    function markShotDone(tileId, cap) {
        var tile = $(tileId);
        if (!tile) return;
        tile.classList.add('has');
        var tx = tile.querySelector('.tx');
        if (tx) tx.textContent = cap + ' ✓';
    }

    /* ปุ่มกล้องปุ่มเดียวบอกความคืบหน้าด้วยตัวเลข n/2 ซึ่งอ่านจบในครึ่งวินาที
       ข้อความยาว ๆ อย่าง "ยังขาดป้าย CSC" กินที่และคนอ่านข้ามอยู่ดี
       ชื่อรูปที่ยังขาดย้ายไปอยู่ใน tooltip แทน สำหรับคนที่อยากรู้จริง ๆ */
    /* ตัวนับบนปุ่มรูปตู้ — บอกจำนวนรูปที่มี ไม่ใช่ความคืบหน้าเทียบเพดาน
       เพราะไม่มีเพดานแล้ว จะถ่ายกี่มุมก็ได้ตามหน้างาน */
    function paintPhotoHint() {
        var el = $('photoHint');
        if (!el) return;
        var n = shotsFor('BOX', 0).length;
        el.textContent = String(n);
        /* ยังไม่มีรูปก็ไม่ต้องขึ้นป้ายเลข 0 ให้รกปุ่ม */
        el.classList.toggle('mnr-hide', n === 0);

        var box = $('shotBar');
        if (box) {
            box.classList.toggle('done', n > 0);
            box.title = n ? (n + ' รูป — แตะเพื่อถ่ายเพิ่มหรือดู/ลบ')
                          : 'ถ่ายรูปตู้ หรือเลือกจากคลังภาพ';
        }
    }

    /* บอกในแผ่นคีย์ว่าบรรทัดนี้มีรูปแล้วหรือยัง
       ถ่ายได้เสมอ ไม่ต้องรอบันทึกใบก่อน — รูปที่ถ่ายก่อนบันทึกจะพักไว้ในเครื่อง
       แล้วอัปโหลดให้เองตอนกดบันทึก (ดู flushPending) */
    function paintLinePhoto(idx, ln) {
        var tile = $('shotLine');
        tile.classList.remove('has');
        var img = tile.querySelector('img');
        if (img) img.remove();
        tile.querySelector('.cap').textContent = 'ถ่ายรูปแผล';

        if (ln && ln.PhotoPath) {
            tile.classList.add('has');
            $('lnPhotoNote').textContent = 'แนบรูปไว้แล้ว — ถ่ายใหม่ทับได้';
        } else if (ln && ln._pend) {
            tile.classList.add('has');
            $('lnPhotoNote').textContent = 'ถ่ายไว้แล้ว — จะอัปโหลดให้ตอนกดบันทึก';
        } else {
            $('lnPhotoNote').textContent = 'แตะเพื่อถ่ายรูปแผลนี้ หรือเลือกจากคลังภาพ';
        }
    }

    /* ======================================================================
       ยอดรวม — คำนวณแบบเดียวกับ MnRCalc บนเซิร์ฟเวอร์ เพื่อให้เลขที่เห็นตรงกัน
       ====================================================================== */
    /* ⚠ Repeat ไม่เข้าสูตรคิดเงิน — ตรงกับที่ ONE ออกจริง
         Labour   = Hour * Rate
         Material = Material (ตามที่คีย์ ไม่คูณ Repeat)
       ตรวจกับใบ THLCHKRC5-102640 ของ ONE: แถว Hour 0.25 Repeat 14 Rate 80
       ONE ออก Labour = 20 ไม่ใช่ 280 — Repeat เป็นจำนวนครั้งที่พบแผลแบบเดียวกัน
       ใช้รายงานอย่างเดียว คนคีย์รวมชั่วโมง/ค่าของทั้งหมดมาใส่เองแล้ว */
    /* ======================================================================
       พิมพ์ใบ EOR เป็นสลิป
       อ่านค่าจากช่องกรอกตรง ๆ ไม่ใช่จาก H เพราะ H คือค่าที่โหลดมาครั้งล่าสุด
       ส่วนที่คนคีย์แก้ไปแล้วแต่ยังไม่บันทึกจะอยู่ในช่องเท่านั้น
       ใบที่พิมพ์ต้องตรงกับสิ่งที่เห็นบนจอ ไม่ใช่ตรงกับสิ่งที่อยู่ในฐานข้อมูล
       ====================================================================== */
    function txt(id) {
        var e = $(id);
        if (!e) return '';
        if (e.tagName === 'SELECT') {
            var o = e.options[e.selectedIndex];
            return o ? (o.value || '').trim() : '';
        }
        return (e.value || '').trim();
    }

    function openSlip() {
        if (!window.MnR || !MnR.slip) {
            M.msg('topMsg', 'err', 'โหลดส่วนพิมพ์ใบไม่สำเร็จ — ลองรีเฟรชหน้า');
            return;
        }
        if (!L.length) {
            M.toast('ยังไม่มีรายการซ่อม — พิมพ์ได้แต่ใบจะไม่มีรายละเอียด', 'warn');
        }
        MnR.slip.open({
            head: {
                estNo: txt('estNo'), rev: txt('rev'),
                status: (H.EdiStatus || '').trim().toUpperCase(),
                con: txt('con'), iso: txt('iso'), segEquip: txt('segEquip'),
                op: txt('op'), grading: txt('grading'), mgw: txt('mgw'),
                built: txt('built'), csc: txt('csc'), cscNo: txt('cscNo'),
                maker: txt('maker'), model: txt('model'),
                gin: txt('gin'), ginType: txt('ginType'), ginDate: txt('ginDate'),
                carrier: txt('carrier'), vessel: txt('vessel'), voy: txt('voy'),
                estDate: txt('estDate'), compDate: txt('compDate'),
                cat: txt('cat'), remark: txt('remark'), note: txt('note'),
                /* ข้อมูลตัวตู้จากระบบลาน — ไม่ได้อยู่ในช่องกรอก จึงส่งจากตัวแปร */
                conStatus: conMeta.status,
                conRemark: conMeta.remark,
                customer: conMeta.customer,
                isoSize: conMeta.sizeType
            },
            lines: L,
            rate: num($('rate').value),
            curr: txt('curr') || 'THB',
            ltax: txt('ltax'),
            printedBy: (me && me.user) ? me.user : ''
        });
    }

    function recalc() {
        var rate = num($('rate').value);
        var lt = num($('ltax').value);
        var mt = num($('mtax').value);
        var lab = 0, mat = 0;
        for (var i = 0; i < L.length; i++) {
            var ln = L[i];
            lab += r2(ln.Manhours * rate);
            mat += r2(ln.Material);
        }
        lab = r2(lab); mat = r2(mat);
        /* ภาษีไม่เข้ายอดของใบประเมิน (ดูเหตุผลที่ paintSummary)
           เปอร์เซ็นต์ที่หัวใบยังเก็บไว้สำหรับขั้นตอนวางบิล */
        $('totVal').textContent = M.n2(lab + mat);
        $('totBrk').textContent = 'ค่าแรง ' + M.n2(lab) + ' · ค่าของ ' + M.n2(mat) +
            ' · ' + L.length + ' รายการ';
        paintSummary(rate, lt, mt);
        runRules();
    }

    /* ตารางสรุปแบบเดียวกับที่ ONE แสดง — แยกตามผู้รับผิดชอบ (Account)
       และแยกยอดตามสาเหตุ (Type) ซึ่งเป็นตัวเลขที่สายเรือใช้ตรวจ */
    var PARTY_NAME = { O: 'Owner', U: 'User', I: 'Insurance', D: 'Depot', S: 'Surveyor', X: 'Other' };

    function paintSummary(rate, lt, mt) {
        var by = {};
        for (var i = 0; i < L.length; i++) {
            var ln = L[i];
            var p = (ln.Party || 'O').toUpperCase();
            if (!by[p]) by[p] = { dmg: 0, wt: 0, ir: 0, cle: 0, lab: 0, mat: 0 };
            var lab = r2(ln.Manhours * rate);
            var mat = r2(ln.Material);
            by[p].lab += lab;
            by[p].mat += mat;
            var ty = (ln.DamageType || 'DMG').toUpperCase();
            if (ty === 'W/T') by[p].wt += lab + mat;
            else if (ty === 'I/R') by[p].ir += lab + mat;
            else if (ty === 'CLE') by[p].cle += lab + mat;
            else by[p].dmg += lab + mat;
        }

        var tb = $('sumTb').querySelector('tbody');
        var keys = Object.keys(by);
        if (!keys.length) {
            tb.innerHTML = '<tr><td colspan="9"><div class="mnr-empty">ยังไม่มีรายการ</div></td></tr>';
            return;
        }
        var h = '';
        for (var k = 0; k < keys.length; k++) {
            var p2 = keys[k], v = by[p2];
            /* ⚠ ภาษีไม่เข้ายอดรวมของใบประเมิน
               ตรวจกับใบจริงของ ONE: หัวใบตั้ง Labour Tax% 7 แต่แถวสรุปออก
               Tax 0 และ Total 210 = Labour 60 + Material 150
               เปอร์เซ็นต์ที่หัวใบเป็นค่าสำหรับตอนวางบิล ไม่ใช่ตอนประเมิน
               ใบประเมินจึงส่งยอดก่อนภาษีให้สายเรืออนุมัติ */
            var tax = 0;
            h += '<tr>' +
                 '<td><strong>' + M.esc(PARTY_NAME[p2] || p2) + '</strong></td>' +
                 '<td class="n">' + M.n2(v.dmg) + '</td>' +
                 '<td class="n">' + M.n2(v.wt) + '</td>' +
                 '<td class="n">' + M.n2(v.ir) + '</td>' +
                 '<td class="n">' + M.n2(v.cle) + '</td>' +
                 '<td class="n">' + M.n2(v.lab) + '</td>' +
                 '<td class="n">' + M.n2(v.mat) + '</td>' +
                 '<td class="n">' + M.n2(tax) + '</td>' +
                 '<td class="n"><strong>' + M.n2(v.lab + v.mat) + '</strong></td>' +
                 '</tr>';
        }
        tb.innerHTML = h;
        paintMatWarn();
    }

    /* ──────────────────────────────────────────────────────────────
       เตือนเมื่อมีแถวที่ค่าของ (Material) ยังเป็น 0

       ยอดรวมของใบประเมิน = ค่าแรง + ค่าของ  ถ้าลืมใส่ค่าของ ยอดจะต่ำกว่าจริง
       โดยที่หน้าจอไม่ได้ผิดอะไรเลย — เลข 0 ในตารางดูเหมือนค่าที่ตั้งใจใส่
       แยกไม่ออกจาก "ยังไม่ได้ใส่" จึงต้องบอกออกมาตรง ๆ

       (ตัวอย่างจริง: ใบของ ONE มีค่าของ 100 กับ 50 รวม 150 ทำให้ยอด 210
        ถ้าคีย์แต่ชั่วโมงจะได้แค่ 60 ซึ่งถูกตามสูตร แต่ไม่ใช่ยอดที่ต้องการ)

       ค่าของบางรายการเป็น 0 จริง ๆ ก็มี เช่น งานเคาะหรือทำความสะอาด
       จึงเป็นคำเตือน ไม่ใช่การบล็อกไม่ให้บันทึก
       ────────────────────────────────────────────────────────────── */
    function paintMatWarn() {
        var el = $('matWarn');
        if (!el) return;

        var rows = [];
        for (var i = 0; i < L.length; i++) {
            if (!num(L[i].Material)) rows.push(i + 1);
        }

        if (!rows.length || !L.length) {
            el.className = 'mnr-hide';
            el.textContent = '';
            return;
        }

        el.className = 'mnr-msg warn';
        el.innerHTML = '<div><div>ยังไม่ได้ใส่ค่าของ (Material) ที่บรรทัด ' +
            rows.join(', ') + '</div>' +
            '<div style="font-weight:500;margin-top:4px">' +
            'ยอดรวม = ค่าแรง + ค่าของ ถ้าค่าของเป็น 0 ยอดจะต่ำกว่าที่ควรเป็น ' +
            'งานที่ไม่มีค่าของจริง ๆ (เคาะ ทำความสะอาด) ปล่อยเป็น 0 ได้' +
            '</div></div>';
    }

    /* แก้เรท/ภาษี แล้วยอดทุกบรรทัดเปลี่ยนตาม จึงวาดบรรทัดใหม่ด้วย */
    document.addEventListener('input', function (e) {
        if (!e.target || !e.target.id) return;
        if (e.target.id === 'rate' || e.target.id === 'ltax' || e.target.id === 'mtax') {
            renderLines();
            recalc();
            markDirty();
        }
    });

    /* ======================================================================
       บันทึก / อนุมัติ
       ====================================================================== */
    function collect() {
        return {
            EstimateNo: H.EstimateNo || '',
            OperatorCode: $('op').value,
            GateInNo: $('gin').value.trim(),
            GateInDate: gateInForSave(),
            ContainerPrefix: H.ContainerPrefix || $('con').value.substring(0, 4),
            ContainerNo: H.ContainerNo || $('con').value.substring(4),
            EstimateDate: $('estDate').value,
            RevisionNo: ($('rev').value || '0').trim(),
            IsoSizeType: $('iso').value.trim().toUpperCase(),
            EquipType: M.chipValue(document, 'equip') || 'RG',
            BuiltMMYY: $('built').value.trim(),
            CscReexam: $('csc').value.trim().toUpperCase(),
            MaxGrossWeight: num($('mgw').value),
            BaseCurrency: ($('curr').value || 'THB').toUpperCase(),
            Rate: num($('rate').value),
            LabourTaxPct: num($('ltax').value),
            MaterialTaxPct: num($('mtax').value),
            VesselName: $('vessel').value.trim(),
            VoyageNo: $('voy').value.trim(),
            EstimateNote: $('note').value.trim(),
            Remark: $('remark').value.trim(),
            Category: $('cat').value,
            CategoryCode: $('cat').value,
            Grading: $('grading').value.trim(),
            CscNo: $('cscNo').value.trim(),
            MachineryMaker: $('maker').value.trim(),
            MachineryModel: $('model').value.trim(),
            MaterialCode: $('matCode').value,
            Carrier: $('carrier').value.trim(),
            GateInType: $('ginType').value,
            DppAmount: num($('dpp').value),
            DppCurrency: $('dppCurr').value.trim().toUpperCase(),
            OriginalAmount: num($('origAmt').value),
            OnHireAt: $('onHireAt').value.trim(),
            OnHireDate: $('onHireDate').value,
            OffHireAt: $('offHireAt').value.trim(),
            OffHireDate: $('offHireDate').value,
            LatestEstimateDate: $('lastEstDate').value,
            CompletionDate: $('compDate').value
        };
    }

    /* คนคีย์ไม่ได้แก้วันเข้าลาน -> ส่งค่า datetime เต็มของเดิมไป เวลาจะไม่หาย
       แก้วันแล้ว -> ส่งวันใหม่ตามที่เขาเลือก (เวลาเป็น 00:00 ซึ่งถูกต้องแล้ว
       เพราะเราไม่รู้เวลาจริงของวันที่เขาใส่เข้ามาใหม่) */
    function gateInForSave() {
        var picked = $('ginDate').value;
        if (!picked) return '';
        if (H.GateInRaw && M.d(H.GateInRaw) === picked) return H.GateInRaw;
        return picked;
    }

    function preflight() {
        var miss = [];
        if (!$('op').value) miss.push('สายเรือ');
        if ($('con').value.length !== 11) miss.push('หมายเลขตู้ (ต้องครบ 11 ตัว)');
        if (!$('estDate').value) miss.push('วันที่ประเมิน');
        if (!$('iso').value.trim()) miss.push('ISO Size/Type');
        if (!$('built').value.trim()) miss.push('เดือน/ปีที่ผลิต');
        if (!$('csc').value.trim()) miss.push('CSC / ACEP');
        if (!L.length) miss.push('รายการซ่อมอย่างน้อย 1 รายการ');
        return miss;
    }

    /* ──────────────────────────────────────────────────────────────
       บันทึก 2 แบบ

       draft = true   เก็บงานไว้ก่อนโดยไม่ตรวจว่ากรอกครบ
                      คนสำรวจตู้คีย์เท่าที่เห็นหน้างาน แล้วกลับมาเติมทีหลัง
                      ใบจะเป็นสถานะ DRAFT ซึ่งไม่เข้าคิวส่ง EDI

       draft = false  บันทึกจริง ตรวจครบก่อน ถ้าครบแล้วใบที่เคยเป็นร่าง
                      จะถูกปลดเป็น NEW = พร้อมอนุมัติและส่ง EDI

       ไม่แยกเป็นสองฟังก์ชันเพราะเนื้อในเหมือนกันหมด ต่างแค่ด่านตรวจกับปุ่ม
       ────────────────────────────────────────────────────────────── */
    /* ตรวจกฎจากคู่มือ ONE MNR Tariff แล้ววาดผลลงใต้ตารางรายการซ่อม
       เรียกทุกครั้งที่ยอดเปลี่ยน คนคีย์จึงเห็นปัญหาตั้งแต่ตอนคีย์
       ไม่ใช่ไปเจอตอนกดบันทึกแล้วต้องไล่แก้ย้อนหลังทั้งใบ */
    /* ──────────────────────────────────────────────────────────────
       ไฮไลต์แถวที่ซ้ำกันในตาราง

       แถบสรุปผลตรวจอยู่ท้ายหน้า ซึ่งคนที่กำลังคีย์อยู่ในตารางมองไม่เห็น
       จึงต้องบอกที่ "ตัวแถว" ด้วย — เทสีเหลืองเปลือกไข่ทุกแถวในกลุ่มที่ซ้ำกัน
       (ไม่ใช่เฉพาะแถวหลัง) เพราะคนต้องเห็นทั้งคู่ถึงจะตัดสินใจได้ว่าจะลบตัวไหน

       คืนจำนวนกลุ่มที่ซ้ำ เพื่อให้ผู้เรียกรู้ว่าควรเด้งเตือนไหม
       ────────────────────────────────────────────────────────────── */
    var dupShown = '';

    function markDuplicates() {
        if (!window.MnR || !MnR.rules) return 0;

        var seen = {}, dupIdx = {};
        for (var i = 0; i < L.length; i++) {
            var ln = L[i];
            if (!ln || !ln.CompCode || !ln.LocationCode) continue;
            if (MnR.rules.dupAllowed(ln.CompCode)) continue;
            var k = MnR.rules.dupKey(ln);
            if (seen[k] == null) { seen[k] = i; continue; }
            dupIdx[seen[k]] = 1;
            dupIdx[i] = 1;
        }

        var tb = $('lnTb');
        if (tb) {
            tb.querySelectorAll('tbody tr[data-i]').forEach(function (tr) {
                var i2 = Number(tr.getAttribute('data-i'));
                tr.classList.toggle('dup', !!dupIdx[i2]);
            });
        }

        var keys = Object.keys(dupIdx);
        /* เด้งเตือนเฉพาะตอนชุดที่ซ้ำ "เปลี่ยนไป" ไม่ใช่ทุกครั้งที่พิมพ์
           ไม่งั้นจะเด้งรัวทุกตัวอักษรที่คีย์ จนคนปิดทิ้งแล้วไม่อ่านอีกเลย */
        var sig = keys.join(',');
        if (sig && sig !== dupShown) {
            dupShown = sig;
            var nos = keys.map(function (x) { return Number(x) + 1; })
                          .sort(function (a, b) { return a - b; });
            M.toast('บรรทัด ' + nos.join(' และ ') + ' ซ้ำกัน — แก้ก่อนถึงจะบันทึกได้',
                    'warn', 6000);
        } else if (!sig) {
            dupShown = '';
        }
        return keys.length;
    }

    /* ======================================================================
       เรียงลำดับรายการซ่อมตามกฎของคู่มือ

       ⚠ จุดที่พังง่ายที่สุดของงานนี้คือ "รูปที่ยังไม่ได้อัปโหลด"
         คิวรูป (pending) อ้างบรรทัดด้วย "เลขดัชนีในอาร์เรย์" ไม่ใช่ตัวบรรทัด
         ถ้าย้ายบรรทัดแล้วไม่ย้ายเลขดัชนีตาม รูปจะไปโผล่ผิดแถว
         ซึ่งแย่กว่ารูปหาย เพราะมันดูเหมือนถูกต้องจนกว่าจะมีคนสังเกต

         ส่วนรูปที่อัปโหลดไปแล้วไม่มีปัญหา เพราะชื่อไฟล์เก็บอยู่ในตัวบรรทัดเอง
         (ln.PhotoPath) ย้ายบรรทัดไปไหนชื่อไฟล์ก็ติดไปด้วย
       ====================================================================== */
    function sortLines() {
        if (!window.MnR || !MnR.rules || L.length < 2) return;

        var order = MnR.rules.sortOrder(L);

        /* old index -> new index */
        var map = {};
        order.forEach(function (oldIdx, newIdx) { map[oldIdx] = newIdx; });

        L = order.map(function (i) { return L[i]; });
        pending.forEach(function (s) {
            if (s.kind === 'LINE' && map[s.rowIdx] != null) s.rowIdx = map[s.rowIdx];
        });

        /* กำลังแก้แถวไหนอยู่ ก็ต้องตามไปแถวใหม่ของมัน */
        if (editIdx >= 0 && map[editIdx] != null) editIdx = map[editIdx];

        markDirty();
        renderLines();
        recalc();
    }

    function askSortLines() {
        if (!window.MnR || !MnR.rules) return;
        if (MnR.rules.isSorted(L)) {
            M.toast('เรียงถูกตามกฎอยู่แล้ว', 'ok', 2000);
            return;
        }
        M.confirm({
            icon: 'question',
            title: 'เรียงลำดับรายการซ่อม',
            html: '<div style="text-align:left;line-height:1.8">' +
                    'เรียงตามกฎในคู่มือ:<br>' +
                    '<span style="font-size:13px">' +
                      '• กลุ่มที่ต้องลด 10% ขึ้นก่อน เรียงตามชั่วโมงรวมของกลุ่ม<br>' +
                      '• ในกลุ่ม บรรทัดที่ได้ชั่วโมงเต็มอยู่บนสุด<br>' +
                      '• รายการที่ไม่ลด อยู่ท้าย ตามลำดับเดิมในใบงาน' +
                    '</span>' +
                    '<div style="margin-top:10px;font-size:13px;opacity:.85">' +
                      'เลขบรรทัดจะเปลี่ยน รูปที่แนบไว้ย้ายตามบรรทัดไปด้วย' +
                    '</div>' +
                  '</div>',
            confirmButtonText: 'เรียงเลย'
        }).then(function (ok) {
            if (!ok) return;
            sortLines();
            M.toast('เรียงลำดับแล้ว', 'ok', 2200);
        });
    }

    function runRules() {
        markDuplicates();
        /* ปุ่มเรียงโผล่เฉพาะตอนที่มีอะไรให้เรียงจริง ๆ */
        var sb = $('btnSortLines');
        if (sb && window.MnR && MnR.rules) {
            sb.classList.toggle('mnr-hide', L.length < 2 || MnR.rules.isSorted(L));
        }
        if (!window.MnR || !MnR.rules) return [];
        var found = MnR.rules.check({
            cat: txt('cat'),
            con: txt('con'),
            conPrefix: txt('con').substring(0, 4),
            ginType: txt('ginType'),
            note: txt('note'),
            remark: txt('remark')
        }, L, num($('totVal').textContent.replace(/,/g, '')));

        var box = $('ruleMsg');
        if (box) box.innerHTML = MnR.rules.render(found);
        return found;
    }

    function save(draft) {
        /* ใบร่างไม่ตรวจกฎ — ร่างมีไว้เก็บงานที่ยังคีย์ไม่เสร็จ
           ถ้าบล็อกร่างด้วย คนจะเก็บงานค้างไว้ไม่ได้เลย ซึ่งผิดวัตถุประสงค์ */
        if (!draft) {
            var found = runRules();
            if (MnR.rules && MnR.rules.hasError(found)) {
                var errs = found.filter(function (f) { return f.level === 'error'; });
                M.msg('valMsg', 'err',
                    'บันทึกไม่ได้ — ผิดกฎการคีย์ ' + errs.length + ' จุด',
                    errs.map(function (f) {
                        return (f.line ? 'บรรทัด ' + f.line + ': ' : '') + f.msg;
                    }));
                $('valMsg').scrollIntoView({ behavior: 'smooth', block: 'center' });
                return;
            }
        }

        if (!draft) {
            var miss = preflight();
            if (miss.length) {
                M.msg('valMsg', 'warn',
                    'ยังกรอกไม่ครบ — ต้องมี:', miss.concat(
                        ['ถ้ายังไม่พร้อมกรอกครบ กด "บันทึกร่าง" เพื่อเก็บงานไว้ก่อนได้']));
                $('valMsg').scrollIntoView({ behavior: 'smooth', block: 'center' });
                return;
            }
        }

        var btn = draft ? $('btnDraft') : $('btnSave');
        M.busy(btn, true, draft ? 'กำลังเก็บร่าง' : 'กำลังบันทึก');
        M.api('estimate.save', {
            body: { header: collect(), lines: linesForSave(), draft: !!draft }
        }).then(function (d) {
            H.EstimateNo = d.estimateNo;
            dirty = false;
            $('estNo').value = d.estimateNo;
            /* ป้ายบนหัวหน้าบอกสถานะจริงของใบ ไม่ใช่แค่เลขที่
               ใบร่างต้องแยกออกจากใบจริงให้เห็นชัด ไม่งั้นคนจะนึกว่าส่งได้แล้ว */
            /* บันทึกจริงไปแล้ว = ใบนี้ย้อนกลับไปเป็นร่างไม่ได้อีก ซ่อนปุ่มทันที
               ถึงจะเคลียร์ฟอร์มใน 900ms อยู่แล้ว แต่ช่วงนั้นปุ่มยังกดได้
               และคนที่กดรัวจะยิงซ้ำเข้ามาพอดี */
            paintDraftBtn(draft ? 'DRAFT' : 'NEW');
            $('estNoTag').className = draft ? 'mnr-tag hold' : 'mnr-tag new';
            $('estNoTag').textContent = d.estimateNo +
                (draft ? ' · ร่าง' : (d.queued ? ' · รอส่ง EDI' : ''));

            /* เปลี่ยน URL เป็นใบที่บันทึกแล้ว เพื่อให้กดรีเฟรชหรือแชร์ลิงก์ได้ */
            history.replaceState(null, '', '?no=' + encodeURIComponent(d.estimateNo));

            /* เซิร์ฟเวอร์คำนวณยอดใหม่ — เอาเลขของเซิร์ฟเวอร์มาแสดงแทนของเรา */
            if (d.totals) {
                $('totVal').textContent = M.n2(d.totals.total);
                $('totBrk').textContent = 'ค่าแรง ' + M.n2(d.totals.labour) +
                ' · ค่าของ ' + M.n2(d.totals.material) +
                ' · ' + d.lineCount + ' รายการ';
            }

            var v = d.validation || [];
            if (draft) {
                /* ใบร่างยังไม่ต้องครบ การขึ้นรายการสิ่งที่ขาดจึงเป็นข้อมูลให้รู้
                   ว่าเหลืออะไรต้องกลับมาทำ ไม่ใช่คำเตือนว่าทำผิด */
                M.msg('valMsg', 'info', v.length
                    ? 'เก็บเป็นร่างแล้ว — ยังเหลือ ' + v.length + ' จุดที่ต้องเติมก่อนส่ง EDI:'
                    : 'เก็บเป็นร่างแล้ว — ข้อมูลครบแล้ว กด "บันทึก" เพื่อเปลี่ยนเป็นใบจริง', v);
            } else if (v.length) {
                M.msg('valMsg', 'warn',
                    'บันทึกแล้ว แต่ยังส่ง EDI ไม่ได้ — ต้องแก้ ' + v.length + ' จุด:', v);
            } else {
                /* บันทึกแล้วเข้าคิวให้เลย ไม่ต้องกดอนุมัติอีกที
                   ข้อความต้องบอกสิ่งที่เกิดขึ้นจริง ไม่ใช่สั่งให้ไปกดปุ่มที่ซ่อนไปแล้ว */
                M.msg('valMsg', 'ok', d.queued
                    ? 'บันทึกแล้ว และเข้าคิวส่ง EDI เรียบร้อย — ติดตามสถานะได้ที่หน้า Monitor'
                    : 'บันทึกแล้ว');
            }
            M.toast(draft ? ('เก็บร่าง ' + d.estimateNo + ' แล้ว')
                          : (d.queued ? ('บันทึก ' + d.estimateNo + ' และเข้าคิวส่ง EDI แล้ว')
                                      : ('บันทึกใบ ' + d.estimateNo + ' แล้ว')), 'ok');

            /* ──────────────────────────────────────────────────────────────
               บันทึกเสร็จ → เคลียร์ฟอร์มรอคีย์ใบถัดไป

               คนคีย์ทำทีละตู้ต่อเนื่อง บันทึกเสร็จก็ขึ้นตู้ใหม่ทันที
               การค้างข้อมูลใบเดิมไว้บนจอทำให้เสี่ยงคีย์ทับของเก่าโดยไม่รู้ตัว
               (เคยเกิดกับระบบเดิม — ใบที่สองไปทับใบแรกเพราะลืมกดสร้างใหม่)

               ⚠ ต้องรอรูปอัปโหลดให้เสร็จก่อนเคลียร์ ไม่งั้นคิวรูปที่ยังค้างจะถูก
                 ทิ้งไปพร้อมฟอร์ม รูปที่เดินไปถ่ายมาจะหายโดยไม่มีใครรู้
               ────────────────────────────────────────────────────────────── */
            var no = d.estimateNo;
            Promise.resolve(flushPending()).then(function () {
                startNew(no, draft);
            });
        }).catch(function (e) {
            M.msg('valMsg', 'err', e.message, (e.data && e.data.errors) || null);
            M.toast(e.message, 'err');
        }).then(function () {
            M.busy(btn, false);
        });
    }

    function approve() {
        if (!H.EstimateNo) { M.toast('บันทึกใบก่อนจึงจะอนุมัติได้', 'warn'); return; }
        if (dirty) {
            M.confirm({
                icon: 'warning',
                title: 'ยังมีการแก้ไขที่ไม่ได้บันทึก',
                text: 'ระบบจะอนุมัติจากข้อมูลที่บันทึกไว้ล่าสุด ไม่ใช่ที่เห็นบนจอตอนนี้',
                confirmButtonText: 'อนุมัติจากที่บันทึกไว้',
                cancelButtonText: 'กลับไปบันทึกก่อน'
            }).then(function (ok) { if (ok) doApprove(); });
            return;
        }
        doApprove();
    }

    function doApprove() {

        var btn = $('btnApprove');
        M.busy(btn, true, 'กำลังตรวจ');
        M.api('estimate.approve', { query: { no: H.EstimateNo } }).then(function () {
            $('estNoTag').className = 'mnr-tag queued';
            $('estNoTag').textContent = H.EstimateNo + ' · รอส่ง';
            M.msg('valMsg', 'ok', 'อนุมัติแล้ว ใบนี้เข้าคิวรอส่ง EDI');
            M.toast('อนุมัติเรียบร้อย', 'ok');
        }).catch(function (e) {
            M.msg('valMsg', 'err', e.message, (e.data && e.data.errors) || null);
            $('valMsg').scrollIntoView({ behavior: 'smooth', block: 'center' });
        }).then(function () {
            M.busy(btn, false);
        });
    }

    /* ======================================================================
       โหลดใบเดิมมาแก้
       ====================================================================== */
    function loadEstimate(no) {
        M.api('estimate.get', { query: { no: no } }).then(function (d) {
            var h = d.header;
            H.EstimateNo = (h.EstimateNo || '').trim();
            H.ContainerPrefix = (h.ContainerPrefix || '').trim();
            H.ContainerNo = (h.ContainerNo || '').trim();

            $('con').value = H.ContainerPrefix + H.ContainerNo;
            $('gin').value = (h.GateInNo || '').trim();

            /* สถานะตู้ / ลูกค้า / หมายเหตุ ไม่ได้เก็บไว้ในใบประเมิน
               ดึงสดจาก Containers ทุกครั้งที่เปิดใบ — เป็นข้อมูลปัจจุบันของตู้
               ไม่ใช่ภาพนิ่งตอนคีย์ ถ้าลานแก้หมายเหตุ ใบที่เปิดใหม่ต้องเห็นของใหม่
               ยิงแยกจาก estimate.get เพราะล้มเหลวได้โดยไม่ควรทำให้เปิดใบไม่ได้ */
            setConMeta('', '', '', '', '');
            if (H.ContainerPrefix + H.ContainerNo) {
                M.api('lookup', { query: { container: H.ContainerPrefix + H.ContainerNo } })
                    .then(function (rows) {
                        if (rows && rows.length) {
                            setConMeta(rows[0].ContainerStatus, rows[0].Remark,
                                       rows[0].CustomerName,
                                       rows[0].ContainerSize, rows[0].ContainerType);
                        }
                    })['catch'](function () { /* ไม่มีข้อมูลตู้ก็แค่ไม่โชว์ ไม่ต้องรบกวนคนคีย์ */ });
            }
            H.GateInRaw = h.GateInDate || '';
            $('ginDate').value = M.d(h.GateInDate);
            $('estDate').value = M.d(h.EstimateDate);
            $('rev').value = (h.RevisionNo || '0').trim();
            $('iso').value = (h.IsoSizeType || '').trim();
            $('built').value = (h.BuiltMMYY || '').trim();
            $('csc').value = (h.CscReexam || '').trim();
            $('mgw').value = h.MaxGrossWeight ? M.n2(h.MaxGrossWeight) : '';
            $('curr').value = (h.BaseCurrency || 'THB').trim();
            $('rate').value = M.n2(h.Rate || 0);
            $('ltax').value = (h.LabourTaxPct != null ? h.LabourTaxPct : 7);
            $('mtax').value = (h.MaterialTaxPct != null ? h.MaterialTaxPct : 0);
            $('vessel').value = (h.VesselName || '').trim();
            $('voy').value = (h.VoyageNo || '').trim();
            $('note').value = (h.EstimateNote || '').trim();
            $('remark').value = (h.Remark || '').trim();
            $('cat').value = (h.CategoryCode || 'RG-Box').trim();
            $('grading').value = (h.Grading || '').trim();
            $('cscNo').value = (h.CscNo || '').trim();
            $('maker').value = (h.MachineryMaker || '').trim();
            $('model').value = (h.MachineryModel || '').trim();
            $('matCode').value = (h.MaterialCode || '').trim();
            $('carrier').value = (h.Carrier || '').trim();
            $('ginType').value = (h.GateInType || 'Empty Position').trim();
            $('dpp').value = h.DppAmount ? M.n2(h.DppAmount) : '0';
            $('dppCurr').value = (h.DppCurrency || '').trim();
            $('origAmt').value = h.OriginalAmount ? M.n2(h.OriginalAmount) : '0';
            $('onHireAt').value = (h.OnHireAt || '').trim();
            $('onHireDate').value = M.d(h.OnHireDate);
            $('offHireAt').value = (h.OffHireAt || '').trim();
            $('offHireDate').value = M.d(h.OffHireDate);
            $('lastEstDate').value = M.d(h.LatestEstimateDate);
            $('compDate').value = M.d(h.CompletionDate);
            $('estNo').value = H.EstimateNo;

            /* รูปที่แนบไว้แล้ว — โชว์ว่ามี ไม่ต้องโหลดไฟล์จริงมาแสดง
               เพราะไฟล์อยู่บน share ที่เบราว์เซอร์เข้าไม่ถึงตรง ๆ */
            H.PhotoFront = (h.PhotoFront || '').trim();
            H.PhotoCsc = (h.PhotoCsc || '').trim();
            /* ปุ่มกล้องเป็นปุ่มเดียว สถานะบอกผ่านตัวนับใน paintPhotoHint() */
            paintPhotoHint();

            var eq = document.querySelector('input[name="equip"][value="' +
                ((h.EquipType || 'RG').trim()) + '"]');
            if (eq) eq.checked = true;

            var sel = $('op');
            for (var i = 0; i < sel.options.length; i++) {
                if (sel.options[i].value === (h.OperatorCode || '').trim()) { sel.selectedIndex = i; break; }
            }

            L = (d.lines || []).map(function (x) {
                return {
                    LocationCode: (x.LocationCode || '').trim(),
                    PartName: (x.PartName || '').trim(),
                    CompCode: (x.CompCode || '').trim(),
                    PhotoPath: (x.PhotoPath || '').trim(),
                    DamageCode: (x.DamageCode || '').trim(),
                    RepairCode: (x.RepairCode || '').trim(),
                    DamageType: (x.DamageType || 'DM').trim(),
                    UnitOfMeasure: (x.UnitOfMeasure || 'MMT').trim(),
                    Party: (x.Party || 'O').trim(),
                    RepeatQty: Number(x.RepeatQty || 1),
                    Lenght: Number(x.Lenght || 0),
                    Width: Number(x.Width || 0),
                    Height: Number(x.Height || 0),
                    Manhours: Number(x.Manhours || 0),
                    Material: Number(x.Material || 0),
                    LineNote: (x.LineNote || '').trim()
                };
            });

            var st = (h.EdiStatus || 'NEW').trim().toUpperCase();
            $('estNoTag').className = 'mnr-tag ' + st.toLowerCase();
            $('estNoTag').textContent = H.EstimateNo + ' · ' + M.stName(st);
            paintDraftBtn(st);

            /* ซ่อนแถบเตือน "ส่ง EDI ไปแล้ว" — กินพื้นที่หัวหน้าจอทั้งแถบ
               ทั้งที่ป้ายสถานะข้างเลขใบบอกอยู่แล้วว่า SENT/ACK และฝั่ง API
               ก็กันการบันทึกทับไว้อีกชั้นอยู่แล้ว (api_mnr.ashx:1063)
               ถ้า user กดบันทึกจริงจะได้ข้อความเตือนตอนนั้นอยู่ดี */

            return loadCodesFor(sel.value);
        }).then(function () {
            showHeader();
            renderLines();
            recalc();
            dirty = false;
        }).catch(function (e) {
            M.msg('topMsg', 'err', e.message);
        });
    }

    /* เริ่มใบใหม่หลังบันทึกเสร็จ
       โหลดหน้าใหม่แทนการไล่ล้างค่าทีละช่อง เพราะหน้านี้มีสถานะกระจายหลายที่
       (อาเรย์บรรทัด คิวรูป แถวที่กางอยู่ รหัสที่แคชไว้ ป้ายสถานะ)
       การล้างเองทีละอย่างมีโอกาสหลงเหลือเสมอ และพลาดทีคือข้อมูลปนใบ
       ส่วนการโหลดใหม่ช้ากว่าเสี้ยววินาทีเดียว แลกกับความแน่นอนคุ้มกว่ามาก */
    function startNew(estNo, wasDraft) {
        dirty = false;
        pending = [];
        M.toast((wasDraft ? 'เก็บร่าง ' : 'บันทึก ') + estNo +
                ' แล้ว — เริ่มใบใหม่ได้เลย', 'ok', 3200);
        setTimeout(function () { location.href = 'MnR_Entry.aspx'; }, 900);
    }

    function resetAll() {
        /* ยังไม่มีอะไรค้าง ก็เริ่มใหม่ได้เลย ไม่ต้องถาม */
        if (!isDirty()) { location.href = 'MnR_Entry.aspx'; return; }

        /* ใช้กล่องเดียวกับตอนออกจากหน้า — คำถามเดียวกัน ไม่ควรมีสองหน้าตา
           askLeave เคลียร์ dirty/pending ให้แล้ว beforeunload จึงไม่ถามซ้ำ */
        askLeave(function () { location.href = 'MnR_Entry.aspx'; });
    }

    /* ---- helper ---- */
    function num(v) {
        var x = parseFloat(String(v === null || v === undefined ? '' : v).replace(/,/g, ''));
        return isFinite(x) ? x : 0;
    }
    function r2(v) { return Math.round((Number(v) || 0) * 100) / 100; }

    if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', init);
    } else {
        init();
    }

})();
