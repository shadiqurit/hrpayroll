/* ============================================================================
 * Oracle APEX Page 1001 - Modern Report Master Setup
 * Paste into: Page 1001 -> JavaScript -> Function and Global Variable Declaration
 * ============================================================================ */

window.HRReportMaster = (function () {
  'use strict';

  var keyBound = false;

  function showToast(msg, type) {
    var t = document.getElementById('rmToast');
    if (!t) return;
    t.textContent = msg;
    t.className = 'rm-toast is-show ' + (type === 'err' ? 'is-err' : 'is-ok');
    clearTimeout(t._timer);
    t._timer = setTimeout(function () {
      t.classList.remove('is-show');
    }, 3200);
  }

  function init() {
    var shell = document.getElementById('rmShell');
    if (!shell || shell.dataset.rmInit === '1') return;
    shell.dataset.rmInit = '1';

    var rows        = Array.prototype.slice.call(shell.querySelectorAll('.rm-row'));
    var modPills    = Array.prototype.slice.call(shell.querySelectorAll('.rm-pill'));
    var statusBtns  = Array.prototype.slice.call(shell.querySelectorAll('.rm-seg-btn'));
    var searchInput = document.getElementById('rmSearch');
    var noMatchBox  = document.getElementById('rmNoMatch');

    var delModal    = document.getElementById('rmDelModal');
    var delMsg      = document.getElementById('rmDelMsg');
    var delCancel   = document.getElementById('rmDelCancel');
    var delConfirm  = document.getElementById('rmDelConfirm');

    var activeMod    = 'ALL';
    var activeStatus = 'ALL';
    var pendingDelId = null;
    var pendingRow   = null;

    function updateKpis() {
      var liveRows = Array.prototype.slice.call(shell.querySelectorAll('.rm-row'));
      var act = liveRows.filter(function (r) { return r.dataset.status === 'A'; }).length;
      var inact = liveRows.length - act;
      var eT = document.getElementById('rmKpiTotal');
      var eA = document.getElementById('rmKpiActive');
      var eI = document.getElementById('rmKpiInactive');
      if (eT) eT.textContent = liveRows.length;
      if (eA) eA.textContent = act;
      if (eI) eI.textContent = inact;
    }

    function applyFilter() {
      var q = (searchInput ? searchInput.value : '').trim().toLowerCase();
      var liveRows = Array.prototype.slice.call(shell.querySelectorAll('.rm-row'));
      var visible = 0;
      liveRows.forEach(function (r) {
        var modOk = (activeMod === 'ALL') || (r.dataset.mod === activeMod);
        var stOk  = (activeStatus === 'ALL') || (r.dataset.status === activeStatus);
        var txtOk = !q || (r.dataset.search || '').indexOf(q) !== -1;
        var show  = modOk && stOk && txtOk;
        r.style.display = show ? '' : 'none';
        if (show) visible++;
      });
      if (noMatchBox) noMatchBox.style.display = (visible === 0) ? 'block' : 'none';
    }

    // Module pills
    modPills.forEach(function (pill) {
      pill.addEventListener('click', function () {
        modPills.forEach(function (p) { p.classList.remove('is-active'); });
        pill.classList.add('is-active');
        activeMod = pill.dataset.mod;
        applyFilter();
      });
    });

    // Status segmented filter
    statusBtns.forEach(function (btn) {
      btn.addEventListener('click', function () {
        statusBtns.forEach(function (b) { b.classList.remove('is-active'); });
        btn.classList.add('is-active');
        activeStatus = btn.dataset.status;
        applyFilter();
      });
    });

    // Search
    if (searchInput) {
      searchInput.addEventListener('input', applyFilter);
    }
    if (!keyBound) {
      keyBound = true;
      document.addEventListener('keydown', function (e) {
        var s = document.getElementById('rmSearch');
        var m = document.getElementById('rmDelModal');
        if (e.key === '/' && s && document.activeElement.tagName !== 'INPUT') {
          e.preventDefault();
          s.focus();
        } else if (e.key === 'Escape' && m && m.classList.contains('is-open')) {
          m.classList.remove('is-open');
        }
      });
    }

    // Toggle Active / Inactive via AJAX
    shell.querySelectorAll('.rm-toggle-cb').forEach(function (cb) {
      cb.addEventListener('change', function () {
        var repId = cb.dataset.id;
        var row   = cb.closest('.rm-row');
        var lbl   = cb.closest('.rm-switch').querySelector('.rm-switch-lbl');
        cb.disabled = true;

        apex.server.process('TOGGLE_STATUS', { x01: repId }, {
          dataType: 'json',
          success: function (res) {
            cb.disabled = false;
            if (!res || !res.ok) {
              cb.checked = !cb.checked;
              showToast((res && res.message) ? res.message : 'Status update failed.', 'err');
              return;
            }
            row.dataset.status = res.status;
            if (res.isActive) {
              row.classList.remove('is-inactive');
            } else {
              row.classList.add('is-inactive');
            }
            if (lbl) lbl.textContent = res.statusLabel;
            updateKpis();
            applyFilter();
            showToast('Report marked ' + res.statusLabel + '.', 'ok');
          },
          error: function () {
            cb.disabled = false;
            cb.checked = !cb.checked;
            showToast('Server error updating report status.', 'err');
          }
        });
      });
    });

    // Duplicate Report via AJAX
    shell.querySelectorAll('.is-dup').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var repId = btn.dataset.dupId;
        btn.disabled = true;
        apex.server.process('DUPLICATE_REPORT', { x01: repId }, {
          dataType: 'json',
          success: function (res) {
            btn.disabled = false;
            if (!res || !res.ok) {
              showToast((res && res.message) ? res.message : 'Unable to duplicate report.', 'err');
              return;
            }
            showToast(res.message || 'Duplicated. Opening editor...', 'ok');
            if (res.editUrl) {
              setTimeout(function () { window.location.href = res.editUrl; }, 500);
            }
          },
          error: function () {
            btn.disabled = false;
            showToast('Server error while duplicating report.', 'err');
          }
        });
      });
    });

    // Delete Report Modal + AJAX
    shell.querySelectorAll('.is-del').forEach(function (btn) {
      btn.addEventListener('click', function () {
        pendingDelId = btn.dataset.delId;
        pendingRow   = btn.closest('.rm-row');
        delMsg.textContent = 'Delete "' + (btn.dataset.delName || 'this report') + '"? Linked group and employee permissions will also be removed.';
        delModal.classList.add('is-open');
      });
    });

    if (delCancel) {
      delCancel.addEventListener('click', function () {
        delModal.classList.remove('is-open');
        pendingDelId = null;
      });
    }

    if (delConfirm) {
      delConfirm.addEventListener('click', function () {
        if (!pendingDelId) return;
        delConfirm.disabled = true;
        apex.server.process('DELETE_REPORT', { x01: pendingDelId }, {
          dataType: 'json',
          success: function (res) {
            delConfirm.disabled = false;
            delModal.classList.remove('is-open');
            if (!res || !res.ok) {
              showToast((res && res.message) ? res.message : 'Unable to delete report.', 'err');
              return;
            }
            if (pendingRow) pendingRow.remove();
            updateKpis();
            applyFilter();
            showToast(res.message || 'Report deleted.', 'ok');
            pendingDelId = null;
          },
          error: function () {
            delConfirm.disabled = false;
            delModal.classList.remove('is-open');
            showToast('Server error while deleting report.', 'err');
          }
        });
      });
    }
  }

  return { init: init };
})();
