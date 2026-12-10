/* ============================================================================
   MnR.js — ตัวช่วยร่วมของทุกหน้าในโฟลเดอร์ Dev/MnR
   เรียก api_mnr.ashx, แจ้งผล, แผ่นเลื่อน, จัดรูปตัวเลข, ชิปเลือกค่า
   ไม่มี dependency ภายนอก — หน้าพวกนี้ต้องเปิดได้บนมือถือที่เน็ตลานตู้ช้า
   ============================================================================ */
(function (w) {
    'use strict';

    var API = 'api_mnr.ashx';

    var M = {};

    /* ======================================================================
       M.loginBox — กล่องเข้าสู่ระบบในหน้าเดิม
       คืน Promise: true = login สำเร็จ, reject = ผู้ใช้ยกเลิก

       ตรวจรหัสผ่านที่ฝั่งเซิร์ฟเวอร์ (op auth.login) ซึ่งตั้งค่า Session
       ชุดเดียวกับ LoginSub.aspx ทุกตัว หน้าอื่นของระบบจึงทำงานต่อได้ปกติ
       ====================================================================== */
    /* ======================================================================
       สิทธิ์ของผู้ใช้ที่ login อยู่ — โหลดครั้งเดียวแล้วแชร์ทุกหน้า
       ใช้ซ่อนเมนูที่เฉพาะคน KRC เท่านั้นที่ควรเห็น

       ⚠ การซ่อนเมนูไม่ใช่การป้องกัน เป็นแค่การไม่รกตา
          การกันจริงอยู่ที่ api_mnr.ashx ซึ่งกรองด้วย SubCode ทุกคำสั่ง
          ต่อให้พิมพ์ URL ตรงเข้าหน้า Config ก็ยังดึงข้อมูลของซับอื่นไม่ได้
       ====================================================================== */
    var mePromise = null;

    M.me = function () {
        if (!mePromise) mePromise = M.api('me');
        return mePromise;
    };

    M.applyScope = function () {
        return M.me().then(function (d) {
            if (!d.isKrc) {
                document.querySelectorAll('[data-krc-only]').forEach(function (el) {
                    el.style.display = 'none';
                });
            }
            return d;
        })['catch'](function () {
            /* อ่านสิทธิ์ไม่ได้ = ซ่อนไว้ก่อน ปลอดภัยกว่าโชว์ทิ้งไว้ */
            document.querySelectorAll('[data-krc-only]').forEach(function (el) {
                el.style.display = 'none';
            });
            return {};
        });
    };
    M.loginBox = function () {
        return new Promise(function (resolve, reject) {
            var old = document.getElementById('mnrLoginWrap');
            if (old) old.parentNode.removeChild(old);

            var wrap = document.createElement('div');
            wrap.id = 'mnrLoginWrap';
            wrap.className = 'mlog-wrap';
            wrap.innerHTML =
                '<div class="mlog-card" role="dialog" aria-modal="true" aria-labelledby="mlogT">' +
                  '<div class="mlog-head">' +
                    '<div class="mlog-logo">M&amp;R</div>' +
                    '<div>' +
                      '<div class="mlog-t" id="mlogT">เข้าสู่ระบบ</div>' +
                      '<div class="mlog-s">เซสชันหมดอายุ — เข้าสู่ระบบเพื่อทำงานต่อ</div>' +
                    '</div>' +
                  '</div>' +
                  '<div class="mlog-body">' +
                    '<label class="mlog-f">' +
                      '<span>ชื่อผู้ใช้ หรือรหัสพนักงาน</span>' +
                      '<input id="mlogU" type="text" autocomplete="username" ' +
                             'autocapitalize="off" spellcheck="false" />' +
                    '</label>' +
                    '<label class="mlog-f">' +
                      '<span>รหัสผ่าน</span>' +
                      '<input id="mlogP" type="password" autocomplete="current-password" />' +
                    '</label>' +
                    '<div class="mlog-err" id="mlogE"></div>' +
                  '</div>' +
                  '<div class="mlog-foot">' +
                    '<button type="button" class="mnr-btn ghost" id="mlogX">ยกเลิก</button>' +
                    '<button type="button" class="mnr-btn primary" id="mlogOk">เข้าสู่ระบบ</button>' +
                  '</div>' +
                '</div>';
            document.body.appendChild(wrap);
            document.body.classList.add('mlog-open');

            var U = document.getElementById('mlogU');
            var P = document.getElementById('mlogP');
            var E = document.getElementById('mlogE');
            var B = document.getElementById('mlogOk');

            function close() {
                document.body.classList.remove('mlog-open');
                if (wrap.parentNode) wrap.parentNode.removeChild(wrap);
            }
            function err(msg) {
                E.textContent = msg || '';
                E.className = 'mlog-err' + (msg ? ' on' : '');
            }

            function submit() {
                var u = U.value.trim(), p = P.value;
                if (!u || !p) { err('กรุณากรอกให้ครบทั้งสองช่อง'); (u ? P : U).focus(); return; }
                err('');
                M.busy(B, true, 'กำลังตรวจสอบ…');
                /* เรียก fetch ตรง ไม่ผ่าน M.api เพราะ M.api จะวนกลับมาเปิด
                   กล่องนี้อีกทีเมื่อเจอ 401 กลายเป็นวนไม่รู้จบ */
                fetch('api_mnr.ashx?op=auth.login', {
                    method: 'POST',
                    headers: { 'Content-Type': 'application/json; charset=utf-8',
                               'Accept': 'application/json' },
                    credentials: 'same-origin',
                    body: JSON.stringify({ user: u, password: p })
                }).then(function (r) {
                    return r.text().then(function (tx) {
                        var j = null;
                        try { j = JSON.parse(tx); } catch (e) { }
                        if (!j) throw new Error('เซิร์ฟเวอร์ตอบกลับผิดรูปแบบ (HTTP ' + r.status + ')');
                        if (!j.success) throw new Error(j.message || 'เข้าสู่ระบบไม่สำเร็จ');
                        return j.data;
                    });
                }).then(function () {
                    M.busy(B, false);
                    close();
                    resolve(true);
                })['catch'](function (e) {
                    M.busy(B, false);
                    err(e.message);
                    P.value = '';
                    P.focus();
                });
            }

            B.addEventListener('click', submit);
            document.getElementById('mlogX').addEventListener('click', function () {
                close();
                reject(new Error('ยกเลิกการเข้าสู่ระบบ'));
            });
            /* Enter ในช่องไหนก็ส่งได้ คนคุ้นกับการกด Enter จากหน้า login เดิม */
            [U, P].forEach(function (el) {
                el.addEventListener('keydown', function (ev) {
                    if (ev.key === 'Enter') { ev.preventDefault(); submit(); }
                });
            });
            setTimeout(function () { U.focus(); }, 50);
        });
    };
    /* ---------------------------------------------------------------
       เรียก API — คืน Promise ของ data ใน { success, message, data }
       ถ้า success = false จะ reject เป็น Error ที่มี .data ติดมาด้วย
       เพื่อให้หน้าเรียกใช้เอารายการ errors ไปโชว์ต่อได้
       --------------------------------------------------------------- */
    /* ======================================================================
       เซสชันหมดอายุ = เด้งกล่อง login ในหน้าเดิม ไม่ส่งออกไป LoginSub.aspx

       เหตุผล: คนคีย์ใบมา 15 รายการแล้วเซสชันหมดอายุ ถ้าเด้งออกไปอีกหน้า
       ของที่คีย์ค้างไว้หายหมด ต้องเริ่มใหม่ทั้งใบ กล่องนี้ต่ออายุเซสชัน
       แล้ว "ยิงคำสั่งเดิมซ้ำให้อัตโนมัติ" ผู้ใช้แทบไม่รู้สึกว่าสะดุด

       ใช้ตัวแปรเดียวคุมไม่ให้เปิดซ้อนกัน — หน้าหนึ่งยิง API พร้อมกันหลายตัว
       ถ้าทุกตัวเด้งกล่องของตัวเองจะได้กล่อง 5 ใบซ้อนกัน ทุกคำสั่งที่ค้าง
       รอกล่องใบเดียวกัน พอ login ผ่านก็เดินต่อพร้อมกันทั้งหมด
       ====================================================================== */
    var loginWait = null;

    function needLogin() {
        if (loginWait) return loginWait;
        loginWait = M.loginBox().then(function (ok) {
            loginWait = null;
            if (!ok) throw new Error('ยังไม่ได้เข้าสู่ระบบ');
            return true;
        }, function (e) {
            loginWait = null;
            throw e;
        });
        return loginWait;
    }

    M.api = function (op, opts, _retried) {
        opts = opts || {};
        var url = API + '?op=' + encodeURIComponent(op);
        if (opts.query) {
            for (var k in opts.query) {
                if (!Object.prototype.hasOwnProperty.call(opts.query, k)) continue;
                var v = opts.query[k];
                if (v === null || v === undefined || v === '') continue;
                url += '&' + encodeURIComponent(k) + '=' + encodeURIComponent(v);
            }
        }
        var init = {
            method: opts.body ? 'POST' : 'GET',
            headers: { 'Accept': 'application/json' },
            credentials: 'same-origin'
        };
        if (opts.body) {
            init.headers['Content-Type'] = 'application/json; charset=utf-8';
            init.body = JSON.stringify(opts.body);
        }
        return fetch(url, init).then(function (r) {
            return r.text().then(function (txt) {
                var j;
                try {
                    j = JSON.parse(txt);
                } catch (e) {
                    /* ได้ HTML กลับมาแทน JSON — เกือบทุกครั้งคือ session หมดอายุแล้วถูกเด้งไปหน้า login */
                    if ((r.status === 401 || /login/i.test(txt)) && !_retried && op !== 'auth.login') {
                        return needLogin().then(function () {
                            return M.api(op, opts, true);
                        });
                    }
                    throw new Error(r.status === 401 || /login/i.test(txt)
                        ? 'เซสชันหมดอายุ กรุณาเข้าสู่ระบบใหม่'
                        : 'เซิร์ฟเวอร์ตอบกลับไม่ใช่ JSON (HTTP ' + r.status + ')');
                }
                /* JSON ที่ตอบ 401 มาตรง ๆ — เช่นเซสชันหลุดแต่ยังตอบเป็น JSON ได้
                   เส้นทางนี้ต้องดักด้วย ไม่งั้นจะเด้งกล่องเฉพาะบางกรณี */
                if (r.status === 401 && !_retried && op !== 'auth.login') {
                    return needLogin().then(function () {
                        return M.api(op, opts, true);
                    });
                }
                if (!j.success) {
                    var err = new Error(j.message || 'ทำรายการไม่สำเร็จ');
                    err.data = j.data;
                    throw err;
                }
                return j.data;
            });
        });
    };

    /* ---------------------------------------------------------------
       แจ้งผลแบบลอย — ไม่ใช้ alert เพราะบนมือถือ alert บังจอและต้องแตะปิด
       --------------------------------------------------------------- */
    M.toast = function (text, kind, ms) {
        var host = document.getElementById('mnrToasts');
        if (!host) {
            host = document.createElement('div');
            host.id = 'mnrToasts';
            host.style.cssText = 'position:fixed;left:12px;right:12px;bottom:92px;z-index:200;' +
                'display:flex;flex-direction:column;gap:8px;pointer-events:none;align-items:center';
            document.body.appendChild(host);
        }
        var el = document.createElement('div');
        el.className = 'mnr-msg ' + (kind || 'info');
        el.style.cssText = 'pointer-events:auto;margin:0;max-width:640px;width:100%;' +
            'box-shadow:var(--shadow-lg);opacity:0;transform:translateY(8px);transition:.18s';
        el.textContent = text;
        host.appendChild(el);
        requestAnimationFrame(function () { el.style.opacity = '1'; el.style.transform = 'none'; });
        setTimeout(function () {
            el.style.opacity = '0';
            setTimeout(function () { if (el.parentNode) el.parentNode.removeChild(el); }, 220);
        }, ms || (kind === 'err' ? 6000 : 3200));
        return el;
    };

    /* กล่องแจ้งผลประจำที่ (ไม่หายเอง) ใช้กับผลการตรวจความถูกต้อง */
    M.msg = function (host, kind, text, items) {
        host = typeof host === 'string' ? document.getElementById(host) : host;
        if (!host) return;
        if (!text && !(items && items.length)) { host.innerHTML = ''; return; }
        var h = '<div class="mnr-msg ' + kind + '"><div><div>' + M.esc(text || '') + '</div>';
        if (items && items.length) {
            h += '<ul>';
            for (var i = 0; i < items.length; i++) h += '<li>' + M.esc(items[i]) + '</li>';
            h += '</ul>';
        }
        h += '</div></div>';
        host.innerHTML = h;
    };

    /* ---------------------------------------------------------------
       กล่องแจ้งเตือนกลางจอ
       ใช้ SweetAlert2 ถ้าโหลดขึ้น (เป็นตัวที่ระบบนี้ใช้อยู่แล้วทั้งโปรเจกต์)
       ถ้าโหลดไม่ขึ้น — เน็ตลานตู้หลุดบ่อยและ SweetAlert มาจาก CDN —
       จะถอยไปใช้กล่องของเราเองที่หน้าตาชุดเดียวกับหน้านี้ ไม่ใช่ alert() เปล่า ๆ
       คืน Promise เสมอ เพื่อให้ผู้เรียกใช้ .then ได้เหมือนกันทั้งสองทาง
       --------------------------------------------------------------- */
    M.alert = function (opts) {
        opts = opts || {};
        var icon = opts.icon || 'info';          /* success | error | warning | info | question */
        var title = opts.title || '';
        var html = opts.html || '';
        var text = opts.text || '';

        if (w.Swal && typeof w.Swal.fire === 'function') {
            return w.Swal.fire({
                icon: icon,
                title: title,
                html: html || undefined,
                text: html ? undefined : text,
                confirmButtonText: opts.confirmButtonText || 'ตกลง',
                confirmButtonColor: '#0f766e',
                /* ตัวอักษรของ SweetAlert เล็กกว่าที่หน้างานต้องการ ขยายให้อ่านกลางแดดได้ */
                customClass: { popup: 'mnr-swal' },
                allowOutsideClick: opts.allowOutsideClick !== false
            });
        }

        return fallbackAlert(icon, title, html || M.esc(text), opts.confirmButtonText || 'ตกลง');
    };

    /* ---------------------------------------------------------------
       กล่องถามยืนยัน — คืน Promise ของ true/false
       ใช้แทน confirm() ของเบราว์เซอร์ ซึ่งหน้าตาไม่เข้ากับหน้าอื่นเลย
       และบนมือถือขึ้นเป็นแถบของระบบที่อ่านยาก
       --------------------------------------------------------------- */
    M.confirm = function (opts) {
        opts = opts || {};
        var icon = opts.icon || 'question';
        var yes = opts.confirmButtonText || 'ตกลง';
        var no = opts.cancelButtonText || 'ยกเลิก';

        if (w.Swal && typeof w.Swal.fire === 'function') {
            return w.Swal.fire({
                icon: icon,
                title: opts.title || 'ยืนยัน',
                html: opts.html || undefined,
                text: opts.html ? undefined : (opts.text || ''),
                showCancelButton: true,
                confirmButtonText: yes,
                cancelButtonText: no,
                confirmButtonColor: opts.danger ? '#b91c1c' : '#0f766e',
                cancelButtonColor: '#64748b',
                reverseButtons: true,
                focusCancel: opts.danger === true,
                customClass: { popup: 'mnr-swal' }
            }).then(function (r) { return !!r.isConfirmed; });
        }

        return fallbackConfirm(icon, opts.title || 'ยืนยัน',
                               opts.html || M.esc(opts.text || ''), yes, no, opts.danger);
    };

    function fallbackConfirm(icon, title, bodyHtml, yes, no, danger) {
        return new Promise(function (resolve) {
            var mark = { success: '✅', error: '⛔', warning: '⚠️', info: 'ℹ️', question: '❓' };
            var el = document.createElement('div');
            el.className = 'mnr-sheet open';
            el.innerHTML =
                '<div class="veil"></div>' +
                '<div class="panel" style="max-width:520px">' +
                  '<div class="content" style="text-align:center">' +
                    '<div style="font-size:52px;line-height:1">' + (mark[icon] || '❓') + '</div>' +
                    '<h3 style="margin:10px 0 6px;font-size:21px">' + M.esc(title) + '</h3>' +
                    '<div style="text-align:left;margin-top:10px">' + bodyHtml + '</div>' +
                  '</div>' +
                  '<footer>' +
                    '<button type="button" class="mnr-btn ghost" data-no>' + M.esc(no) + '</button>' +
                    '<button type="button" class="mnr-btn ' + (danger ? 'danger' : 'primary') +
                      '" data-yes>' + M.esc(yes) + '</button>' +
                  '</footer>' +
                '</div>';
            document.body.appendChild(el);
            document.body.style.overflow = 'hidden';

            function done(v) {
                document.body.style.overflow = '';
                if (el.parentNode) el.parentNode.removeChild(el);
                resolve(v);
            }
            el.querySelector('[data-yes]').addEventListener('click', function () { done(true); });
            el.querySelector('[data-no]').addEventListener('click', function () { done(false); });
            el.querySelector('.veil').addEventListener('click', function () { done(false); });
        });
    }

    /* กล่องสำรอง ใช้ชุดสไตล์ .mnr-sheet เดิม ไม่ต้องโหลดอะไรเพิ่ม */
    function fallbackAlert(icon, title, bodyHtml, btnText) {
        return new Promise(function (resolve) {
            var mark = { success: '✅', error: '⛔', warning: '⚠️', info: 'ℹ️', question: '❓' };
            var kind = { success: 'ok', error: 'err', warning: 'warn', info: 'info', question: 'info' };
            var el = document.createElement('div');
            el.className = 'mnr-sheet open';
            el.innerHTML =
                '<div class="veil"></div>' +
                '<div class="panel" style="max-width:520px">' +
                  '<div class="content" style="text-align:center">' +
                    '<div style="font-size:52px;line-height:1">' + (mark[icon] || 'ℹ️') + '</div>' +
                    (title ? '<h3 style="margin:10px 0 6px;font-size:21px">' + M.esc(title) + '</h3>' : '') +
                    '<div class="mnr-msg ' + (kind[icon] || 'info') +
                      '" style="text-align:left;margin-top:12px">' + bodyHtml + '</div>' +
                  '</div>' +
                  '<footer><button type="button" class="mnr-btn primary">' + M.esc(btnText) + '</button></footer>' +
                '</div>';
            document.body.appendChild(el);
            document.body.style.overflow = 'hidden';

            function close() {
                document.body.style.overflow = '';
                if (el.parentNode) el.parentNode.removeChild(el);
                resolve({ isConfirmed: true });
            }
            el.querySelector('footer button').addEventListener('click', close);
            el.querySelector('.veil').addEventListener('click', close);
            el.querySelector('footer button').focus();
        });
    }
    /* ---------------------------------------------------------------
       แผ่นเลื่อนขึ้นจากล่าง
       --------------------------------------------------------------- */
    M.openSheet = function (id) {
        var el = document.getElementById(id);
        if (!el) return;
        el.classList.add('open');
        /* ล็อกไม่ให้หน้าหลังเลื่อนตามตอนปัดในแผ่น */
        document.body.style.overflow = 'hidden';
        var first = el.querySelector('.content input, .content select, .content textarea, .content button');
        /* โฟกัสช่องแรกให้เฉพาะจอใหญ่ — บนมือถือการโฟกัสจะเปิดคีย์บอร์ดมาบังทันที */
        if (first && w.matchMedia('(min-width: 760px)').matches) first.focus();
    };

    M.closeSheet = function (id) {
        var el = document.getElementById(id);
        if (!el) return;
        el.classList.remove('open');
        document.body.style.overflow = '';
    };

    /* ปิดแผ่นเมื่อแตะพื้นหลังหรือกด Esc */
    document.addEventListener('click', function (e) {
        var veil = e.target.closest ? e.target.closest('.mnr-sheet > .veil') : null;
        if (veil) M.closeSheet(veil.parentNode.id);
        var x = e.target.closest ? e.target.closest('[data-sheet-close]') : null;
        if (x) M.closeSheet(x.getAttribute('data-sheet-close'));
    });
    document.addEventListener('keydown', function (e) {
        if (e.key !== 'Escape') return;
        var open = document.querySelector('.mnr-sheet.open');
        if (open) M.closeSheet(open.id);
    });

    /* ---------------------------------------------------------------
       จัดรูป
       --------------------------------------------------------------- */
    M.n2 = function (v) {
        var x = Number(v || 0);
        if (!isFinite(x)) x = 0;
        return x.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
    };

    M.n0 = function (v) {
        var x = Number(v || 0);
        if (!isFinite(x)) x = 0;
        return x.toLocaleString('en-US', { maximumFractionDigits: 0 });
    };

    M.esc = function (s) {
        return String(s === null || s === undefined ? '' : s)
            .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
    };

    /* วันที่จาก API มาเป็น 'yyyy-MM-dd HH:mm:ss' — ตัดให้สั้นตามที่ต้องใช้ */
    M.dt = function (s) { return s ? String(s).substring(0, 16).replace('T', ' ') : ''; };
    M.d = function (s) { return s ? String(s).substring(0, 10) : ''; };
    M.ymd = function (dateObj) {
        var d = dateObj || new Date();
        return d.getFullYear() + '-' +
            String(d.getMonth() + 1).padStart(2, '0') + '-' +
            String(d.getDate()).padStart(2, '0');
    };

    /* ชื่อสถานะภาษาไทย — แยกออกมาเพื่อให้หน้าอื่นเรียกใช้ได้โดยไม่ต้องได้ HTML ไปด้วย */
    var ST_TH = {
        DRAFT: 'ร่าง',
        NEW: 'ยังไม่ส่ง', QUEUED: 'รอส่ง', SENT: 'ส่งแล้ว', ACK: 'ตอบรับแล้ว',
        REJECT: 'ถูกตีกลับ', HOLD: 'พักไว้'
    };

    M.stName = function (status) {
        var s = String(status || 'NEW').toUpperCase();
        return ST_TH[s] || s;
    };

    M.tag = function (status) {
        var s = String(status || 'NEW').toUpperCase();
        return '<span class="mnr-tag ' + s.toLowerCase() + '">' + M.stName(s) + '</span>';
    };

    /* ---------------------------------------------------------------
       ชิปเลือกค่า
       items: [{ Code, NameTh, NameEn }]  → radio ชื่อเดียวกันทั้งกลุ่ม
       grid = true จัดเป็นกริด (ใช้กับตำแหน่งความเสียหาย)
       --------------------------------------------------------------- */
    M.chips = function (name, items, selected, opts) {
        opts = opts || {};
        var h = '<div class="mnr-chips' + (opts.grid ? ' grid' : (opts.scroll ? ' scroll' : '')) + '">';
        for (var i = 0; i < items.length; i++) {
            var it = items[i];
            var code = it.Code || it.code || '';
            var th = it.NameTh || it.nameTh || '';
            var en = it.NameEn || it.nameEn || '';
            var on = String(selected || '').toUpperCase() === String(code).toUpperCase();
            h += '<label class="mnr-chip" title="' + M.esc(en) + '">' +
                '<input type="radio" name="' + M.esc(name) + '" value="' + M.esc(code) + '"' +
                (on ? ' checked' : '') + '>' +
                '<span class="code">' + M.esc(code) + '</span>' +
                (th ? '<span class="name">' + M.esc(th) + '</span>' : '') +
                '</label>';
        }
        return h + '</div>';
    };

    M.chipValue = function (scope, name) {
        var el = (scope || document).querySelector('input[name="' + name + '"]:checked');
        return el ? el.value : '';
    };

    /* ---------------------------------------------------------------
       โหลดรหัส CEDEX ครั้งเดียวแล้วเก็บไว้ — ใช้ซ้ำทุกบรรทัดที่คีย์
       เก็บใน sessionStorage ด้วย เพื่อไม่ต้องยิง API ใหม่ทุกครั้งที่เปิดหน้า
       --------------------------------------------------------------- */
    var _codes = null;

    M.codes = function (operatorCode) {
        if (_codes) return Promise.resolve(_codes);
        /* ⚠ เลข v ท้ายคีย์ต้องบวกขึ้นทุกครั้งที่ "โครงสร้าง" ของข้อมูลรหัสเปลี่ยน
           เคยพลาดมาแล้ว: เพิ่มช่อง PartName เข้าไปในฝั่งเซิร์ฟเวอร์ แต่เบราว์เซอร์
           ยังหยิบของเก่าใน sessionStorage ที่ไม่มีช่องนั้นมาใช้ ตัวเลือก Part
           จึงว่างเปล่าโดยไม่มี error ให้เห็น ต้องปิดเบราว์เซอร์ถึงจะหาย
           ซึ่งไม่มีทางที่ผู้ใช้จะเดาได้ */
        var key = 'mnr.codes.v4.' + (operatorCode || '');
        try {
            /* ล้างของเก่าทุกรุ่นทิ้ง ไม่ให้ค้างกินที่ไปเรื่อย ๆ */
            for (var i = sessionStorage.length - 1; i >= 0; i--) {
                var k = sessionStorage.key(i);
                if (k && k.indexOf('mnr.codes.') === 0 && k !== key) sessionStorage.removeItem(k);
            }
            var raw = sessionStorage.getItem(key);
            if (raw) {
                var cached = JSON.parse(raw);
                /* เช็คว่าของที่เก็บไว้หน้าตาถูกต้องจริง ไม่ใช่แค่ว่ามีอยู่
                   ชิ้นส่วนต้องมีทั้งรหัสและ Part ไม่งั้นถือว่าใช้ไม่ได้ ไปเอาใหม่ */
                var ok = cached && cached.CMP && cached.CMP.length &&
                         cached.CMP[0].PartName !== undefined &&
                         /* ACC = ช่อง Account ซึ่งเพิ่มเข้ามาทีหลัง ของเก่าไม่มีชุดนี้ */
                         cached.ACC && cached.ACC.length;
                if (ok) { _codes = cached; return Promise.resolve(_codes); }
                sessionStorage.removeItem(key);
            }
        } catch (e) { /* โหมดส่วนตัวของเบราว์เซอร์อ่าน storage ไม่ได้ — ข้ามไปยิง API */ }

        return M.api('codes', { query: { op_code: operatorCode } }).then(function (d) {
            _codes = d;
            try { sessionStorage.setItem(key, JSON.stringify(d)); } catch (e) { }
            return d;
        });
    };

    M.codeName = function (kind, code) {
        if (!_codes || !_codes[kind] || !code) return '';
        var list = _codes[kind];
        for (var i = 0; i < list.length; i++) {
            if (String(list[i].Code).toUpperCase() === String(code).toUpperCase()) {
                return list[i].NameTh || list[i].NameEn || '';
            }
        }
        return '';
    };

    /* ---------------------------------------------------------------
       ตัวเลขตู้ — คำนวณเช็คดิจิตตาม ISO 6346
       ใช้เตือนตอนคีย์ว่าเลขตู้น่าจะพิมพ์ผิด ก่อนจะคีย์ไปทั้งใบแล้วเสียเวลา
       --------------------------------------------------------------- */
    M.checkDigit = function (full) {
        var s = String(full || '').toUpperCase().replace(/[^A-Z0-9]/g, '');
        if (s.length < 10) return -1;
        /* A=10 ข้ามตัวที่หารด้วย 11 ลงตัว (11, 22, 33) ตามมาตรฐาน */
        var map = {}, v = 10;
        for (var c = 0; c < 26; c++) {
            if (v % 11 === 0) v++;
            map[String.fromCharCode(65 + c)] = v++;
        }
        var sum = 0;
        for (var i = 0; i < 10; i++) {
            var ch = s.charAt(i);
            var n = /[0-9]/.test(ch) ? Number(ch) : map[ch];
            if (n === undefined) return -1;
            sum += n * Math.pow(2, i);
        }
        var cd = sum % 11;
        return cd === 10 ? 0 : cd;
    };

    M.conValid = function (full) {
        var s = String(full || '').toUpperCase().replace(/[^A-Z0-9]/g, '');
        if (!/^[A-Z]{4}[0-9]{7}$/.test(s)) return false;
        return M.checkDigit(s) === Number(s.charAt(10));
    };

    /* ---------------------------------------------------------------
       ดาวน์โหลดข้อความเป็นไฟล์ (ใช้โหลดไฟล์ EDI ที่ประกอบไว้)
       --------------------------------------------------------------- */
    M.download = function (fileName, text) {
        var blob = new Blob([text], { type: 'text/plain;charset=us-ascii' });
        var url = URL.createObjectURL(blob);
        var a = document.createElement('a');
        a.href = url;
        a.download = fileName || 'edi.txt';
        document.body.appendChild(a);
        a.click();
        document.body.removeChild(a);
        setTimeout(function () { URL.revokeObjectURL(url); }, 1500);
    };

    M.copy = function (text) {
        if (navigator.clipboard && w.isSecureContext) {
            return navigator.clipboard.writeText(text)
                .then(function () { M.toast('คัดลอกแล้ว', 'ok', 1600); });
        }
        /* เว็บที่ยังเป็น http — clipboard API ใช้ไม่ได้ ต้องใช้วิธีเดิม */
        var ta = document.createElement('textarea');
        ta.value = text;
        ta.style.cssText = 'position:fixed;top:-2000px';
        document.body.appendChild(ta);
        ta.select();
        try { document.execCommand('copy'); M.toast('คัดลอกแล้ว', 'ok', 1600); }
        catch (e) { M.toast('คัดลอกไม่สำเร็จ', 'err'); }
        document.body.removeChild(ta);
        return Promise.resolve();
    };

    /* ปุ่มที่กำลังทำงาน — กันกดซ้ำและบอกผู้ใช้ว่าระบบรับคำสั่งแล้ว */
    M.busy = function (btn, on, label) {
        if (!btn) return;
        if (on) {
            btn.dataset.html = btn.innerHTML;
            btn.disabled = true;
            btn.innerHTML = '<span class="mnr-spin"></span>' + (label ? ' ' + M.esc(label) : '');
        } else {
            btn.disabled = false;
            if (btn.dataset.html) btn.innerHTML = btn.dataset.html;
        }
    };

    /* ไม้บรรทัดนับตำแหน่งตัวอักษร เหนือเนื้อไฟล์ EDI */
    M.ruler = function (len) {
        var tens = '', ones = '';
        for (var i = 1; i <= len; i++) {
            ones += (i % 10);
            tens += (i % 10 === 0) ? String(Math.floor(i / 10) % 10) : ' ';
        }
        return tens + '\n' + ones;
    };

    /* ---------------------------------------------------------------
       แถบแท็บล่างจอสำหรับมือถือ
       สร้างจาก JS ที่เดียว ไม่ไปแปะไว้ในมาร์กอัปของทั้ง 5 หน้า
       เพราะ 1) แก้ครั้งเดียวได้ทุกหน้า เมนูไม่มีทางไม่ตรงกัน
             2) ตัว auto-format ของ IDE แตะไม่ถึง
       แท็บที่เลือกอยู่ดูจากชื่อไฟล์ใน URL ไม่ต้องให้แต่ละหน้าบอก
       --------------------------------------------------------------- */
    var TABS = [
        { file: 'mnr_entry.aspx',   href: 'MnR_Entry.aspx',   ico: '✏️', lbl: 'คีย์ EOR' },
        { file: 'mnr_list.aspx',    href: 'MnR_List.aspx',    ico: '📋', lbl: 'รายการ' },
        { file: 'mnr_monitor.aspx', href: 'MnR_Monitor.aspx', ico: '📊', lbl: 'Monitor' },
        { file: 'mnr_editest.aspx', href: 'MnR_EdiTest.aspx', ico: '🧪', lbl: 'ทดสอบ' },
        { file: 'mnr_config.aspx',  href: 'MnR_Config.aspx',  ico: '⚙️', lbl: 'ตั้งค่า' }
    ];

    function buildTabBar() {
        if (document.querySelector('.mnr-tabbar')) return;

        var here = location.pathname.toLowerCase();
        here = here.substring(here.lastIndexOf('/') + 1);

        var nav = document.createElement('nav');
        nav.className = 'mnr-tabbar';
        nav.setAttribute('aria-label', 'เมนูหลัก');

        var h = '';
        for (var i = 0; i < TABS.length; i++) {
            var t = TABS[i];
            var on = (here === t.file);
            h += '<a href="' + t.href + '"' + (on ? ' aria-current="page"' : '') + '>' +
                   '<span class="ico" aria-hidden="true">' + t.ico + '</span>' +
                   '<span class="lbl">' + M.esc(t.lbl) + '</span>' +
                 '</a>';
        }
        nav.innerHTML = h;
        document.body.appendChild(nav);

        /* บอก CSS ว่าหน้านี้มีแถบอะไรอยู่ล่างบ้าง จะได้เว้นที่ท้ายหน้าได้ถูก */
        document.body.classList.add('mnr-has-tabbar');
        if (document.querySelector('.mnr-foot')) document.body.classList.add('mnr-has-foot');
    }


    /* ===============================================================
       M.cam — กล้องในหน้าเว็บ (getUserMedia) แบบเดียวกับหน้า TakePhotoSub

       ทำไมต้องมีกล้องของตัวเอง ทั้งที่ <input type="file" capture> ก็เรียก
       แอปกล้องของเครื่องได้ : เพราะแอปกล้องถ่ายได้ทีละใบ ต้องออกจากเว็บไป
       กลับมาใหม่ทุกครั้ง และไม่เห็นว่าถ่ายอะไรไปแล้วบ้าง คนตรวจตู้ถ่ายติดกัน
       หลายใบต่อตู้ การเด้งออก-เข้าทุกใบจึงกินเวลาจริงมาก
       กล้องในหน้าเว็บถ่ายรัว ๆ เห็นรูปที่ถ่ายไปแล้วในแถบล่าง ลบทิ้งได้ทันที

       ข้อจำกัด : getUserMedia ใช้ได้เฉพาะ https หรือ localhost
       เปิดผ่าน http ธรรมดา / ไม่ได้รับสิทธิ์ / เครื่องไม่มีกล้อง
       จะถอยไปใช้แอปกล้องของระบบให้เอง (onFail) ยังถ่ายได้เหมือนเดิม
       =============================================================== */
    M.cam = (function () {
        var layer = null, video = null, stripEl = null, okBtn = null, shotBtn = null,
            msgEl = null, flashEl = null, titleEl = null, shownEl = null,
            cntEl = null, delBtn = null;
        var viewAt = -1;   /* -1 = กำลังดูภาพสด, >=0 = กำลังดูรูปที่ถ่ายไว้ใบนั้น */
        var stream = null, shots = [], cfg = null, prevOverflow = '', isOpen = false;
        var facing = 'environment';

        /* ด้านละ 1200px — ใหญ่พอให้เห็นรอยร้าวชัด และเล็กพอให้ย่อเหลือ 400
           ตอนอัปโหลดได้โดยไม่ช้า (ขั้นตอนย่อจริงอยู่ที่ shrink() ของหน้าคีย์) */
        var CAP_SIDE = 1200;

        function supported() {
            try {
                if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) return false;
                var cv = document.createElement('canvas');
                return !!(cv.getContext && cv.getContext('2d'));
            } catch (e) { return false; }
        }

        /* ──────────────────────────────────────────────────────────────
           หน้าตา : การ์ดลอยกลางจอแบบหน้า GateOut_Register
             แถบหัวเขียว     ชื่องาน + ตัวนับ
             จอใหญ่จัตุรัส    ภาพสดจากกล้อง หรือรูปที่เลือกจากช่องด้านล่าง
             แถวช่องเก็บรูป   แตะเพื่อดูรูปนั้นในจอใหญ่ ช่องที่เลือกมีขอบเรืองแสง
             แถบล่าง         ปิด · ชัตเตอร์กลม · ลบ

           ต่างจากกล้องเต็มจอพื้นดำตรงที่เห็น "ของที่ถ่ายไปแล้ว" พร้อมกับภาพสด
           ตลอดเวลา จึงรู้ได้ทันทีว่าขาดรูปไหน โดยไม่ต้องปิดกล้องออกไปดู
           ────────────────────────────────────────────────────────────── */
        function build() {
            if (layer) return;
            layer = document.createElement('div');
            layer.className = 'mnr-cam';
            layer.innerHTML =
                '<div class="card">' +
                  '<div class="hd">' +
                    '<span class="ttl" id="mcTitle"></span>' +
                    '<span class="sp"></span>' +
                    '<span class="pill" id="mcCnt">0</span>' +
                    '<button type="button" class="cbtn" id="mcFlip" title="สลับกล้องหน้า-หลัง">⟲</button>' +
                  '</div>' +
                  '<div class="stage">' +
                    '<video id="mcVideo" playsinline webkit-playsinline muted autoplay></video>' +
                    '<img id="mcShown" alt="" />' +
                    '<div class="flash" id="mcFlash"></div>' +
                    '<div class="msg" id="mcMsg"></div>' +
                    '<button type="button" class="back" id="mcLive">↩ กลับไปถ่ายต่อ</button>' +
                  '</div>' +
                  '<div class="strip" id="mcStrip"></div>' +
                '</div>' +
                '<div class="bar">' +
                  '<button type="button" class="side" id="mcCancel">← ปิด</button>' +
                  /* ไอคอนแบบลายเส้น ไม่ใช่แบบทึบ
                     ของเดิมตัวกล้องทึบขาวและเลนส์ก็ขาว เลนส์จึงกลืนหายไปกับตัวกล้อง
                     เหลือเป็นก้อนขาว ๆ ที่คนมองว่าเป็นกระเป๋าหรือไอคอนคลังภาพ
                     ลายเส้นทำให้เห็นวงเลนส์ชัด อ่านออกว่าเป็นกล้องทันที */
                  '<button type="button" class="shutter" id="mcShot" title="ถ่ายรูป">' +
                    '<svg viewBox="0 0 24 24" width="30" height="30" aria-hidden="true" ' +
                         'fill="none" stroke="currentColor" stroke-width="1.9" ' +
                         'stroke-linecap="round" stroke-linejoin="round">' +
                      '<path d="M3 8.6A2.5 2.5 0 0 1 5.5 6.1h1.3a1 1 0 0 0 .84-.46l.9-1.38a1 1 0 0 1 .84-.46h5.24a1 1 0 0 1 .84.46l.9 1.38a1 1 0 0 0 .84.46h1.3A2.5 2.5 0 0 1 21 8.6v8A2.5 2.5 0 0 1 18.5 19.1h-13A2.5 2.5 0 0 1 3 16.6z"/>' +
                      '<circle cx="12" cy="12.4" r="3.5"/>' +
                    '</svg>' +
                  '</button>' +
                  '<button type="button" class="side del" id="mcDel">🗑 ลบ</button>' +
                  '<button type="button" class="side go" id="mcOk" disabled>ตกลง</button>' +
                '</div>';
            document.body.appendChild(layer);

            video = layer.querySelector('#mcVideo');
            stripEl = layer.querySelector('#mcStrip');
            okBtn = layer.querySelector('#mcOk');
            shotBtn = layer.querySelector('#mcShot');
            msgEl = layer.querySelector('#mcMsg');
            flashEl = layer.querySelector('#mcFlash');
            titleEl = layer.querySelector('#mcTitle');
            shownEl = layer.querySelector('#mcShown');
            cntEl = layer.querySelector('#mcCnt');
            delBtn = layer.querySelector('#mcDel');

            /* iOS เล่น video inline ได้ต่อเมื่อ muted จริง ๆ
               ใส่แค่ attribute ไม่พอในบางรุ่น ต้องเซ็ต property ด้วย */
            video.muted = true;
            try { video.setAttribute('playsinline', ''); } catch (e) { }

            shotBtn.addEventListener('click', function () {
                /* กดชัตเตอร์ขณะกำลังดูรูปเก่า = กลับไปถ่ายต่อ ไม่ใช่ถ่ายทับ */
                if (viewAt >= 0) { showLive(); return; }
                snap();
            });
            okBtn.addEventListener('click', function () { shut(shots.slice(0)); });
            delBtn.addEventListener('click', function () {
                var s = (viewAt >= 0) ? shots[viewAt] : shots[shots.length - 1];
                if (!s) return;
                dropShot(s);
                showLive();
            });
            layer.querySelector('#mcCancel').addEventListener('click', cancel);
            layer.querySelector('#mcFlip').addEventListener('click', flip);
            layer.querySelector('#mcLive').addEventListener('click', showLive);

            document.addEventListener('keydown', function (e) {
                if (!isOpen) return;
                var k = e.which || e.keyCode;
                if (k === 27) cancel();
                else if (k === 32 || k === 13) {
                    if (e.preventDefault) e.preventDefault();
                    if (viewAt >= 0) showLive(); else snap();
                }
            });
        }

        /* กลับไปแสดงภาพสดจากกล้อง */
        function showLive() {
            viewAt = -1;
            if (layer) layer.classList.remove('viewing');
            if (shownEl) shownEl.src = '';
            renderStrip();
        }

        /* เอารูปที่ถ่ายไว้ขึ้นจอใหญ่ — พรีวิวแบบไม่ต้องออกจากกล้อง */
        function showShotAt(i) {
            if (!shots[i]) return;
            viewAt = i;
            shownEl.src = shots[i].url;
            layer.classList.add('viewing');
            renderStrip();
        }
        function setMsg(t) {
            if (!msgEl) return;
            msgEl.innerHTML = t || '';
            msgEl.style.display = t ? 'block' : 'none';
        }

        function syncBtns() {
            var n = shots.length;
            var room = (cfg && cfg.max) ? cfg.max : Infinity;

            if (cntEl) cntEl.textContent = (room === Infinity) ? String(n) : (n + '/' + room);
            if (okBtn) {
                okBtn.disabled = (n === 0);
                okBtn.textContent = n ? ('ตกลง · ' + n) : 'ตกลง';
            }
            if (delBtn) delBtn.disabled = (n === 0);
            /* ครบเพดานแล้วปิดชัตเตอร์ เว้นแต่กำลังดูรูปเก่าอยู่
               (ตอนนั้นปุ่มทำหน้าที่ "กลับไปถ่ายต่อ" ซึ่งต้องกดได้เสมอ) */
            if (shotBtn) shotBtn.disabled = (viewAt < 0 && n >= room);

            if (n >= room && viewAt < 0) setMsg('ครบ ' + room + ' รูปแล้ว — กด "ตกลง" เพื่อใช้รูปเหล่านี้');
            else if (msgEl && /ครบ /.test(msgEl.textContent || '')) setMsg('');
        }

        function dropShot(s) {
            var i = shots.indexOf(s);
            if (i < 0) return;
            try { URL.revokeObjectURL(s.url); } catch (e) { }
            shots.splice(i, 1);
            if (viewAt >= shots.length) viewAt = -1;
            renderStrip();
        }

        /* แถวช่องเก็บรูป
           วาดช่องว่างไว้ล่วงหน้าตามจำนวนที่รับได้ (เหมือนหน้า GateOut_Register)
           คนจึงเห็นตั้งแต่แรกว่าต้องถ่ายกี่รูป ไม่ใช่เดาเอง
           ไม่จำกัดจำนวนก็วาดช่องว่างต่อท้ายไว้หนึ่งช่องพอเป็นสัญญาณว่ายังถ่ายได้อีก */
        function renderStrip() {
            if (!stripEl) return;
            var room = (cfg && cfg.max) ? cfg.max : (shots.length + 1);
            var slots = Math.max(room, shots.length);
            stripEl.innerHTML = '';

            for (var i = 0; i < slots; i++) {
                var s = shots[i];
                var d = document.createElement('div');
                d.className = 'th' + (s ? ' full' : ' empty') + (viewAt === i ? ' sel' : '');

                if (s) {
                    var im = document.createElement('img');
                    im.src = s.url;
                    im.alt = 'รูปที่ ' + (i + 1);
                    d.appendChild(im);

                    var no = document.createElement('span');
                    no.className = 'no';
                    no.textContent = (i + 1);
                    d.appendChild(no);

                    var x = document.createElement('button');
                    x.type = 'button';
                    x.className = 'x';
                    x.textContent = '✕';
                    x.title = 'ลบรูปที่ ' + (i + 1);
                    /* ใช้ indexOf ตอนแตะ ไม่ใช่ i ที่ปิดไว้ตอนวาด เพราะลำดับขยับเมื่อลบ */
                    x.addEventListener('click', (function (shot) {
                        return function (ev) {
                            if (ev.stopPropagation) ev.stopPropagation();
                            dropShot(shot);
                        };
                    })(s));
                    d.appendChild(x);

                    d.addEventListener('click', (function (shot) {
                        return function () { showShotAt(shots.indexOf(shot)); };
                    })(s));
                } else {
                    var ph = document.createElement('span');
                    ph.className = 'ph';
                    ph.textContent = 'ไม่มีรูปภาพ';
                    d.appendChild(ph);
                    d.addEventListener('click', showLive);
                }

                stripEl.appendChild(d);
            }
            try { stripEl.scrollLeft = stripEl.scrollWidth; } catch (e) { }
            syncBtns();
        }
        function snap() {
            if (!isOpen || !stream || !video || !video.videoWidth) return;
            var room = (cfg && cfg.max) ? cfg.max : Infinity;
            if (shots.length >= room) return;

            var w = video.videoWidth, h = video.videoHeight;
            var cv = document.createElement('canvas');
            cv.width = CAP_SIDE;
            cv.height = CAP_SIDE;
            try {
                var ctx = cv.getContext('2d');
                ctx.imageSmoothingEnabled = true;
                if ('imageSmoothingQuality' in ctx) ctx.imageSmoothingQuality = 'high';
                /* ครอบตัดกึ่งกลางให้เป็นจัตุรัส — ปลายทางเก็บ 400x400 อยู่แล้ว
                   ครอบตั้งแต่ตอนถ่ายทำให้สิ่งที่เห็นในจอตรงกับสิ่งที่ได้ */
                var side = Math.min(w, h);
                ctx.drawImage(video, (w - side) / 2, (h - side) / 2, side, side, 0, 0, CAP_SIDE, CAP_SIDE);
            } catch (e) { return; }

            if (flashEl) {
                flashEl.classList.remove('go');
                void flashEl.offsetWidth;   /* บังคับให้เบราว์เซอร์รีสตาร์ท animation */
                flashEl.classList.add('go');
            }
            try { if (navigator.vibrate) navigator.vibrate(18); } catch (e) { }

            toFile(cv, function (f) {
                if (!f || !isOpen) return;
                shots.push({ file: f, url: URL.createObjectURL(f) });
                viewAt = -1;
                renderStrip();
            });
        }

        function toFile(cv, cb) {
            var name = 'cam_' + Date.now() + '.jpg';
            if (cv.toBlob) {
                cv.toBlob(function (b) {
                    if (!b) { cb(null); return; }
                    var f;
                    try { f = new File([b], name, { type: 'image/jpeg' }); }
                    catch (e) { f = b; f.name = name; }   /* Safari เก่าไม่มี File constructor */
                    cb(f);
                }, 'image/jpeg', 0.92);
                return;
            }
            /* เบราว์เซอร์เก่าที่ไม่มี toBlob — ถอยไปใช้ dataURL แล้วแปลงเอง */
            try {
                var du = cv.toDataURL('image/jpeg', 0.92);
                var bin = atob(du.split(',')[1]);
                var arr = new Uint8Array(bin.length);
                for (var i = 0; i < bin.length; i++) arr[i] = bin.charCodeAt(i);
                var bl = new Blob([arr], { type: 'image/jpeg' });
                bl.name = name;
                cb(bl);
            } catch (e) { cb(null); }
        }

        /* ──────────────────────────────────────────────────────────────
           เลือกกล้องให้ได้ "ตัวหลัง" จริง ๆ

           facingMode อย่างเดียวเชื่อไม่ได้ : Android หลายรุ่นและ Chrome บน
           เดสก์ท็อปไม่สนใจ { ideal: 'environment' } เลย พอ { exact: ... }
           โยน OverconstrainedError ก็ตกไปใช้ { video: true } ซึ่งคืนกล้องตัวแรก
           ของเครื่อง = กล้องหน้า นี่คือสาเหตุที่กดแล้วเห็นหน้าตัวเอง

           จึงถาม enumerateDevices ว่ามีกล้องอะไรบ้าง แล้วเลือกด้วย deviceId
           ซึ่งเป็นคำสั่งที่ไม่มีใครเมิน — แม่นกว่า facingMode มาก
           (ชื่อกล้องจะว่างจนกว่าจะเคยได้สิทธิ์ครั้งหนึ่ง จึงขอสิทธิ์ก่อนแล้วค่อยถาม)
           ────────────────────────────────────────────────────────────── */
        var camIds = null;     /* [{id, label, back}] เรียงแล้ว */
        var camLabelled = false;   /* รายชื่อที่ได้มามีชื่อกล้องจริงหรือยัง */

        function listCams() {
            if (camIds) return Promise.resolve(camIds);
            if (!navigator.mediaDevices.enumerateDevices) return Promise.resolve([]);
            return navigator.mediaDevices.enumerateDevices().then(function (ds) {
                var vs = ds.filter(function (d) { return d.kind === 'videoinput'; });
                /* ก่อนผู้ใช้กดอนุญาต เบราว์เซอร์คืนชื่อกล้องเป็นค่าว่างทั้งหมด
                   (กันเว็บแอบรู้ว่าเครื่องนี้มีกล้องรุ่นอะไร) ต้องรู้ให้ได้ว่า
                   ตอนนี้เรามีชื่อให้ดูหรือเปล่า ไม่งั้นจะเดาผิดโดยไม่รู้ตัว */
                camLabelled = vs.length > 0 && vs.some(function (d) {
                    return (d.label || '').length > 0;
                });
                camIds = vs.map(function (d) {
                    var lb = (d.label || '').toLowerCase();
                    return {
                        id: d.deviceId,
                        label: d.label || '',
                        /* ชื่อกล้องหลังบนเครื่องส่วนใหญ่มีคำพวกนี้
                           ภาษาอังกฤษเป็นค่ามาตรฐานของ WebRTC จึงพอครอบคลุม */
                        back: /back|rear|environment|world|ด้านหลัง/.test(lb)
                    };
                });
                return camIds;
            })['catch'](function () { camLabelled = false; return []; });
        }

        function pickCam(wantBack) {
            return listCams().then(function (list) {
                if (!list.length) return null;

                /* ยังไม่มีชื่อกล้อง = ยังไม่เคยได้สิทธิ์ (เปิดกล้องครั้งแรก)
                   ห้ามเดาจากลำดับเด็ดขาด — มือถือสมัยนี้มีกล้องหลังหลายตัว
                   (ไวด์ / อัลตร้าไวด์ / เทเล / เซนเซอร์วัดระยะ) ตัวท้ายสุด
                   จึงมักไม่ใช่กล้องหลักที่คนตั้งใจจะถ่าย บางรุ่นได้ภาพบิด
                   หรือมืดสนิทเพราะไปโดนเซนเซอร์วัดระยะเข้า

                   คืน null ให้ไปใช้ facingMode:{exact:'environment'} แทน
                   ซึ่งเบราว์เซอร์บนมือถือตีความถูกเสมอ และเลือก "กล้องหลัง
                   ตัวหลัก" ให้เอง เป็นงานที่ระบบปฏิบัติการรู้ดีกว่าเรา */
                if (!camLabelled) return null;

                for (var i = 0; i < list.length; i++) {
                    if (list[i].back === wantBack) return list[i].id;
                }
                return null;
            });
        }

        function attach(st) {
            stream = st;

            /* ได้สิทธิ์แล้ว = ตั้งแต่นี้ไป enumerateDevices จะบอกชื่อกล้องจริง
               ทิ้งรายชื่อเก่าที่ยังไม่มีชื่อ เพื่อให้การกดสลับกล้องครั้งถัดไป
               เลือกด้วยชื่อได้ ไม่ต้องเดา และปุ่มสลับกล้องจะโผล่/หายถูกต้อง */
            if (!camLabelled) {
                camIds = null;
                listCams().then(syncFlip);
            }
            try { video.srcObject = st; }
            catch (e) { try { video.src = URL.createObjectURL(st); } catch (e2) { } }
            var p = video.play();
            if (p && p['catch']) p['catch'](function () { });
            setMsg('');
            /* ได้สิทธิ์แล้วชื่อกล้องถึงจะอ่านได้ — ล้างแคชให้ถามใหม่รอบหน้า
               ครั้งแรกจึงอาจเดาผิด แต่ครั้งต่อไปจะเลือกถูกเสมอ */
            if (camIds && camIds.length && !camIds[0].label) camIds = null;
            syncFlip();
        }

        /* มีกล้องตัวเดียวก็ไม่ต้องมีปุ่มสลับให้กดงง */
        function syncFlip() {
            var b = layer && layer.querySelector('#mcFlip');
            if (!b) return;
            b.style.display = (camIds && camIds.length < 2) ? 'none' : '';
        }

        function start() {
            setMsg('กำลังเปิดกล้อง…');
            var wantBack = (facing === 'environment');

            pickCam(wantBack).then(function (id) {
                /* ไล่ลองจากแม่นสุดลงมา
                   deviceId แบบ exact → facingMode exact → ideal → อะไรก็ได้ */
                var tries = [];
                if (id) tries.push({ video: { deviceId: { exact: id }, width: { ideal: 1920 }, height: { ideal: 1080 } }, audio: false });
                tries.push({ video: { facingMode: { exact: facing }, width: { ideal: 1920 }, height: { ideal: 1080 } }, audio: false });
                tries.push({ video: { facingMode: { ideal: facing }, width: { ideal: 1920 } }, audio: false });
                tries.push({ video: true, audio: false });

                (function attempt(i) {
                    if (!isOpen) return;
                    if (i >= tries.length) { bail('เปิดกล้องไม่ได้'); return; }
                    navigator.mediaDevices.getUserMedia(tries[i]).then(function (st) {
                        if (!isOpen) { try { st.getTracks().forEach(function (t) { t.stop(); }); } catch (e) { } return; }
                        attach(st);
                    })['catch'](function (e) {
                        var n = (e && e.name) ? e.name : '';
                        /* ไม่อนุญาต / ไม่ใช่ https / ไม่มีกล้อง — ลองต่อไปก็ไม่ผ่าน */
                        if (n === 'NotAllowedError' || n === 'SecurityError' || n === 'NotFoundError') {
                            bail(n === 'NotFoundError' ? 'ไม่พบกล้องบนเครื่องนี้' : 'ไม่ได้รับสิทธิ์ใช้กล้อง');
                            return;
                        }
                        attempt(i + 1);
                    });
                })(0);
            });
        }

        /* สลับกล้องหน้า-หลัง : ปิด track เดิมก่อนขอใหม่
           บางเครื่องเปิดสองกล้องพร้อมกันไม่ได้ */
        function flip() {
            if (!isOpen) return;
            facing = (facing === 'environment') ? 'user' : 'environment';
            if (stream) {
                try { stream.getTracks().forEach(function (t) { t.stop(); }); } catch (e) { }
                stream = null;
            }
            start();
        }

        function bail(why) {
            var fb = cfg && cfg.onFail;
            shut(null, true);
            if (fb) setTimeout(function () { fb(why || ''); }, 60);
        }

        function cancel() { shut(null); }

        function shut(files, silent) {
            if (!isOpen) return;
            isOpen = false;

            if (stream) {
                try { stream.getTracks().forEach(function (t) { t.stop(); }); } catch (e) { }
                stream = null;
            }
            if (video) {
                try { video.srcObject = null; } catch (e) { }
                try { video.pause(); } catch (e) { }
            }
            if (layer) layer.classList.remove('on');
            document.body.style.overflow = prevOverflow;

            var out = [];
            if (files && files.length) for (var i = 0; i < files.length; i++) out.push(files[i].file);
            shots.forEach(function (s) { try { URL.revokeObjectURL(s.url); } catch (e) { } });
            shots = [];
            renderStrip();
            setMsg('');

            var done = cfg && cfg.onDone;
            cfg = null;
            if (!silent && done && out.length) done(out);
        }

        function open(o) {
            if (isOpen) return;
            if (!supported()) {
                var fb = o && o.onFail;
                if (fb) fb('เบราว์เซอร์นี้เปิดกล้องในหน้าเว็บไม่ได้');
                return;
            }
            build();
            cfg = o || {};

            /* ⚠ max = 0 หรือไม่ส่งมา แปลว่า "ไม่จำกัดจำนวนรูป" ไม่ใช่ "ถ่ายไม่ได้"
               เดิมเขียน max <= 0 แล้ว return ทิ้ง ซึ่งตอนนั้นถูก เพราะ max คือ
               "จำนวนช่องที่ยังว่าง" แต่พอเปลี่ยนมาเป็นถ่ายได้ไม่จำกัดแล้วส่ง 0
               เข้ามาเสมอ บรรทัดนี้จึงปิดกล้องทิ้งทุกครั้งตั้งแต่ยังไม่ทันเปิด
               — นี่คือสาเหตุที่กดแล้วไม่มีอะไรขึ้น โดยไม่มี error ให้เห็นเลย */
            if (cfg.max != null && cfg.max < 0) { cfg = null; return; }
            if (!cfg.max) cfg.max = 0;     /* 0 = ไม่จำกัด */
            shots = [];
            viewAt = -1;
            isOpen = true;
            facing = 'environment';
            prevOverflow = document.body.style.overflow;
            document.body.style.overflow = 'hidden';
            layer.classList.add('on');
            if (titleEl) titleEl.textContent = cfg.title || '';
            renderStrip();
            start();
        }

        return { open: open, supported: supported, isOpen: function () { return isOpen; } };
    })();

    /* ===============================================================
       M.lightbox — เปิดดูรูปใหญ่เต็มจอ เลื่อนซ้ายขวา และลบทิ้งได้

       รูปที่แนบไปแล้วต้องดูได้ ไม่งั้นคนคีย์ไม่มีทางรู้ว่าถ่ายติดหรือเปล่า
       จนกว่าสายเรือจะตีกลับ ซึ่งสายเกินไปแล้ว
       =============================================================== */
    M.lightbox = (function () {
        var el = null, imgEl = null, capEl = null, delBtn = null, cntEl = null, missEl = null;
        var items = [], at = 0, onDel = null, prevOverflow = '';

        function showMiss(on) {
            if (!missEl) return;
            missEl.classList.toggle('on', !!on);
            imgEl.style.visibility = on ? 'hidden' : '';
            if (on) {
                var it = items[at] || {};
                var nm = el.querySelector('#lbMissName');
                /* ชื่อไฟล์ท้าย URL พอให้ช่างบอกได้ว่ารูปไหนหาย */
                if (nm) nm.textContent = decodeURIComponent(
                    String(it.src || '').split('name=')[1] || '—');
            }
        }

        function build() {
            if (el) return;
            el = document.createElement('div');
            el.className = 'mnr-lb';
            el.innerHTML =
                '<div class="hd">' +
                  '<span class="cap" id="lbCap"></span>' +
                  '<span class="cnt" id="lbCnt"></span>' +
                  '<span class="sp"></span>' +
                  '<button type="button" class="b del" id="lbDel" title="ลบรูปนี้">🗑</button>' +
                  '<button type="button" class="b" id="lbX" title="ปิด">✕</button>' +
                '</div>' +
                '<button type="button" class="nav prev" id="lbPrev" title="รูปก่อนหน้า">‹</button>' +
                '<img id="lbImg" alt="" />' +
                /* โหลดรูปไม่ได้ต้องบอกว่าทำไม ไม่ใช่ปล่อยจอดำ
                   คนจะนึกว่าระบบค้างแล้วกดซ้ำไปเรื่อย ๆ */
                '<div class="miss" id="lbMiss">' +
                  '<div class="ic">🚫</div>' +
                  '<div class="t">เปิดรูปไม่ได้</div>' +
                  '<div class="s">ไฟล์รูปอยู่บนเครื่องเก็บไฟล์ของลาน ตอนนี้ติดต่อไม่ได้<br>' +
                  'ชื่อไฟล์: <span id="lbMissName"></span></div>' +
                '</div>' +
                '<button type="button" class="nav next" id="lbNext" title="รูปถัดไป">›</button>';
            document.body.appendChild(el);

            imgEl = el.querySelector('#lbImg');
            capEl = el.querySelector('#lbCap');
            cntEl = el.querySelector('#lbCnt');
            delBtn = el.querySelector('#lbDel');
            missEl = el.querySelector('#lbMiss');

            imgEl.addEventListener('load', function () { showMiss(false); });
            imgEl.addEventListener('error', function () { showMiss(true); });

            el.querySelector('#lbX').addEventListener('click', close);
            el.querySelector('#lbPrev').addEventListener('click', function () { go(-1); });
            el.querySelector('#lbNext').addEventListener('click', function () { go(1); });
            delBtn.addEventListener('click', function () {
                var it = items[at];
                if (!it || !onDel) return;
                M.confirm({
                    icon: 'warning', danger: true,
                    title: 'ลบรูปนี้', text: it.cap || '',
                    confirmButtonText: 'ลบ'
                }).then(function (ok) {
                    if (!ok) return;
                    var cb = onDel;
                    close();
                    cb(it);
                });
            });
            /* คลิกพื้นดำรอบรูป = ปิด แต่คลิกที่ตัวรูปไม่ปิด
               เพราะคนมักแตะรูปเพื่อดูชัด ๆ ไม่ได้ตั้งใจจะปิด */
            el.addEventListener('click', function (e) {
                if (e.target === el) close();
            });
            document.addEventListener('keydown', function (e) {
                if (!el || !el.classList.contains('on')) return;
                var k = e.which || e.keyCode;
                if (k === 27) close();
                else if (k === 37) go(-1);
                else if (k === 39) go(1);
            });

            /* ปัดนิ้วซ้ายขวาเพื่อเปลี่ยนรูป — บนมือถือปุ่ม ‹ › เล็กเกินกว่าจะกดแม่น
               และคนคาดหวังว่าอัลบั้มรูปต้องปัดได้ */
            var tx = 0, ty = 0, tracking = false;
            el.addEventListener('touchstart', function (e) {
                tracking = (e.touches.length === 1);
                if (!tracking) return;
                tx = e.touches[0].clientX;
                ty = e.touches[0].clientY;
            }, { passive: true });
            el.addEventListener('touchend', function (e) {
                if (!tracking) return;
                tracking = false;
                var t = e.changedTouches[0];
                if (!t) return;
                var dx = t.clientX - tx, dy = t.clientY - ty;
                /* ต้องเป็นการปัดแนวนอนที่ชัดเจน ไม่งั้นนิ้วขยับตอนแตะดูรูป
                   จะกลายเป็นเปลี่ยนรูปทิ้งโดยไม่ได้ตั้งใจ */
                if (Math.abs(dx) > 50 && Math.abs(dx) > Math.abs(dy) * 1.5) {
                    go(dx < 0 ? 1 : -1);
                }
            }, { passive: true });
        }

        function paint() {
            var it = items[at];
            if (!it) { close(); return; }
            /* ซ่อนข้อความผิดพลาดของรูปก่อนหน้าไว้ก่อน แล้วรอ load/error ของรูปใหม่
               ไม่งั้นเลื่อนจากรูปที่เปิดไม่ได้ไปรูปที่เปิดได้ ข้อความจะค้างทับอยู่ */
            showMiss(false);
            imgEl.src = it.src;
            capEl.textContent = it.cap || '';
            cntEl.textContent = items.length > 1 ? (at + 1) + '/' + items.length : '';
            el.querySelector('#lbPrev').style.visibility = items.length > 1 ? '' : 'hidden';
            el.querySelector('#lbNext').style.visibility = items.length > 1 ? '' : 'hidden';
            delBtn.style.display = onDel ? '' : 'none';

            /* โหลดรูปข้างเคียงไว้ล่วงหน้า — รูปอ่านผ่าน API จาก share ของลาน
               ซึ่งช้าพอให้เห็นจอว่างทุกครั้งที่เลื่อน ถ้าไม่เตรียมไว้ก่อน */
            [at - 1, at + 1].forEach(function (i) {
                var j = (i + items.length) % items.length;
                var nb = items[j];
                if (nb && j !== at) { new Image().src = nb.src; }
            });
        }

        function go(d) {
            if (!items.length) return;
            at = (at + d + items.length) % items.length;
            paint();
        }

        function open(list, start, deleteCb) {
            if (!list || !list.length) return;
            build();
            items = list;
            at = Math.max(0, Math.min(start || 0, list.length - 1));
            onDel = deleteCb || null;
            prevOverflow = document.body.style.overflow;
            document.body.style.overflow = 'hidden';
            el.classList.add('on');
            paint();
        }

        function close() {
            if (!el) return;
            el.classList.remove('on');
            imgEl.src = '';
            document.body.style.overflow = prevOverflow;
        }

        return { open: open, close: close };
    })();
    /* ---------------------------------------------------------------
       M.photo — ถามก่อนว่าจะ "ถ่ายรูป" หรือ "เลือกจากคลังภาพ"
       แล้วคืน Promise ของ File[] ไม่ว่าจะมาทางไหน
       ผู้เรียกจึงเขียนทางเดียว ไม่ต้องรู้ว่ารูปมาจากกล้องหรือคลังภาพ

       เครื่องที่เปิดกล้องในหน้าเว็บไม่ได้ จะข้ามการถามไปใช้คลังภาพ/แอปกล้อง
       ของระบบให้เลย — ถามแล้วกดไปเจอทางตันไม่มีประโยชน์กับใคร
       --------------------------------------------------------------- */
    M.photo = function (opt) {
        var o = opt || {};
        var max = o.max || 0;

        function fromFiles(useCapture) {
            return new Promise(function (resolve) {
                var inp = document.createElement('input');
                inp.type = 'file';
                inp.accept = 'image/*';
                /* เลือกจากคลังภาพได้ทีละหลายรูปเสมอ แม้ช่องจะรับได้ใบเดียว
                   เพราะคนเปิดคลังภาพมักกวาดเลือกรวดเดียว การบังคับให้เลือกทีละใบ
                   แล้วเปิดคลังภาพใหม่ทุกรอบช้ากว่ามาก
                   ถ้าเลือกเกินที่รับได้ ค่อยตัดทิ้งพร้อมบอกให้รู้ตัว */
                inp.multiple = true;
                /* capture = สั่งให้เปิดแอปกล้องแทนคลังภาพ (ใช้ตอนกล้องในเว็บเปิดไม่ได้)
                   ทางนี้ถ่ายได้ทีละใบตามธรรมชาติของแอปกล้อง */
                if (useCapture) inp.setAttribute('capture', 'environment');
                inp.style.cssText = 'position:fixed;left:-9999px;top:0';
                document.body.appendChild(inp);
                inp.addEventListener('change', function () {
                    var fs = inp.files ? Array.prototype.slice.call(inp.files) : [];
                    try { document.body.removeChild(inp); } catch (e) { }

                    if (max && fs.length > max) {
                        M.toast('เลือกมา ' + fs.length + ' รูป แต่ตรงนี้ใส่ได้ ' + max +
                                ' รูป — ใช้ ' + max + ' รูปแรกที่เลือก', 'warn', 4000);
                        fs = fs.slice(0, max);
                    }
                    resolve(fs);
                });
                /* ยกเลิกการเลือกไฟล์ไม่มี event ที่เชื่อถือได้ทุกเบราว์เซอร์
                   ปล่อยให้ promise ค้างไว้เฉย ๆ ดีกว่า resolve ผิดเป็นอาเรย์ว่าง
                   แล้วไปลบรูปเดิมทิ้งโดยที่ผู้ใช้ไม่ได้สั่ง */
                inp.click();
            });
        }

        function fromCam() {
            return new Promise(function (resolve) {
                M.cam.open({
                    max: max,
                    title: o.title || '',
                    onDone: function (files) { resolve(files); },
                    onFail: function (why) {
                        /* ขอสิทธิ์ไม่ผ่านบน http จะได้ NotAllowedError เหมือนกับตอน
                           ผู้ใช้กดปฏิเสธจริง ๆ แยกไม่ออกจากข้อความ จึงเช็ค protocol เอง */
                        camBlocked().then(function (go) {
                            if (!go) { resolve([]); return; }
                            if (why) M.toast(why + ' — เปิดแอปกล้องของเครื่องแทน', 'warn', 3000);
                            fromFiles(true).then(resolve);
                        });
                    }
                });
            });
        }

        /* ผู้เรียกบอกมาแล้วว่าจะเอาทางไหน (หน้าคีย์ถามเองในเมนูของมัน)
           จะได้ไม่ต้องถามซ้ำสองชั้นให้คนกดสองที */
        if (o.how === 'lib') return fromFiles(false);
        if (o.how === 'cam') {
            if (M.cam.supported()) return fromCam();
            return camBlocked().then(function (go) {
                return go ? fromFiles(true) : [];
            });
        }

        if (!M.cam.supported()) return fromFiles(false);

        return M.sheetChoice({
            title: o.title || 'เพิ่มรูป',
            items: [
                { key: 'cam', icon: '📸', label: 'ถ่ายรูป', sub: 'เปิดกล้อง ถ่ายรัว ๆ ลบทิ้งได้' },
                { key: 'lib', icon: '🖼️', label: 'เลือกจากคลังภาพ', sub: 'เลือกได้ทีละหลายรูป' }
            ]
        }).then(function (key) {
            if (key === 'cam') return fromCam();
            if (key === 'lib') return fromFiles(false);
            return [];
        });
    };

    /* ──────────────────────────────────────────────────────────────
       เปิดกล้องในหน้าเว็บไม่ได้ — อธิบายให้เห็น ไม่ใช่เงียบ ๆ ถอยไปใช้แอปกล้อง

       เบราว์เซอร์ยอมให้ใช้กล้องเฉพาะ "secure context" คือ https หรือ localhost
       บน http ธรรมดา navigator.mediaDevices จะเป็น undefined ไปเลย ไม่มี error
       ให้เห็นด้วยซ้ำ คนใช้จึงเห็นแค่ "กดแล้วไม่ขึ้นกล้อง" โดยไม่รู้สาเหตุ

       หน้านี้จึงบอกตรง ๆ ว่าทำไม และให้ลิงก์ https ของหน้าเดียวกันไว้กดได้เลย
       ────────────────────────────────────────────────────────────── */
    function camBlocked() {
        var insecure = (location.protocol !== 'https:' && location.hostname !== 'localhost'
                        && location.hostname !== '127.0.0.1');

        if (!insecure) {
            /* เป็น https แล้วแต่ยังเปิดไม่ได้ = เบราว์เซอร์เก่าหรือเครื่องไม่มีกล้อง */
            return M.confirm({
                icon: 'warning',
                title: 'เปิดกล้องในหน้าเว็บไม่ได้',
                html: '<div style="text-align:left;line-height:1.7">' +
                        'เบราว์เซอร์นี้ไม่รองรับการเปิดกล้องในหน้าเว็บ ' +
                        'หรือเครื่องนี้ไม่มีกล้อง<br>' +
                        'ใช้แอปกล้องของเครื่องแทนได้' +
                      '</div>',
                confirmButtonText: 'เปิดแอปกล้อง',
                cancelButtonText: 'ยกเลิก'
            });
        }

        var httpsUrl = 'https://' + location.hostname + ':8443' + location.pathname + location.search;
        return M.confirm({
            icon: 'warning',
            title: 'ต้องเปิดผ่าน https ก่อน',
            html: '<div style="text-align:left;line-height:1.75">' +
                    'เบราว์เซอร์อนุญาตให้ใช้กล้องเฉพาะเว็บที่เปิดผ่าน <b>https</b> เท่านั้น<br>' +
                    'ตอนนี้คุณเปิดผ่าน <b>' + M.esc(location.protocol) + '//' +
                    M.esc(location.host) + '</b> กล้องจึงถูกปิดกั้นตั้งแต่ต้น' +
                    '<div style="margin-top:12px;padding:10px 12px;border-radius:10px;' +
                         'background:#f1f5f9;word-break:break-all;font-weight:700">' +
                      M.esc(httpsUrl) +
                    '</div>' +
                    '<div style="margin-top:10px;font-size:13.5px;color:#475569">' +
                      'ครั้งแรกจะมีคำเตือนเรื่องใบรับรอง ให้กด “ขั้นสูง → ไปต่อ” หนึ่งครั้ง' +
                    '</div>' +
                  '</div>',
            confirmButtonText: 'เปิดลิงก์ https',
            cancelButtonText: 'ใช้แอปกล้องแทน'
        }).then(function (ok) {
            if (ok) { location.href = httpsUrl; return false; }
            return true;   /* ไม่ย้าย = ถอยไปใช้แอปกล้องของเครื่อง */
        });
    }
    /* แผ่นเลือกเมนูด้านล่างจอ — คืน key ที่เลือก หรือ '' ถ้าปิดทิ้ง */
    M.sheetChoice = function (o) {
        return new Promise(function (resolve) {
            var done = false;
            var wrap = document.createElement('div');
            wrap.className = 'mnr-choice';

            var h = '<div class="sheet"><div class="hd">' + M.esc(o.title || '') + '</div>';
            o.items.forEach(function (it) {
                h += '<button type="button" class="it" data-k="' + M.esc(it.key) + '">' +
                       '<span class="ic">' + it.icon + '</span>' +
                       '<span class="tx"><b>' + M.esc(it.label) + '</b>' +
                         (it.sub ? '<i>' + M.esc(it.sub) + '</i>' : '') + '</span>' +
                     '</button>';
            });
            h += '<button type="button" class="cx">ยกเลิก</button></div>';
            wrap.innerHTML = h;
            document.body.appendChild(wrap);
            requestAnimationFrame(function () { wrap.classList.add('on'); });

            function close(k) {
                if (done) return;
                done = true;
                wrap.classList.remove('on');
                setTimeout(function () { try { document.body.removeChild(wrap); } catch (e) { } }, 180);
                resolve(k || '');
            }

            wrap.addEventListener('click', function (e) {
                if (e.target === wrap) { close(''); return; }
                var b = e.target.closest('button');
                if (!b) return;
                close(b.classList.contains('cx') ? '' : b.getAttribute('data-k'));
            });
        });
    };

    if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', buildTabBar);
    } else {
        buildTabBar();
    }
    w.MnR = M;

})(window);
