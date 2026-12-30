// Ce que voit quelqu'un qui scanne le QR avec l'appareil photo plutôt qu'avec
// l'app. La clé est derrière le « # » : le navigateur ne nous l'envoie pas.

const TEXTS = {
  fr: {
    title: "Onyx : connecter un appareil",
    heading: "Presque !",
    first: "Ce code se scanne depuis l’application Onyx, pas depuis l’appareil photo.",
    second: "Ouvrez <strong>Onyx</strong> sur un téléphone déjà connecté, puis <strong>Compte → Connecter un appareil</strong>.",
  },
  en: {
    title: "Onyx: connect a device",
    heading: "Almost there!",
    first: "This code has to be scanned from the Onyx app, not from the camera app.",
    second: "Open <strong>Onyx</strong> on a phone that is already signed in, then <strong>Account → Connect a device</strong>.",
  },
};

export function page(acceptLanguage: string): Response {
  const lang = acceptLanguage.trim().toLowerCase().startsWith("fr") ? "fr" : "en";
  const text = TEXTS[lang];
  const html = `<!doctype html>
<html lang="${lang}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${text.title}</title>
<style>
  body { margin:0; background:#0b0b0d; color:#f4f4f5; font-family:system-ui,sans-serif;
         display:flex; min-height:100vh; align-items:center; justify-content:center; }
  main { max-width:22rem; padding:2rem; text-align:center; line-height:1.55; }
  h1 { font-size:1.25rem; margin:0 0 1rem; }
  p { margin:0 0 .75rem; color:#a1a1aa; }
  strong { color:#f4f4f5; }
</style>
</head>
<body><main><h1>${text.heading}</h1><p>${text.first}</p><p>${text.second}</p></main></body>
</html>
`;
  return new Response(html, {
    headers: {
      "content-type": "text/html; charset=utf-8",
      "content-security-policy": "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'",
      "referrer-policy": "no-referrer",
      vary: "accept-language",
    },
  });
}
