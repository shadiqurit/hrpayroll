/* ============================================================================
 * Oracle APEX Page 1002 - Modern Report & Dashboard Permission Manager
 * Paste into: Page 1002 -> JavaScript -> Function and Global Variable Declaration
 * ============================================================================ */

window.HRReportPerms = (function () {
  'use strict';

  function esc(s) {
    return String(s === null || s === undefined ? '' : s)
      .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
  }

  function showToast(msg, type) {
    var t = document.getElementById('pmToast');
    if (!t) return;
    t.textContent = msg;
    t.className = 'pm-toast is-show ' + (type === 'err' ? 'is-err' : 'is-ok');
    clearTimeout(t._tm);
    t._tm = setTimeout(function () { t.classList.remove('is-show'); }, 3400);
  }

  function init() {
    var shell = document.getElementById('pmShell');
    if (!shell || shell.dataset.pmInit === '1') return;
    shell.dataset.pmInit = '1';

    var empCache = [];
    var selGrpId = null;
    var selGrpSuper = false;

    // ------------------------------------------------------------------------
    // Shared Employee Cache (populates Tab 2, Tab 3, Tab 4 pickers once)
    // ------------------------------------------------------------------------
    var elEmpSel  = document.getElementById('pmEmpSelect');
    var elDashEmp = document.getElementById('pmDashEmp');
    var elSimEmp  = document.getElementById('pmSimEmp');

    if (elEmpSel) {
      for (var i = 1; i < elEmpSel.options.length; i++) {
        empCache.push({ id: elEmpSel.options[i].value, label: elEmpSel.options[i].text });
      }
    }

    function fillEmpSelect(selectEl, filterText, keepVal) {
      if (!selectEl) return;
      var q = (filterText || '').trim().toLowerCase();
      var cur = keepVal !== undefined ? keepVal : selectEl.value;
      selectEl.innerHTML = '<option value="">-- Select Employee --</option>';
      for (var k = 0; k < empCache.length; k++) {
        if (!q || empCache[k].label.toLowerCase().indexOf(q) !== -1) {
          var o = document.createElement('option');
          o.value = empCache[k].id;
          o.textContent = empCache[k].label;
          if (String(empCache[k].id) === String(cur)) o.selected = true;
          selectEl.appendChild(o);
        }
      }
    }
    fillEmpSelect(elDashEmp, '', '');
    fillEmpSelect(elSimEmp,  '', '');

    function wireEmpFilter(inputId, selectEl) {
      var inp = document.getElementById(inputId);
      if (inp && selectEl) {
        inp.addEventListener('input', function () { fillEmpSelect(selectEl, inp.value); });
      }
    }
    wireEmpFilter('pmEmpFilter',     elEmpSel);
    wireEmpFilter('pmDashEmpFilter', elDashEmp);
    wireEmpFilter('pmSimEmpFilter',  elSimEmp);

    // ------------------------------------------------------------------------
    // Tabs Switching
    // ------------------------------------------------------------------------
    var tabs  = Array.prototype.slice.call(shell.querySelectorAll('.pm-tab'));
    var panes = Array.prototype.slice.call(shell.querySelectorAll('.pm-pane'));
    tabs.forEach(function (tab) {
      tab.addEventListener('click', function () {
        var target = tab.dataset.tab;
        tabs.forEach(function (t)  { t.classList.toggle('is-active', t.dataset.tab === target); });
        panes.forEach(function (p) { p.classList.toggle('is-active', p.dataset.pane === target); });
      });
    });

    // ------------------------------------------------------------------------
    // TAB 1: User Group Permissions
    // ------------------------------------------------------------------------
    var grpBtns    = Array.prototype.slice.call(shell.querySelectorAll('.pm-grp-item'));
    var repTiles   = Array.prototype.slice.call(shell.querySelectorAll('.pm-rep-tile'));
    var elGrpCom   = document.getElementById('pmGrpCom');
    var elRepSrch  = document.getElementById('pmRepSearch');
    var elCopyFrom = document.getElementById('pmCopyFrom');
    var btnSaveGrp = document.getElementById('pmBtnSaveGrp');
    var btnCopyGrp = document.getElementById('pmBtnCopyGrp');
    var btnSelAll  = document.getElementById('pmBtnSelAll');
    var btnClrAll  = document.getElementById('pmBtnClrAll');
    var superBan   = document.getElementById('pmSuperBanner');
    var matTools   = document.getElementById('pmMatTools');

    function setCheckedIds(idArr, locked) {
      var map = {};
      (idArr || []).forEach(function (id) { map[String(id)] = true; });
      repTiles.forEach(function (tile) {
        var cb = tile.querySelector('.pm-rep-cb');
        var on = !!map[tile.dataset.rid];
        cb.checked  = on;
        cb.disabled = !!locked;
        tile.classList.toggle('is-checked', on);
        tile.classList.toggle('is-locked', !!locked);
      });
    }

    function loadGroup(btn) {
      if (!btn) return;
      grpBtns.forEach(function (b) { b.classList.remove('is-active'); });
      btn.classList.add('is-active');
      selGrpId    = btn.dataset.gid;
      selGrpSuper = (btn.dataset.super === 'Y');

      document.getElementById('pmMatTitle').textContent = btn.dataset.gname + ' — Report Permissions';
      document.getElementById('pmMatSub').textContent   = selGrpSuper
        ? 'Built-in Super Admin group (full access to all active reports)'
        : 'Check reports to grant access for all active employees in this group.';

      if (superBan)   superBan.style.display = selGrpSuper ? 'block' : 'none';
      if (matTools)   matTools.style.display = selGrpSuper ? 'none'  : 'flex';
      if (btnSaveGrp) btnSaveGrp.disabled = selGrpSuper;
      if (btnSelAll)  btnSelAll.disabled  = selGrpSuper;
      if (btnClrAll)  btnClrAll.disabled  = selGrpSuper;

      apex.server.process('LOAD_GROUP_PERMS', {
        x01: selGrpId,
        x02: elGrpCom ? elGrpCom.value : ''
      }, {
        dataType: 'json',
        success: function (res) {
          if (!res || !res.ok) {
            showToast((res && res.message) ? res.message : 'Failed to load group permissions.', 'err');
            return;
          }
          setCheckedIds(res.reportIds, res.isSuperAdmin);
        },
        error: function () { showToast('Server error loading group permissions.', 'err'); }
      });
    }

    grpBtns.forEach(function (btn) {
      btn.addEventListener('click', function () { loadGroup(btn); });
    });

    if (elGrpCom) {
      elGrpCom.addEventListener('change', function () {
        var activeBtn = shell.querySelector('.pm-grp-item.is-active');
        if (activeBtn) loadGroup(activeBtn);
      });
    }

    repTiles.forEach(function (tile) {
      var cb = tile.querySelector('.pm-rep-cb');
      cb.addEventListener('change', function () {
        if (selGrpSuper) { cb.checked = true; return; }
        tile.classList.toggle('is-checked', cb.checked);
      });
    });

    if (elRepSrch) {
      elRepSrch.addEventListener('input', function () {
        var q = elRepSrch.value.trim().toLowerCase();
        repTiles.forEach(function (t) {
          t.style.display = (!q || (t.dataset.search || '').indexOf(q) !== -1) ? '' : 'none';
        });
      });
    }

    if (btnSelAll) {
      btnSelAll.addEventListener('click', function () {
        if (selGrpSuper) return;
        repTiles.forEach(function (t) {
          if (t.style.display !== 'none') {
            t.querySelector('.pm-rep-cb').checked = true;
            t.classList.add('is-checked');
          }
        });
      });
    }

    if (btnClrAll) {
      btnClrAll.addEventListener('click', function () {
        if (selGrpSuper) return;
        repTiles.forEach(function (t) {
          if (t.style.display !== 'none') {
            t.querySelector('.pm-rep-cb').checked = false;
            t.classList.remove('is-checked');
          }
        });
      });
    }

    if (btnSaveGrp) {
      btnSaveGrp.addEventListener('click', function () {
        if (!selGrpId || selGrpSuper) return;
        var ids = [];
        repTiles.forEach(function (t) {
          if (t.querySelector('.pm-rep-cb').checked) ids.push(t.dataset.rid);
        });
        btnSaveGrp.disabled = true;
        apex.server.process('SAVE_GROUP_PERMS', {
          x01: selGrpId,
          x02: elGrpCom ? elGrpCom.value : '',
          x03: ids.join(':')
        }, {
          dataType: 'json',
          success: function (res) {
            btnSaveGrp.disabled = false;
            if (!res || !res.ok) {
              showToast((res && res.message) ? res.message : 'Save failed.', 'err');
              return;
            }
            if (!elGrpCom.value) {
              var badge = shell.querySelector('[data-gcnt="' + selGrpId + '"]');
              if (badge) badge.textContent = res.count;
            }
            showToast(res.message || 'Group permissions saved.', 'ok');
          },
          error: function () {
            btnSaveGrp.disabled = false;
            showToast('Server error saving group permissions.', 'err');
          }
        });
      });
    }

    if (btnCopyGrp) {
      btnCopyGrp.addEventListener('click', function () {
        if (!selGrpId || selGrpSuper) return;
        var src = elCopyFrom ? elCopyFrom.value : '';
        if (!src || String(src) === String(selGrpId)) {
          showToast('Pick a different source group to copy from.', 'err');
          return;
        }
        btnCopyGrp.disabled = true;
        apex.server.process('COPY_GROUP_PERMS', {
          x01: src,
          x02: selGrpId,
          x03: elGrpCom ? elGrpCom.value : ''
        }, {
          dataType: 'json',
          success: function (res) {
            btnCopyGrp.disabled = false;
            if (!res || !res.ok) {
              showToast((res && res.message) ? res.message : 'Copy failed.', 'err');
              return;
            }
            setCheckedIds(res.reportIds, false);
            if (!elGrpCom.value) {
              var badge = shell.querySelector('[data-gcnt="' + selGrpId + '"]');
              if (badge) badge.textContent = res.count;
            }
            showToast(res.message || 'Permissions copied.', 'ok');
          },
          error: function () {
            btnCopyGrp.disabled = false;
            showToast('Server error copying group permissions.', 'err');
          }
        });
      });
    }

    // Auto-select first editable group (HR) on load
    var firstEditable = grpBtns.find(function (b) { return b.dataset.super !== 'Y'; }) || grpBtns[0];
    if (firstEditable) loadGroup(firstEditable);

    // ------------------------------------------------------------------------
    // TAB 2: Employee-Wise Overrides
    // ------------------------------------------------------------------------
    var elEmpMode = document.getElementById('pmEmpMode');
    var elEmpRep  = document.getElementById('pmEmpReport');
    var elEmpCom  = document.getElementById('pmEmpCom');
    var elEmpFrom = document.getElementById('pmEmpFrom');
    var elEmpTo   = document.getElementById('pmEmpTo');
    var elEmpRem  = document.getElementById('pmEmpRem');
    var elEmpExp  = document.getElementById('pmEmpExport');
    var empTbody  = document.getElementById('pmEmpTbody');

    function setEmpMode(mode) {
      elEmpMode.value = mode;
      shell.querySelectorAll('#pmEmpModeSeg .pm-s2').forEach(function (b) {
        b.classList.toggle('is-active', b.dataset.val === mode);
      });
    }
    shell.querySelectorAll('#pmEmpModeSeg .pm-s2').forEach(function (b) {
      b.addEventListener('click', function () { setEmpMode(b.dataset.val); });
    });

    function renderEmpTable(rows) {
      if (!empTbody) return;
      var kpi = document.getElementById('pmKpiEmp');
      var cnt = document.getElementById('pmTabEmpCnt');
      if (kpi) kpi.textContent = rows.length;
      if (cnt) cnt.textContent = rows.length;

      if (!rows || rows.length === 0) {
        empTbody.innerHTML = '<tr><td colspan="8" style="text-align:center;color:#94a3b8;padding:24px;">No employee-specific overrides configured yet.</td></tr>';
        return;
      }
      var html = '';
      rows.forEach(function (r) {
        var modeCls = (r.accessMode === 'ALLOW') ? 'is-allow' : 'is-deny';
        var vCls    = 'is-' + String(r.validityStatus || 'active').toLowerCase();
        var dates   = (r.validFromDisp || r.validToDisp)
          ? '<div class="pm-cell-sub">' + esc(r.validFromDisp || 'Any') + ' &rarr; ' + esc(r.validToDisp || 'No Expiry') + '</div>' : '';
        var sBlob   = (r.empCode + ' ' + r.empName + ' ' + r.reportName + ' ' + r.accessMode).toLowerCase();
        html += '<tr data-search="' + esc(sBlob) + '">'
          + '<td><strong>' + esc(r.empCode) + '</strong><div class="pm-cell-sub">' + esc(r.empName) + '</div></td>'
          + '<td>' + esc(r.groupName) + '</td>'
          + '<td>' + esc(r.reportName) + '</td>'
          + '<td>' + esc(r.comName) + '</td>'
          + '<td><span class="pm-pill-tag ' + modeCls + '">' + esc(r.accessMode) + '</span></td>'
          + '<td><span class="pm-pill-tag ' + vCls + '">' + esc(r.validityStatus) + '</span>' + dates + '</td>'
          + '<td>' + esc(r.remarks || '') + '</td>'
          + '<td><div class="pm-row-acts">'
          + '<button type="button" class="pm-ic-act is-edit" data-emp-edit="1"'
          + ' data-eid="' + esc(r.empId) + '" data-rid="' + esc(r.reportId) + '" data-cid="' + esc(r.comId || '') + '"'
          + ' data-mode="' + esc(r.accessMode) + '" data-exp="' + esc(r.canExport || 'Y') + '"'
          + ' data-vf="' + esc(r.validFromIso || '') + '" data-vt="' + esc(r.validToIso || '') + '" data-rem="' + esc(r.remarks || '') + '" title="Edit"><span class="fa fa-pencil"></span></button>'
          + '<button type="button" class="pm-ic-act is-del" data-del-emp-perm="' + esc(r.permId) + '" title="Remove"><span class="fa fa-trash-o"></span></button>'
          + '</div></td></tr>';
      });
      empTbody.innerHTML = html;
    }

    var btnSaveEmp = document.getElementById('pmBtnSaveEmp');
    if (btnSaveEmp) {
      btnSaveEmp.addEventListener('click', function () {
        if (!elEmpSel.value || !elEmpRep.value) {
          showToast('Please select both Employee and Report.', 'err');
          return;
        }
        btnSaveEmp.disabled = true;
        apex.server.process('SAVE_EMP_PERM', {
          x01: elEmpSel.value,
          x02: elEmpRep.value,
          x03: elEmpCom.value,
          x04: elEmpMode.value,
          x05: elEmpExp.checked ? 'Y' : 'N',
          x06: elEmpFrom.value,
          x07: elEmpTo.value,
          x08: elEmpRem.value
        }, {
          dataType: 'json',
          success: function (res) {
            btnSaveEmp.disabled = false;
            if (!res || !res.ok) {
              showToast((res && res.message) ? res.message : 'Save failed.', 'err');
              return;
            }
            renderEmpTable(res.rows || []);
            showToast(res.message || 'Employee override saved.', 'ok');
          },
          error: function () {
            btnSaveEmp.disabled = false;
            showToast('Server error saving employee override.', 'err');
          }
        });
      });
    }

    var btnEmpReset = document.getElementById('pmBtnEmpReset');
    if (btnEmpReset) {
      btnEmpReset.addEventListener('click', function () {
        elEmpSel.value = ''; elEmpRep.value = ''; elEmpCom.value = '';
        elEmpFrom.value = ''; elEmpTo.value = ''; elEmpRem.value = '';
        elEmpExp.checked = true; setEmpMode('ALLOW');
      });
    }

    // Delegated click for Edit / Delete on Employee Overrides table
    if (empTbody) {
      empTbody.addEventListener('click', function (e) {
        var editBtn = e.target.closest('[data-emp-edit]');
        if (editBtn) {
          var fInp = document.getElementById('pmEmpFilter');
          if (fInp) { fInp.value = ''; fillEmpSelect(elEmpSel, '', editBtn.dataset.eid); }
          elEmpSel.value  = editBtn.dataset.eid || '';
          elEmpRep.value  = editBtn.dataset.rid || '';
          elEmpCom.value  = editBtn.dataset.cid || '';
          elEmpFrom.value = editBtn.dataset.vf  || '';
          elEmpTo.value   = editBtn.dataset.vt  || '';
          elEmpRem.value  = editBtn.dataset.rem || '';
          elEmpExp.checked = (editBtn.dataset.exp !== 'N');
          setEmpMode(editBtn.dataset.mode || 'ALLOW');
          shell.scrollIntoView({ behavior: 'smooth', block: 'start' });
          return;
        }
        var delBtn = e.target.closest('[data-del-emp-perm]');
        if (delBtn) {
          if (!window.confirm('Remove this employee override? The employee will revert to their User Group permission.')) return;
          apex.server.process('DELETE_EMP_PERM', { x01: delBtn.dataset.delEmpPerm }, {
            dataType: 'json',
            success: function (res) {
              if (!res || !res.ok) { showToast((res && res.message) || 'Delete failed.', 'err'); return; }
              renderEmpTable(res.rows || []);
              showToast(res.message || 'Override removed.', 'ok');
            }
          });
        }
      });
    }

    var empTblSrch = document.getElementById('pmEmpTblSearch');
    if (empTblSrch && empTbody) {
      empTblSrch.addEventListener('input', function () {
        var q = empTblSrch.value.trim().toLowerCase();
        Array.prototype.slice.call(empTbody.querySelectorAll('tr')).forEach(function (tr) {
          tr.style.display = (!q || (tr.dataset.search || '').indexOf(q) !== -1) ? '' : 'none';
        });
      });
    }

    // ------------------------------------------------------------------------
    // TAB 3: Dashboard Visibility Control
    // ------------------------------------------------------------------------
    var elDashScope = document.getElementById('pmDashScope');
    var elDashMode  = document.getElementById('pmDashMode');
    var elDashGrp   = document.getElementById('pmDashGrp');
    var elDashCom   = document.getElementById('pmDashCom');
    var elDashRem   = document.getElementById('pmDashRem');
    var dashTbody   = document.getElementById('pmDashTbody');

    shell.querySelectorAll('#pmDashScopeSeg .pm-s2').forEach(function (b) {
      b.addEventListener('click', function () {
        shell.querySelectorAll('#pmDashScopeSeg .pm-s2').forEach(function (x) { x.classList.remove('is-active'); });
        b.classList.add('is-active');
        elDashScope.value = b.dataset.val;
        var isGrp = (b.dataset.val === 'GROUP');
        document.getElementById('pmDashGrpWrap').classList.toggle('is-hidden', !isGrp);
        document.getElementById('pmDashEmpWrap').classList.toggle('is-hidden', isGrp);
      });
    });

    shell.querySelectorAll('#pmDashModeSeg .pm-s2').forEach(function (b) {
      b.addEventListener('click', function () {
        shell.querySelectorAll('#pmDashModeSeg .pm-s2').forEach(function (x) { x.classList.remove('is-active'); });
        b.classList.add('is-active');
        elDashMode.value = b.dataset.val;
      });
    });

    function renderDashTable(rows) {
      if (!dashTbody) return;
      var kpi = document.getElementById('pmKpiDash');
      var cnt = document.getElementById('pmTabDashCnt');
      if (kpi) kpi.textContent = rows.length;
      if (cnt) cnt.textContent = rows.length;

      if (!rows || rows.length === 0) {
        dashTbody.innerHTML = '<tr><td colspan="6" style="text-align:center;color:#94a3b8;padding:24px;">No explicit dashboard rules. Smart default is active for all users.</td></tr>';
        return;
      }
      var html = '';
      rows.forEach(function (r) {
        var mCls = (r.accessMode === 'ALLOW') ? 'is-allow' : 'is-deny';
        html += '<tr>'
          + '<td><span class="pm-pill-tag">' + esc(r.scopeType) + '</span></td>'
          + '<td><strong>' + esc(r.targetName) + '</strong></td>'
          + '<td>' + esc(r.comName) + '</td>'
          + '<td><span class="pm-pill-tag ' + mCls + '">' + esc(r.accessMode) + '</span></td>'
          + '<td>' + esc(r.remarks || '') + '</td>'
          + '<td><button type="button" class="pm-ic-act is-del" data-del-dash="' + esc(r.accessId) + '" title="Remove"><span class="fa fa-trash-o"></span></button></td>'
          + '</tr>';
      });
      dashTbody.innerHTML = html;
    }

    var btnSaveDash = document.getElementById('pmBtnSaveDash');
    if (btnSaveDash) {
      btnSaveDash.addEventListener('click', function () {
        var scope = elDashScope.value;
        if (scope === 'GROUP' && !elDashGrp.value)    { showToast('Please select a User Group.', 'err'); return; }
        if (scope === 'EMPLOYEE' && !elDashEmp.value) { showToast('Please select an Employee.', 'err'); return; }

        btnSaveDash.disabled = true;
        apex.server.process('SAVE_DASH_ACCESS', {
          x01: scope,
          x02: (scope === 'GROUP')    ? elDashGrp.value : '',
          x03: (scope === 'EMPLOYEE') ? elDashEmp.value : '',
          x04: elDashCom.value,
          x05: elDashMode.value,
          x06: elDashRem.value
        }, {
          dataType: 'json',
          success: function (res) {
            btnSaveDash.disabled = false;
            if (!res || !res.ok) { showToast((res && res.message) || 'Save failed.', 'err'); return; }
            renderDashTable(res.rows || []);
            elDashRem.value = '';
            showToast(res.message || 'Dashboard rule saved.', 'ok');
          },
          error: function () { btnSaveDash.disabled = false; showToast('Server error saving dashboard rule.', 'err'); }
        });
      });
    }

    if (dashTbody) {
      dashTbody.addEventListener('click', function (e) {
        var delBtn = e.target.closest('[data-del-dash]');
        if (!delBtn) return;
        if (!window.confirm('Remove this dashboard visibility rule?')) return;
        apex.server.process('DELETE_DASH_ACCESS', { x01: delBtn.dataset.delDash }, {
          dataType: 'json',
          success: function (res) {
            if (!res || !res.ok) { showToast((res && res.message) || 'Delete failed.', 'err'); return; }
            renderDashTable(res.rows || []);
            showToast(res.message || 'Rule removed.', 'ok');
          }
        });
      });
    }

    // ------------------------------------------------------------------------
    // TAB 4: Effective Permission Simulator (with 1-click Quick Override!)
    // ------------------------------------------------------------------------
    var elSimCom  = document.getElementById('pmSimCom');
    var simResult = document.getElementById('pmSimResult');
    var simVerd   = document.getElementById('pmSimVerdict');
    var simTbody  = document.getElementById('pmSimTbody');

    function runSimulation() {
      if (!elSimEmp || !elSimEmp.value) {
        showToast('Please select an Employee to audit.', 'err');
        return;
      }
      apex.server.process('SIMULATE_USER', {
        x01: elSimEmp.value,
        x02: elSimCom ? elSimCom.value : ''
      }, {
        dataType: 'json',
        success: function (res) {
          if (!res || !res.ok) { showToast((res && res.message) || 'Simulation failed.', 'err'); return; }
          simResult.style.display = 'block';
          simVerd.className = 'pm-verdict ' + (res.dashboardAllowed ? 'is-allow' : 'is-deny');
          simVerd.innerHTML =
            '<div>'
            + '<div class="pm-verdict-title"><span class="fa ' + (res.dashboardAllowed ? 'fa-check-circle' : 'fa-ban') + '"></span> Report Dashboard: ' + (res.dashboardAllowed ? 'VISIBLE (ALLOWED)' : 'HIDDEN (DENIED)') + '</div>'
            + '<div class="pm-verdict-sub"><strong>' + esc(res.empCode) + ' - ' + esc(res.empName) + '</strong> &bull; Group: ' + esc(res.groupName) + ' &bull; Company: ' + esc(res.comName) + ' &bull; Reason: <code>' + esc(res.dashboardReason) + '</code></div>'
            + '</div>'
            + '<div><strong>' + res.allowedCount + ' / ' + res.totalCount + '</strong> Active Reports Permitted</div>';

          var html = '';
          (res.reports || []).forEach(function (r) {
            var aCls = r.allowed ? 'is-allow' : 'is-deny';
            var quickBtn = (r.reason === 'SUPER_ADMIN')
              ? '<span style="font-size:11px;color:#64748b;">Super Admin</span>'
              : (r.allowed
                  ? '<button type="button" class="pm-ic-act is-del" data-qovr="DENY" data-rid="' + r.reportId + '"><span class="fa fa-ban"></span> Quick Deny</button>'
                  : '<button type="button" class="pm-ic-act is-allow" data-qovr="ALLOW" data-rid="' + r.reportId + '"><span class="fa fa-check"></span> Quick Allow</button>');
            html += '<tr>'
              + '<td><span class="pm-pill-tag">' + esc(r.repTyp) + '</span></td>'
              + '<td><strong>' + esc(r.reportName) + '</strong></td>'
              + '<td>' + (r.pageNo ? 'Page ' + esc(r.pageNo) : 'External') + '</td>'
              + '<td><span class="pm-pill-tag ' + aCls + '">' + (r.allowed ? 'ALLOWED' : 'DENIED') + '</span></td>'
              + '<td><code>' + esc(r.reason) + '</code></td>'
              + '<td>' + quickBtn + '</td>'
              + '</tr>';
          });
          simTbody.innerHTML = html;
        },
        error: function () { showToast('Server error running permission audit.', 'err'); }
      });
    }

    var btnSim = document.getElementById('pmBtnSimulate');
    if (btnSim)   btnSim.addEventListener('click', runSimulation);
    if (elSimEmp) elSimEmp.addEventListener('change', function () { if (elSimEmp.value) runSimulation(); });
    if (elSimCom) elSimCom.addEventListener('change', function () { if (elSimEmp.value) runSimulation(); });

    if (simTbody) {
      simTbody.addEventListener('click', function (e) {
        var btn = e.target.closest('[data-qovr]');
        if (!btn) return;
        apex.server.process('SAVE_EMP_PERM', {
          x01: elSimEmp.value,
          x02: btn.dataset.rid,
          x03: elSimCom ? elSimCom.value : '',
          x04: btn.dataset.qovr,
          x05: 'Y',
          x06: '',
          x07: '',
          x08: 'Quick override from Simulator'
        }, {
          dataType: 'json',
          success: function (res) {
            if (!res || !res.ok) { showToast((res && res.message) || 'Override failed.', 'err'); return; }
            renderEmpTable(res.rows || []);
            showToast('Applied quick ' + btn.dataset.qovr + ' override.', 'ok');
            runSimulation();
          }
        });
      });
    }
  }

  return { init: init };
})();
