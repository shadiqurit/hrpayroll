/* ============================================================================
 * Oracle APEX Page 1003 - Modern Report Entry & Parameter Builder
 * Paste into: Page 1003 -> JavaScript -> Function and Global Variable Declaration
 * ============================================================================ */

window.HRReportEntry = (function () {
  'use strict';

  var PARAM_META = [
    { key: 'sd',   label: 'Date',       item1: 'reItemSd',   def1: 'ATT_DATE' },
    { key: 'ym',   label: 'Month',      item1: 'reItemYm',   def1: 'YEAR_MONTH' },
    { key: 'y',    label: 'Year',       item1: 'reItemY',    def1: 'YEAR' },
    { key: 'dr',   label: 'Date Range', item1: 'reItemFd',   def1: 'FROM_DATE', item2: 'reItemTd', def2: 'TO_DATE' },
    { key: 'yr',   label: 'Year Range', item1: 'reItemFy',   def1: 'FROM_YEAR', item2: 'reItemTy', def2: 'TO_YEAR' },
    { key: 'loc',  label: 'Location',   item1: 'reItemLoc',  def1: 'LOCATION' },
    { key: 'dept', label: 'Department', item1: 'reItemDept', def1: 'DEPARTMENT' },
    { key: 'emp',  label: 'Employee',   item1: 'reItemEmp',  def1: 'EMPLOYEE' },
    { key: 'cat',  label: 'Category',   item1: 'reItemCat',  def1: 'REQ_CATEGORY' }
  ];

  function val(id) {
    var el = document.getElementById(id);
    return el ? el.value.trim() : '';
  }

  function init() {
    var shell = document.getElementById('reShell');
    if (!shell || shell.dataset.reInit === '1') return;
    shell.dataset.reInit = '1';

    var elRepId    = document.getElementById('reReportId');
    var elName     = document.getElementById('reName');
    var elCode     = document.getElementById('reCode');
    var elTyp      = document.getElementById('reTyp');
    var elComId    = document.getElementById('reComId');
    var elSl       = document.getElementById('reSl');
    var elDesc     = document.getElementById('reDesc');
    var elStatus   = document.getElementById('reStatus');
    var elShowDash = document.getElementById('reShowDash');
    var elPageNo   = document.getElementById('rePageNo');
    var elExtraReq = document.getElementById('reExtraReq');
    var elUrl      = document.getElementById('reReportUrl');

    var elIconVal   = document.getElementById('reIconVal');
    var elColorVal  = document.getElementById('reColorVal');
    var elTargetVal = document.getElementById('reTargetVal');
    var elOpenVal   = document.getElementById('reOpenVal');
    var elIconCust  = document.getElementById('reIconCustom');

    var errBox = document.getElementById('reErrBox');
    var okBox  = document.getElementById('reOkBox');

    function showErr(msg) {
      if (okBox) okBox.style.display = 'none';
      if (!errBox) return;
      if (!msg) { errBox.style.display = 'none'; errBox.textContent = ''; }
      else { errBox.textContent = msg; errBox.style.display = 'block'; }
    }

    function showOk(msg) {
      if (errBox) errBox.style.display = 'none';
      if (!okBox) return;
      okBox.textContent = msg;
      okBox.style.display = 'block';
    }

    function getParamMode(key) {
      var row = shell.querySelector('.re-prow[data-pkey="' + key + '"]');
      return row ? (row.dataset.mode || 'N') : 'N';
    }

    function updatePreview() {
      var pTitle  = document.getElementById('rePrevTitle');
      var pDesc   = document.getElementById('rePrevDesc');
      var pCat    = document.getElementById('rePrevCat');
      var pIcon   = document.getElementById('rePrevIcon');
      var pIcBox  = document.getElementById('rePrevIconBox');
      var pTarget = document.getElementById('rePrevTarget');
      var pParams = document.getElementById('rePrevParams');

      if (pTitle) pTitle.textContent = val('reName') || 'New Report Title';
      if (pDesc)  pDesc.textContent  = val('reDesc') || 'Report description preview appears here.';
      if (pCat)   pCat.textContent   = val('reTyp')  || 'GENERAL';
      if (pIcon)  pIcon.className    = 'fa ' + (elIconVal.value || 'fa-file-text-o');
      if (pIcBox) pIcBox.className   = 're-prev-icon re-c-' + (elColorVal.value || 'blue');
      if (pTarget) {
        pTarget.textContent = (elTargetVal.value === 'APEX_PAGE')
          ? ('Page ' + (val('rePageNo') || '?'))
          : 'External';
      }
      if (pParams) {
        pParams.innerHTML = '';
        PARAM_META.forEach(function (pm) {
          var mode = getParamMode(pm.key);
          if (mode !== 'N') {
            var sp = document.createElement('span');
            sp.className = 're-ptag' + (mode === 'R' ? ' is-req' : '');
            sp.textContent = pm.label + (mode === 'R' ? ' *' : '');
            pParams.appendChild(sp);
          }
        });
      }
    }

    // Target Type segmented toggle
    shell.querySelectorAll('#reTargetSeg .re-s2').forEach(function (btn) {
      btn.addEventListener('click', function () {
        shell.querySelectorAll('#reTargetSeg .re-s2').forEach(function (b) { b.classList.remove('is-active'); });
        btn.classList.add('is-active');
        elTargetVal.value = btn.dataset.val;
        var isApex = (btn.dataset.val === 'APEX_PAGE');
        document.getElementById('reApexBox').classList.toggle('is-hidden', !isApex);
        document.getElementById('reUrlBox').classList.toggle('is-hidden', isApex);
        updatePreview();
      });
    });

    // Open Mode segmented toggle
    shell.querySelectorAll('#reOpenSeg .re-s2').forEach(function (btn) {
      btn.addEventListener('click', function () {
        shell.querySelectorAll('#reOpenSeg .re-s2').forEach(function (b) { b.classList.remove('is-active'); });
        btn.classList.add('is-active');
        elOpenVal.value = btn.dataset.val;
      });
    });

    // External URL placeholder chips
    shell.querySelectorAll('.re-ph-chip').forEach(function (chip) {
      chip.addEventListener('click', function () {
        if (!elUrl) return;
        elUrl.value = elUrl.value + chip.dataset.tag;
        elUrl.focus();
      });
    });

    // Parameter 3-way toggles (Hidden / Optional / Required)
    shell.querySelectorAll('.re-seg3 .re-s3').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var seg = btn.closest('.re-seg3');
        var row = btn.closest('.re-prow');
        var box = row.querySelector('.re-prow-items');
        seg.querySelectorAll('.re-s3').forEach(function (b) { b.classList.remove('is-active'); });
        btn.classList.add('is-active');
        var mode = btn.dataset.val;
        row.dataset.mode = mode;
        row.classList.toggle('is-on', mode !== 'N');
        if (box) box.classList.toggle('is-hidden', mode === 'N');
        updatePreview();
      });
    });

    // Auto-Fill Item Names from Page No
    var btnAutoFill = document.getElementById('reAutoFillBtn');
    if (btnAutoFill) {
      btnAutoFill.addEventListener('click', function () {
        var pno = val('rePageNo');
        if (!pno) {
          showErr('Enter a Target APEX Page No first to auto-fill item names.');
          if (elPageNo) elPageNo.focus();
          return;
        }
        showErr('');
        PARAM_META.forEach(function (pm) {
          if (getParamMode(pm.key) !== 'N') {
            var i1 = document.getElementById(pm.item1);
            if (i1 && !i1.value.trim()) i1.value = 'P' + pno + '_' + pm.def1;
            if (pm.item2) {
              var i2 = document.getElementById(pm.item2);
              if (i2 && !i2.value.trim()) i2.value = 'P' + pno + '_' + pm.def2;
            }
          }
        });
        showOk('Auto-filled empty target item names with P' + pno + '_* prefix. Verify against your page items before saving.');
      });
    }

    // Group pill checkboxes
    shell.querySelectorAll('.re-grp-cb').forEach(function (cb) {
      cb.addEventListener('change', function () {
        cb.closest('.re-grp-chip').classList.toggle('is-on', cb.checked);
      });
    });

    // Color swatch picker
    shell.querySelectorAll('#reSwatches .re-swatch').forEach(function (sw) {
      sw.addEventListener('click', function () {
        shell.querySelectorAll('#reSwatches .re-swatch').forEach(function (s) { s.classList.remove('is-active'); });
        sw.classList.add('is-active');
        elColorVal.value = sw.dataset.color;
        updatePreview();
      });
    });

    // Icon picker
    shell.querySelectorAll('#reIcons .re-ic-btn').forEach(function (btn) {
      btn.addEventListener('click', function () {
        shell.querySelectorAll('#reIcons .re-ic-btn').forEach(function (b) { b.classList.remove('is-active'); });
        btn.classList.add('is-active');
        elIconVal.value = btn.dataset.icon;
        if (elIconCust) elIconCust.value = btn.dataset.icon;
        updatePreview();
      });
    });
    if (elIconCust) {
      elIconCust.addEventListener('input', function () {
        elIconVal.value = elIconCust.value.trim() || 'fa-file-text-o';
        updatePreview();
      });
    }

    // Live preview updates & smart Report Code suggestion for new reports
    [elName, elDesc, elTyp, elPageNo].forEach(function (el) {
      if (el) el.addEventListener('input', updatePreview);
      if (el) el.addEventListener('change', updatePreview);
    });
    if (elName && elCode && !elRepId.value) {
      elName.addEventListener('blur', function () {
        if (!elCode.value.trim() && elName.value.trim()) {
          elCode.value = elName.value.trim().toUpperCase().replace(/[^A-Z0-9]+/g, '_').replace(/^_|_$/g, '').substring(0, 36);
        }
      });
    }

    function buildPayload() {
      var groups = [];
      shell.querySelectorAll('.re-grp-cb:checked').forEach(function (cb) {
        groups.push(Number(cb.value));
      });
      return {
        reportId:        elRepId.value ? Number(elRepId.value) : null,
        reportCode:      val('reCode').toUpperCase(),
        reportName:      val('reName'),
        description:     val('reDesc'),
        repTyp:          val('reTyp') || 'GENERAL',
        sl:              val('reSl') ? Number(val('reSl')) : 100,
        status:          (elStatus && elStatus.checked) ? 'A' : 'I',
        showInDashboard: (elShowDash && elShowDash.checked) ? 'Y' : 'N',
        comId:           val('reComId') ? Number(val('reComId')) : null,
        iconClass:       elIconVal.value || 'fa-file-text-o',
        badgeColor:      elColorVal.value || 'blue',
        targetType:      elTargetVal.value || 'APEX_PAGE',
        pageNo:          val('rePageNo') ? Number(val('rePageNo')) : null,
        reportUrl:       val('reReportUrl'),
        openMode:        elOpenVal.value || 'PREVIEW',
        extraRequest:    val('reExtraReq'),
        useSingleDate:   getParamMode('sd'),
        useYearMonth:    getParamMode('ym'),
        useYear:         getParamMode('y'),
        useDateRange:    getParamMode('dr'),
        useYearRange:    getParamMode('yr'),
        useLocation:     getParamMode('loc'),
        useDepartment:   getParamMode('dept'),
        useEmployee:     getParamMode('emp'),
        useCategory:     getParamMode('cat'),
        itemSingleDate:  val('reItemSd').toUpperCase(),
        itemYearMonth:   val('reItemYm').toUpperCase(),
        itemYear:        val('reItemY').toUpperCase(),
        itemFromDate:    val('reItemFd').toUpperCase(),
        itemToDate:      val('reItemTd').toUpperCase(),
        itemFromYear:    val('reItemFy').toUpperCase(),
        itemToYear:      val('reItemTy').toUpperCase(),
        itemLocation:    val('reItemLoc').toUpperCase(),
        itemDepartment:  val('reItemDept').toUpperCase(),
        itemEmployee:    val('reItemEmp').toUpperCase(),
        itemCategory:    val('reItemCat').toUpperCase(),
        grantGroupIds:   groups
      };
    }

    function validateClient(p) {
      if (!p.reportName) { showErr('Report Name is required.'); elName.focus(); return false; }
      if (p.targetType === 'APEX_PAGE') {
        if (!p.pageNo) { showErr('Target APEX Page Number is required.'); elPageNo.focus(); return false; }
        for (var i = 0; i < PARAM_META.length; i++) {
          var pm = PARAM_META[i];
          if (getParamMode(pm.key) !== 'N') {
            if (!val(pm.item1)) {
              showErr('Please enter the Target APEX Item Name for ' + pm.label + ' (or click Auto-Fill).');
              document.getElementById(pm.item1).focus();
              return false;
            }
            if (pm.item2 && !val(pm.item2)) {
              showErr('Please enter both From and To Target Item Names for ' + pm.label + '.');
              document.getElementById(pm.item2).focus();
              return false;
            }
          }
        }
      } else if (!p.reportUrl) {
        showErr('Report URL is required for External / Jasper reports.'); elUrl.focus(); return false;
      }
      showErr('');
      return true;
    }

    function saveReport(afterAction) {
      var payload = buildPayload();
      if (!validateClient(payload)) return;

      var btns = [
        document.getElementById('reBtnSave'),
        document.getElementById('reBtnSaveBack'),
        document.getElementById('reBtnSaveNew')
      ];
      btns.forEach(function (b) { if (b) b.disabled = true; });

      apex.server.process('SAVE_REPORT', {
        p_clob_01: JSON.stringify(payload)
      }, {
        dataType: 'json',
        success: function (res) {
          btns.forEach(function (b) { if (b) b.disabled = false; });
          if (!res || !res.ok) {
            showErr((res && res.message) ? res.message : 'Unable to save report.');
            return;
          }
          if (res.reportId) elRepId.value = res.reportId;
          showOk(res.message || 'Report saved successfully.');

          if (afterAction === 'LIST') {
            setTimeout(function () { window.location.href = res.listUrl || val('reUrlList'); }, 450);
          } else if (afterAction === 'NEW') {
            setTimeout(function () { window.location.href = val('reUrlNew'); }, 450);
          } else if (res.isNew && res.editUrl) {
            setTimeout(function () { window.location.href = res.editUrl; }, 550);
          }
        },
        error: function () {
          btns.forEach(function (b) { if (b) b.disabled = false; });
          showErr('Server communication error while saving report.');
        }
      });
    }

    var bSave = document.getElementById('reBtnSave');
    var bBack = document.getElementById('reBtnSaveBack');
    var bNew  = document.getElementById('reBtnSaveNew');
    var bDel  = document.getElementById('reBtnDelete');

    if (bSave) bSave.addEventListener('click', function () { saveReport('STAY'); });
    if (bBack) bBack.addEventListener('click', function () { saveReport('LIST'); });
    if (bNew)  bNew.addEventListener('click',  function () { saveReport('NEW'); });

    if (bDel) {
      bDel.addEventListener('click', function () {
        if (!elRepId.value) return;
        if (!window.confirm('Delete report "' + val('reName') + '" and all its linked permissions?')) return;
        bDel.disabled = true;
        apex.server.process('DELETE_REPORT', { x01: elRepId.value }, {
          dataType: 'json',
          success: function (res) {
            if (!res || !res.ok) {
              bDel.disabled = false;
              showErr((res && res.message) ? res.message : 'Unable to delete report.');
              return;
            }
            window.location.href = res.listUrl || val('reUrlList');
          },
          error: function () {
            bDel.disabled = false;
            showErr('Server error while deleting report.');
          }
        });
      });
    }

    updatePreview();
  }

  return { init: init };
})();
