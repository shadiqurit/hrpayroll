/* ============================================================================
 * Oracle APEX Page 1000 - Modern Report Calling Dashboard
 * Paste into: Page 1000 -> JavaScript -> Function and Global Variable Declaration
 * ============================================================================ */

window.HRReportDashboard = (function () {
  'use strict';

  var MONTHS = ['JAN','FEB','MAR','APR','MAY','JUN','JUL','AUG','SEP','OCT','NOV','DEC'];
  var keyHandlerBound = false;

  function isoToOracleDate(isoStr) {
    if (!isoStr || isoStr.indexOf('-') === -1) return '';
    var parts = isoStr.split('-');
    if (parts.length !== 3) return isoStr;
    var mIdx = parseInt(parts[1], 10) - 1;
    if (mIdx < 0 || mIdx > 11) return isoStr;
    return parts[2] + '-' + MONTHS[mIdx] + '-' + parts[0];
  }

  function formatIsoDate(d) {
    var m = String(d.getMonth() + 1).padStart(2, '0');
    var day = String(d.getDate()).padStart(2, '0');
    return d.getFullYear() + '-' + m + '-' + day;
  }

  function setFieldMode(fieldId, starId, mode) {
    var f = document.getElementById(fieldId);
    if (!f) return;
    if (mode === 'N' || !mode) {
      f.classList.add('is-hidden');
    } else {
      f.classList.remove('is-hidden');
    }
    if (starId) {
      var st = document.getElementById(starId);
      if (st) st.style.display = (mode === 'R') ? 'inline' : 'none';
    }
  }

  function init() {
    var shell = document.getElementById('rdShell');
    if (!shell || shell.dataset.rdInit === '1') return;
    shell.dataset.rdInit = '1';

    var cards       = Array.prototype.slice.call(shell.querySelectorAll('.rd-card'));
    var catSections = Array.prototype.slice.call(shell.querySelectorAll('.rd-cat-section'));
    var catPills    = Array.prototype.slice.call(shell.querySelectorAll('.rd-pill'));
    var searchInput = document.getElementById('rdSearch');
    var noMatchBox  = document.getElementById('rdNoMatch');
    var errorBox    = document.getElementById('rdErrorBox');

    var selCard     = null;
    var activeCat   = 'ALL';
    var lastFullUrl = '';
    var empCache    = [];

    var elSD   = document.getElementById('rdSingleDate');
    var elYM   = document.getElementById('rdYearMonth');
    var elFD   = document.getElementById('rdFromDate');
    var elTD   = document.getElementById('rdToDate');
    var elFY   = document.getElementById('rdFromYear');
    var elTY   = document.getElementById('rdToYear');
    var elLoc  = document.getElementById('rdLocation');
    var elDept = document.getElementById('rdDepartment');
    var elEmp  = document.getElementById('rdEmployee');
    var elEmpF = document.getElementById('rdEmpFilter');
    var elCat  = document.getElementById('rdCategory');

    var modal       = document.getElementById('rdModal');
    var modalTitle  = document.getElementById('rdModalTitle');
    var modalSub    = document.getElementById('rdModalSub');
    var modalFrame  = document.getElementById('rdModalFrame');
    var modalLoader = document.getElementById('rdModalLoader');

    function snapshotEmployees() {
      empCache = [];
      if (!elEmp) return;
      for (var i = 1; i < elEmp.options.length; i++) {
        empCache.push({ id: elEmp.options[i].value, name: elEmp.options[i].text });
      }
    }
    snapshotEmployees();

    function renderEmployees(filterText, keepVal) {
      if (!elEmp) return;
      var q = (filterText || '').trim().toLowerCase();
      var current = keepVal !== undefined ? keepVal : elEmp.value;
      elEmp.innerHTML = '<option value="">All Employees</option>';
      for (var i = 0; i < empCache.length; i++) {
        if (!q || empCache[i].name.toLowerCase().indexOf(q) !== -1) {
          var opt = document.createElement('option');
          opt.value = empCache[i].id;
          opt.textContent = empCache[i].name;
          if (String(empCache[i].id) === String(current)) opt.selected = true;
          elEmp.appendChild(opt);
        }
      }
    }

    function showError(msg) {
      if (!errorBox) return;
      if (!msg) {
        errorBox.style.display = 'none';
        errorBox.textContent = '';
      } else {
        errorBox.textContent = msg;
        errorBox.style.display = 'block';
      }
    }

    function selectCard(card) {
      if (!card) return;
      cards.forEach(function (c) { c.classList.remove('is-selected'); });
      card.classList.add('is-selected');
      selCard = card;
      showError('');

      document.getElementById('rdPanelCat').textContent =
        (card.dataset.catLabel || card.dataset.cat || 'REPORT') + (card.dataset.pageNo ? ' • PAGE ' + card.dataset.pageNo : '');
      document.getElementById('rdPanelTitle').textContent = card.dataset.name || '';
      document.getElementById('rdPanelDesc').textContent  = card.dataset.desc || '';

      var uSD   = card.dataset.useSd   || 'N';
      var uYM   = card.dataset.useYm   || 'N';
      var uDR   = card.dataset.useDr   || 'N';
      var uYR   = card.dataset.useYr   || 'N';
      var uLoc  = card.dataset.useLoc  || 'N';
      var uDept = card.dataset.useDept || 'N';
      var uEmp  = card.dataset.useEmp  || 'N';
      var uCat  = card.dataset.useCat  || 'N';

      setFieldMode('rdFieldSD',   'rdReqSD',   uSD);
      setFieldMode('rdFieldYM',   'rdReqYM',   uYM);
      setFieldMode('rdFieldDR',   'rdReqFD',   uDR);
      setFieldMode('rdFieldDR',   'rdReqTD',   uDR);
      setFieldMode('rdFieldYR',   'rdReqFY',   uYR);
      setFieldMode('rdFieldYR',   'rdReqTY',   uYR);
      setFieldMode('rdFieldLoc',  'rdReqLoc',  uLoc);
      setFieldMode('rdFieldDept', 'rdReqDept', uDept);
      setFieldMode('rdFieldEmp',  'rdReqEmp',  uEmp);
      setFieldMode('rdFieldCat',  'rdReqCat',  uCat);

      var anyVisible = (uSD !== 'N' || uYM !== 'N' || uDR !== 'N' || uYR !== 'N' || uLoc !== 'N' || uDept !== 'N' || uEmp !== 'N' || uCat !== 'N');
      document.getElementById('rdNoParams').style.display = anyVisible ? 'none' : 'block';
    }

    function applyCatalogFilter() {
      var q = (searchInput ? searchInput.value : '').trim().toLowerCase();
      var visibleCount = 0;
      cards.forEach(function (c) {
        var catOk = (activeCat === 'ALL')
                 || (activeCat === 'FAV' && c.dataset.fav === 'Y')
                 || (c.dataset.cat === activeCat);
        var txtOk = !q || (c.dataset.search || '').indexOf(q) !== -1;
        var show  = catOk && txtOk;
        c.style.display = show ? '' : 'none';
        if (show) visibleCount++;
      });
      catSections.forEach(function (sec) {
        var secCards = Array.prototype.slice.call(sec.querySelectorAll('.rd-card'));
        var secVisible = secCards.filter(function (c) { return c.style.display !== 'none'; }).length;
        sec.style.display = secVisible > 0 ? '' : 'none';
        var cntEl = sec.querySelector('.rd-cat-cnt');
        if (cntEl) cntEl.textContent = secVisible + (secVisible === 1 ? ' report' : ' reports');
      });
      if (noMatchBox) noMatchBox.style.display = (visibleCount === 0) ? 'block' : 'none';
    }

    function validateSelected() {
      if (!selCard) { showError('Please select a report card first.'); return false; }
      if (selCard.dataset.useSd === 'R' && (!elSD || !elSD.value)) {
        showError('Please select a Date.'); if (elSD) elSD.focus(); return false;
      }
      if (selCard.dataset.useYm === 'R' && !elYM.value) {
        showError('Please select a Year Month.'); elYM.focus(); return false;
      }
      if (selCard.dataset.useDr === 'R' && (!elFD.value || !elTD.value)) {
        showError('Please select both From Date and To Date.'); elFD.focus(); return false;
      }
      if (elFD.value && elTD.value && elTD.value < elFD.value) {
        showError('To Date cannot be earlier than From Date.'); elTD.focus(); return false;
      }
      if (selCard.dataset.useYr === 'R' && (!elFY.value || !elTY.value)) {
        showError('Please select both From Year and To Year.'); elFY.focus(); return false;
      }
      if (selCard.dataset.useLoc === 'R' && !elLoc.value) {
        showError('Please select a Location.'); elLoc.focus(); return false;
      }
      if (selCard.dataset.useDept === 'R' && !elDept.value) {
        showError('Please select a Department.'); elDept.focus(); return false;
      }
      if (selCard.dataset.useEmp === 'R' && !elEmp.value) {
        showError('Please select an Employee.'); elEmp.focus(); return false;
      }
      if (selCard.dataset.useCat === 'R' && !elCat.value) {
        showError('Please select a Request Category.'); elCat.focus(); return false;
      }
      showError('');
      return true;
    }

    function launchReport(forceMode) {
      if (!validateSelected()) return;
      var btnP = document.getElementById('rdBtnPreview');
      var btnN = document.getElementById('rdBtnNewTab');
      if (btnP) btnP.disabled = true;
      if (btnN) btnN.disabled = true;

      apex.server.process('RUN_REPORT', {
        x01: selCard.dataset.id,
        x02: isoToOracleDate(elFD ? elFD.value : ''),
        x03: isoToOracleDate(elTD ? elTD.value : ''),
        x04: elYM   ? elYM.value   : '',
        x05: elFY   ? elFY.value   : '',
        x06: elTY   ? elTY.value   : '',
        x07: elLoc  ? elLoc.value  : '',
        x08: elDept ? elDept.value : '',
        x09: elEmp  ? elEmp.value  : '',
        x10: elCat  ? elCat.value  : '',
        f01: [ isoToOracleDate(elSD ? elSD.value : '') ]
      }, {
        dataType: 'json',
        success: function (res) {
          if (btnP) btnP.disabled = false;
          if (btnN) btnN.disabled = false;
          if (!res || !res.ok) {
            showError((res && res.message) ? res.message : 'Unable to launch report.');
            return;
          }
          lastFullUrl = res.fullUrl || res.previewUrl;
          var mode = forceMode || res.openMode || 'PREVIEW';
          if (mode === 'NEW_TAB') {
            window.open(lastFullUrl, '_blank');
          } else if (mode === 'SAME_TAB') {
            window.location.href = lastFullUrl;
          } else {
            modalTitle.textContent = res.reportName || selCard.dataset.name;
            modalSub.textContent   = res.paramSummary || 'Default Parameters';
            modalLoader.style.display = 'flex';
            modal.classList.add('is-open');
            modalFrame.src = res.previewUrl || lastFullUrl;
          }
        },
        error: function () {
          if (btnP) btnP.disabled = false;
          if (btnN) btnN.disabled = false;
          showError('Server communication error while generating report URL.');
        }
      });
    }

    function refreshCascadingFilters(changedSource) {
      apex.server.process('GET_FILTER_OPTIONS', {
        x01: elLoc ? elLoc.value : '',
        x02: (changedSource === 'LOC') ? '' : (elDept ? elDept.value : '')
      }, {
        dataType: 'json',
        success: function (res) {
          if (!res || !res.ok) return;
          if (changedSource === 'LOC' && elDept && Array.isArray(res.departments)) {
            var prevDept = elDept.value;
            elDept.innerHTML = '<option value="">All Departments</option>';
            res.departments.forEach(function (d) {
              var opt = document.createElement('option');
              opt.value = d.id;
              opt.textContent = d.name;
              if (String(d.id) === String(prevDept)) opt.selected = true;
              elDept.appendChild(opt);
            });
          }
          if (Array.isArray(res.employees)) {
            empCache = res.employees;
            renderEmployees(elEmpF ? elEmpF.value : '', elEmp ? elEmp.value : '');
          }
        }
      });
    }

    // Card click, double-click & keyboard selection
    cards.forEach(function (card) {
      card.addEventListener('click', function (e) {
        if (e.target.closest('.rd-fav-btn')) return;
        selectCard(card);
      });
      card.addEventListener('dblclick', function (e) {
        if (e.target.closest('.rd-fav-btn')) return;
        selectCard(card);
        launchReport(null);
      });
      card.addEventListener('keydown', function (e) {
        if (e.key === 'Enter' || e.key === ' ') {
          e.preventDefault();
          selectCard(card);
        }
      });
    });

    // Favorite star toggle
    shell.querySelectorAll('.rd-fav-btn').forEach(function (btn) {
      btn.addEventListener('click', function (e) {
        e.stopPropagation();
        var repId = btn.dataset.favId;
        apex.server.process('TOGGLE_FAVORITE', { x01: repId }, {
          dataType: 'json',
          success: function (res) {
            if (!res || !res.ok) return;
            var card = btn.closest('.rd-card');
            var icon = btn.querySelector('.fa');
            if (res.favorited) {
              btn.classList.add('is-fav');
              card.dataset.fav = 'Y';
              if (icon) { icon.classList.remove('fa-star-o'); icon.classList.add('fa-star'); }
            } else {
              btn.classList.remove('is-fav');
              card.dataset.fav = 'N';
              if (icon) { icon.classList.remove('fa-star'); icon.classList.add('fa-star-o'); }
            }
            var favTotal = cards.filter(function (c) { return c.dataset.fav === 'Y'; }).length;
            var kpiFav   = document.getElementById('rdKpiFav');
            var pillFav  = document.getElementById('rdPillFavCnt');
            if (kpiFav)  kpiFav.textContent  = favTotal;
            if (pillFav) pillFav.textContent = favTotal;
            if (activeCat === 'FAV') applyCatalogFilter();
          }
        });
      });
    });

    // Recent chip click
    shell.querySelectorAll('.rd-recent-chip').forEach(function (chip) {
      chip.addEventListener('click', function () {
        var target = cards.find(function (c) { return c.dataset.id === chip.dataset.recentId; });
        if (target) {
          if (target.style.display === 'none') {
            activeCat = 'ALL';
            catPills.forEach(function (p) { p.classList.toggle('is-active', p.dataset.cat === 'ALL'); });
            if (searchInput) searchInput.value = '';
            applyCatalogFilter();
          }
          selectCard(target);
          target.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
        }
      });
    });

    // Category pill click
    catPills.forEach(function (pill) {
      pill.addEventListener('click', function () {
        catPills.forEach(function (p) { p.classList.remove('is-active'); });
        pill.classList.add('is-active');
        activeCat = pill.dataset.cat;
        applyCatalogFilter();
      });
    });

    // Live search & keyboard shortcuts ('/' to search, 'Escape' to close modal)
    if (searchInput) {
      searchInput.addEventListener('input', applyCatalogFilter);
    }
    if (!keyHandlerBound) {
      keyHandlerBound = true;
      document.addEventListener('keydown', function (e) {
        var activeSearch = document.getElementById('rdSearch');
        var activeModal  = document.getElementById('rdModal');
        var activeFrame  = document.getElementById('rdModalFrame');
        if (e.key === '/' && activeSearch && document.activeElement.tagName !== 'INPUT' && document.activeElement.tagName !== 'SELECT') {
          e.preventDefault();
          activeSearch.focus();
        } else if (e.key === 'Escape' && activeModal && activeModal.classList.contains('is-open')) {
          activeModal.classList.remove('is-open');
          if (activeFrame) activeFrame.src = 'about:blank';
        }
      });
    }

    // Date range presets
    shell.querySelectorAll('.rd-preset-btn').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var now = new Date();
        var preset = btn.dataset.preset;
        if (preset === 'SD_TODAY') {
          if (elSD) elSD.value = formatIsoDate(now);
        } else if (preset === 'SD_YESTERDAY') {
          var yest = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1);
          if (elSD) elSD.value = formatIsoDate(yest);
        } else if (preset === 'SD_CLEAR') {
          if (elSD) elSD.value = '';
        } else if (preset === 'THIS_MONTH') {
          elFD.value = formatIsoDate(new Date(now.getFullYear(), now.getMonth(), 1));
          elTD.value = formatIsoDate(now);
        } else if (preset === 'LAST_MONTH') {
          elFD.value = formatIsoDate(new Date(now.getFullYear(), now.getMonth() - 1, 1));
          elTD.value = formatIsoDate(new Date(now.getFullYear(), now.getMonth(), 0));
        } else if (preset === 'THIS_YEAR') {
          elFD.value = formatIsoDate(new Date(now.getFullYear(), 0, 1));
          elTD.value = formatIsoDate(now);
        } else {
          elFD.value = '';
          elTD.value = '';
        }
      });
    });

    // Cascading filters & Employee quick filter
    if (elLoc)  elLoc.addEventListener('change', function () { refreshCascadingFilters('LOC'); });
    if (elDept) elDept.addEventListener('change', function () { refreshCascadingFilters('DEPT'); });
    if (elEmpF) elEmpF.addEventListener('input', function () { renderEmployees(elEmpF.value); });

    // Launch & Reset buttons
    var btnPreview = document.getElementById('rdBtnPreview');
    var btnNewTab  = document.getElementById('rdBtnNewTab');
    var btnReset   = document.getElementById('rdBtnReset');
    if (btnPreview) btnPreview.addEventListener('click', function () { launchReport('PREVIEW'); });
    if (btnNewTab)  btnNewTab.addEventListener('click',  function () { launchReport('NEW_TAB'); });
    if (btnReset) {
      btnReset.addEventListener('click', function () {
        if (elSD)   elSD.value = formatIsoDate(new Date());
        if (elFD)   elFD.value = '';
        if (elTD)   elTD.value = '';
        if (elFY)   elFY.value = '';
        if (elTY)   elTY.value = '';
        if (elLoc)  elLoc.value = '';
        if (elDept) elDept.value = '';
        if (elEmpF) elEmpF.value = '';
        if (elEmp)  elEmp.value = '';
        if (elCat)  elCat.value = '';
        refreshCascadingFilters('LOC');
        showError('');
      });
    }

    // Modal controls
    if (modalFrame) {
      modalFrame.addEventListener('load', function () {
        if (modalLoader) modalLoader.style.display = 'none';
      });
    }
    var btnClose  = document.getElementById('rdModalClose');
    var btnPopout = document.getElementById('rdModalPopout');
    var btnPrint  = document.getElementById('rdModalPrint');
    if (btnClose) {
      btnClose.addEventListener('click', function () {
        modal.classList.remove('is-open');
        modalFrame.src = 'about:blank';
      });
    }
    if (btnPopout) {
      btnPopout.addEventListener('click', function () {
        if (lastFullUrl) window.open(lastFullUrl, '_blank');
      });
    }
    if (btnPrint) {
      btnPrint.addEventListener('click', function () {
        try {
          var doc = modalFrame.contentDocument || modalFrame.contentWindow.document;
          var target = doc.getElementById('divToPrint');
          if (target) {
            var w = window.open('', '_blank');
            w.document.open();
            w.document.write('<!DOCTYPE html><html><head><title>' + modalTitle.textContent + '</title></head><body>' + target.innerHTML + '</body></html>');
            w.document.close();
            w.focus();
            setTimeout(function () { w.print(); }, 250);
          } else {
            modalFrame.contentWindow.print();
          }
        } catch (err) {
          if (lastFullUrl) window.open(lastFullUrl, '_blank');
        }
      });
    }

    // Auto-select first report card on load
    if (cards.length > 0) {
      selectCard(cards[0]);
    }
  }

  return {
    init: init
  };
})();
