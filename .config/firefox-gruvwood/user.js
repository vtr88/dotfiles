/*
 * Firefox ESR enxuto para este desktop.
 *
 * Objetivos:
 * - preservar logins, historico, DRM, WebGL e aceleracao de hardware;
 * - restaurar a sessao sem carregar todas as abas de uma vez;
 * - reduzir trabalho em segundo plano sem sacrificar compatibilidade;
 * - manter apenas preferencias pequenas, documentadas e faceis de reverter.
 */

/* Interface Gruvwood e compacta. */
user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);
user_pref("browser.compactmode.show", true);
user_pref("browser.uidensity", 1);

/* Inicio, sessao e abas. */
user_pref("browser.startup.page", 3);
user_pref("browser.startup.homepage", "about:blank");
user_pref("browser.newtabpage.enabled", false);
user_pref("browser.newtab.preload", false);
user_pref("browser.sessionstore.restore_on_demand", true);
user_pref("browser.sessionstore.restore_tabs_lazily", true);
user_pref("browser.tabs.unloadOnLowMemory", true);
user_pref("browser.tabs.hoverPreview.enabled", false);
user_pref("browser.tabs.hoverPreview.showThumbnails", false);

/* Nada de estudos, descoberta ou telemetria. */
user_pref("app.shield.optoutstudies.enabled", false);
user_pref("browser.discovery.enabled", false);
user_pref("datareporting.healthreport.uploadEnabled", false);
user_pref("datareporting.policy.dataSubmissionEnabled", false);
user_pref("datareporting.usage.uploadEnabled", false);
user_pref("toolkit.telemetry.archive.enabled", false);
user_pref("toolkit.telemetry.enabled", false);
user_pref("toolkit.telemetry.unified", false);

/* Remover superficies promocionais que nao usamos. */
user_pref("browser.ml.chat.enabled", false);
user_pref("browser.preferences.moreFromMozilla", false);
user_pref("browser.newtabpage.activity-stream.showSponsored", false);
user_pref("browser.newtabpage.activity-stream.showSponsoredTopSites", false);
user_pref("extensions.pocket.enabled", false);
