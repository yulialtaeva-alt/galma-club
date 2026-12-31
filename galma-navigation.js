/* Galma club navigation — isolated from the main application script. */
(function () {
  'use strict';

  const api = window.GalmaNavigationAPI;
  if (!api) {
    console.error('[Galma navigation] Public application API is unavailable.');
    return;
  }

  const TAB_IDS = ['tabHall', 'tabTour', 'tabChamp', 'tabAnnual', 'tabLounge'];
  const NAV_IDS = ['navHall', 'navTour', 'navChamp', 'navLounge'];
  const CLUB_MODAL_IDS = ['mGazette', 'mLeagues', 'mChallenges', 'mExpressSchedule'];

  function byId(id) {
    return document.getElementById(id);
  }

  function safeHide(id) {
    if (byId(id)) api.hide(id);
  }

  function safeShow(id) {
    if (!byId(id)) {
      console.warn('[Galma navigation] Missing section:', id);
      return false;
    }
    api.show(id);
    return true;
  }

  function closeClubModals() {
    CLUB_MODAL_IDS.forEach(safeHide);
  }

  function goTab(tab) {
    const targetId = {
      hall: 'tabHall',
      tour: 'tabTour',
      champ: 'tabChamp',
      annual: 'tabAnnual',
      lounge: 'tabLounge'
    }[tab];

    if (!targetId || !TAB_IDS.includes(targetId)) {
      console.warn('[Galma navigation] Unknown tab:', tab);
      return;
    }

    api.toggleMenu(false);
    TAB_IDS.forEach(safeHide);
    NAV_IDS.forEach(function (id) {
      const el = byId(id);
      if (el) el.classList.remove('active');
    });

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

    if (tab === 'hall') api.drawHall();
    if (tab === 'lounge') {
      try {
        api.markLobbyRead();
      } catch (error) {
        console.warn('[Galma navigation] Could not mark lounge messages as read:', error);
      }
      api.updateLobbyUnreadBadge();
      api.drawLobbyMessages();
    }
  }

  function openClubSection(section) {
    if (section === 'tournaments') {
      closeClubModals();
      goTab('tour');
      return;
    }

    goTab('hall');
    closeClubModals();

    switch (section) {
      case 'leagues':
        api.renderLeagueRules();
        safeShow('mLeagues');
        break;
      case 'top':
        api.openTop();
        break;
      case 'challenges':
        api.openChallenges();
        break;
      case 'news':
        api.openGazette();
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
