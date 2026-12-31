// index.html sets <html lang> from ?lang= or the browser language before the modules load.
export const lang = () => (globalThis.document?.documentElement?.lang === "ja" ? "ja" : "en");
export const tr = (en, ja) => (lang() === "ja" ? ja : en);
