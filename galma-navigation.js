/* Galma club navigation — isolated from the main application script. */
(function () {
  'use strict';

  const TAB_IDS = ['tabHall', 'tabTour', 'tabChamp', 'tabAnnual', 'tabLounge'];
  const NAV_IDS = ['navHall', 'navTour', 'navChamp', 'navLounge'];

  function byId(id) {
    return document.getElementById(id);
  }

  function safeHide(id) {
    const el = byId(id);
    if (!el) return;
    el.classList.add('hidden');
    // Inline important display prevents legacy ID-specific layout rules
    // from making an inactive tab visible again.
    el.style.setProperty('display', 'none', 'important');
  }

  function safeShow(id) {
    const el = byId(id);
    if (!el) {
      console.warn('[Galma navigation] Missing section:', id);
      return false;
    }
    el.style.removeProperty('display');
    el.classList.remove('hidden');
    if (el.classList.contains('modal-bg')) {
      el.style.setProperty('position', 'fixed');
      el.style.setProperty('inset', '0');
      el.style.setProperty('display', 'flex', 'important');
    }
    return true;
  }

  const CLUB_MODAL_IDS = ['mGazette', 'mLeagues', 'mChallenges', 'mExpressSchedule'];

  function closeClubModals() {
    CLUB_MODAL_IDS.forEach(safeHide);
  }

  function goTab(tab) {
    if (!TAB_IDS.includes('tab' + tab.charAt(0).toUpperCase() + tab.slice(1))) {
      console.warn('[Galma navigation] Unknown tab:', tab);
      return;
    }

    if (typeof toggleMenu === 'function') toggleMenu(false);
    TAB_IDS.forEach(safeHide);
    NAV_IDS.forEach(function (id) {
      const el = byId(id);
      if (el) el.classList.remove('active');
    });

    const targetId = {
      hall: 'tabHall',
      tour: 'tabTour',
      champ: 'tabChamp',
      annual: 'tabAnnual',
      lounge: 'tabLounge'
    }[tab];

    if (!safeShow(targetId)) return;

    const navId = {
      hall: 'navHall',
      tour: 'navTour',
      champ: 'navChamp',
      annual: 'navTour',
      lounge: 'navLounge'
    }[tab];
    const nav = navId && byId(navId);
    if (nav) nav.classList.add('active');

    if (tab === 'hall' && typeof drawHall === 'function') drawHall();
    if (tab === 'lounge') {
      try {
        if (typeof isGuest !== 'undefined' && isGuest) {
          localStorage.setItem(lobbySeenStorageKey(), String(lMsgs.length));
        } else if (window.galmaMarkLobbyRead) {
          window.galmaMarkLobbyRead();
        }
      } catch (error) {
        console.warn('[Galma navigation] Could not mark lounge messages as read:', error);
      }
      if (typeof updateLobbyUnreadBadge === 'function') updateLobbyUnreadBadge();
      if (typeof drawLobbyMessages === 'function') drawLobbyMessages();
    }
  }

  function openClubSection(section) {
    // Club information windows always open over the hall, never inside the
    // tournament page. The tournament page remains its own separate tab.
    if (section === 'tournaments') {
      closeClubModals();
      goTab('tour');
      return;
    }

    goTab('hall');
    closeClubModals();

    switch (section) {
      case 'leagues':
        if (typeof renderLeagueRules === 'function') renderLeagueRules();
        safeShow('mLeagues');
        break;
      case 'top':
        if (typeof openTop === 'function') openTop();
        else safeShow('mTop');
        break;
      case 'challenges':
        if (typeof window.openLeagueChallenges === 'function') window.openLeagueChallenges();
        else safeShow('mChallenges');
        break;
      case 'news':
        if (typeof window.openGazetteReading === 'function') window.openGazetteReading();
        else safeShow('mGazette');
        break;
      case 'calendar':
        safeShow('mExpressSchedule');
        break;
      default:
        console.warn('[Galma navigation] Unknown club section:', section);
    }
  }

  window.goTab = goTab;
  window.galmaOpenClubSection = openClubSection;
})();
