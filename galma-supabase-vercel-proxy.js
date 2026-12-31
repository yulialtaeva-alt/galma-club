(function () {
  'use strict';
  if (!window.supabase || typeof window.supabase.createClient !== 'function') return;
  const originalCreateClient = window.supabase.createClient.bind(window.supabase);
  window.supabase.createClient = function (url, key, options) {
    let routedUrl = url;
    try {
      const parsed = new URL(url);
      if (parsed.hostname === 'xglxikkyjmbtyctybvfq.supabase.co') {
        routedUrl = window.location.origin + '/supabase';
      }
    } catch (error) {
      console.warn('Galma Supabase proxy URL was not changed:', error);
    }
    return originalCreateClient(routedUrl, key, options);
  };
})();
