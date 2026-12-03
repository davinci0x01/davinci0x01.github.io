// analytics.js — Google tag for the live site (container GTM-52W75NXH → Google Analytics 4 stream G-KXV9KLQ57W).
// Same as the snippet Google gives, loaded from one file so every page shares it.
// Any host other than the live site (local preview) loads nothing.
(function () {
  var ID = 'GTM-52W75NXH';
  if (location.hostname !== 'davinci0x01.github.io') return;
  window.dataLayer = window.dataLayer || [];
  window.gtag = function () { window.dataLayer.push(arguments); };
  window.gtag('js', new Date());
  var s = document.createElement('script');
  s.async = true;
  s.src = 'https://www.googletagmanager.com/gtm.js?id=' + ID;
  document.head.appendChild(s);
})();
