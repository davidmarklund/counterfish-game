// Cloudflare-workern counterfish gör två saker. Läggs ut med npx wrangler deploy i mappen worker/.
//
// 1. Visar webbversionen av spelet på https://counterfish.app/ (www.counterfish.app skickas dit).
//    Filerna ligger i R2-hinken counterfish och läses därifrån, eftersom index.wasm (ungefär 40 MB) är för
//    stor för Cloudflares vanliga statiska filer (högst 25 MiB per fil). / ger web/index.html,
//    /counterfish.zip och /version.json ligger i hinkens rot och allt annat (/index.js osv.) i web/.
//    Det som laddas upp till hinken syns alltså direkt här.
//
// 2. Håller reda på var spelservern finns, så att spelet kan hitta den utan att någon skriver in en
//    IP-adress. Det finns bara en server.
//
//   POST /server   servern hör av sig en gång i minuten. Huvudet X-Server-Key måste vara hemligheten
//                  SERVER_KEY (npx wrangler secret put SERVER_KEY). Kroppen: { port, players, address? }.
//                  Workern sparar IP-adressen som anropet kom ifrån, så servern behöver inte känna till
//                  sin publika adress. Med address (t.ex. wss://spel.exempel.se) används den i stället.
//   GET  /server   spelet frågar: { online, address, players }. Har servern inte hört av sig på tolv minuter
//                  räknas den som avstängd.
//
// Läget ligger i KV-lagringen SERVER under nyckeln "server".

// KV tillåter 1 000 skrivningar per dygn gratis. Servern hör av sig varje minut, men läget skrivs bara var
// tionde minut, om inte adressen ändrats eller antalet spelare ändrats (då högst varannan minut, alltså högst
// 720 skrivningar per dygn). Hörs servern inte av på tolv minuter räknas den som avstängd.
const REWRITE_MS = 10 * 60_000;
const PLAYERS_MS = 2 * 60_000;
const STALE_MS = 12 * 60_000;
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, X-Server-Key",
};

const json = (body, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store", ...CORS },
  });

/** Jämför två strängar utan att tiden avslöjar hur många tecken som stämde. */
function same(a, b) {
  if (typeof a !== "string" || typeof b !== "string" || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

const SITE = "counterfish.app";
// Filer som ligger i hinkens rot i stället för i web/.
const ROOT_FILES = new Set(["counterfish.zip", "version.json"]);
// Om en fil laddats upp utan --content-type.
const TYPES = {
  html: "text/html; charset=utf-8",
  js: "application/javascript",
  wasm: "application/wasm",
  png: "image/png",
  json: "application/json",
  zip: "application/zip",
};

const text = (body, status, extra = {}) =>
  new Response(body, { status, headers: { "Content-Type": "text/plain; charset=utf-8", ...extra } });

/** Webbversionen och nedladdningen, lästa ur R2-hinken. Klarar If-None-Match och If-Modified-Since (304)
 *  och Range (206). */
async function site(request, env, url) {
  // www och http skickas till https://counterfish.app/ med samma sökväg.
  if (url.hostname === `www.${SITE}` || (url.hostname === SITE && url.protocol === "http:")) {
    url.hostname = SITE;
    url.protocol = "https:";
    return Response.redirect(url.toString(), 301);
  }
  if (request.method !== "GET" && request.method !== "HEAD") return text("fel metod", 405, { Allow: "GET, HEAD" });

  let name;
  try {
    name = decodeURIComponent(url.pathname.slice(1));
  } catch {
    return text("finns inte", 404);
  }
  const key = name === "" ? "web/index.html" : ROOT_FILES.has(name) ? name : `web/${name}`;

  let object;
  if (request.method === "HEAD") {
    object = await env.FILES.head(key);
  } else {
    try {
      object = await env.FILES.get(key, { onlyIf: request.headers, range: request.headers });
    } catch {
      // Ett Range-huvud utanför filen, eller villkor (If-None-Match osv.) som R2 inte kan tolka.
      if (request.headers.has("Range")) return text("ogiltigt intervall", 416);
      object = await env.FILES.get(key);
    }
  }
  if (!object) return text("finns inte", 404);

  const headers = new Headers();
  object.writeHttpMetadata(headers);
  headers.set("ETag", object.httpEtag);
  // Cloudflare tar bort ETag på html-svar, så index.html känns igen med If-Modified-Since i stället.
  headers.set("Last-Modified", object.uploaded.toUTCString());
  headers.set("Accept-Ranges", "bytes");
  headers.set("X-Content-Type-Options", "nosniff");
  if (!headers.has("Content-Type")) {
    headers.set("Content-Type", TYPES[key.slice(key.lastIndexOf(".") + 1)] || "application/octet-stream");
  }

  if (request.method === "HEAD") {
    headers.set("Content-Length", String(object.size));
    return new Response(null, { headers });
  }
  if (!object.body) {
    // Villkoret stoppade läsningen: oftast If-None-Match, alltså att webbläsaren redan har filen.
    const failed = request.headers.has("If-Match") || request.headers.has("If-Unmodified-Since");
    return new Response(null, { status: failed ? 412 : 304, headers });
  }
  if (request.headers.has("Range") && object.range) {
    const r = object.range;
    const last = object.size - 1;
    const start = r.suffix !== undefined ? Math.max(0, object.size - r.suffix) : r.offset ?? 0;
    const end = r.suffix === undefined && r.length !== undefined ? Math.min(start + r.length - 1, last) : last;
    if (start > end) {
      await object.body.cancel();
      return text("ogiltigt intervall", 416, { "Content-Range": `bytes */${object.size}` });
    }
    headers.set("Content-Range", `bytes ${start}-${end}/${object.size}`);
    return new Response(object.body, { status: 206, headers });
  }
  return new Response(object.body, { headers });
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname !== "/server") return site(request, env, url);
    if (request.method === "OPTIONS") return new Response(null, { headers: CORS });

    if (request.method === "POST") {
      if (!env.SERVER_KEY || !same(request.headers.get("X-Server-Key") || "", env.SERVER_KEY)) {
        return json({ error: "fel nyckel" }, 403);
      }
      let body;
      try {
        body = await request.json();
      } catch {
        return json({ error: "ogiltig kropp" }, 400);
      }
      const port = Number(body.port);
      const players = Number(body.players) || 0;
      if (!Number.isInteger(port) || port < 1 || port > 65535) return json({ error: "ogiltig port" }, 400);
      let address = typeof body.address === "string" ? body.address.trim().slice(0, 200) : "";
      if (address && !/^wss?:\/\/[^\s]+$/i.test(address)) return json({ error: "ogiltig adress" }, 400);
      if (!address) {
        const ip = request.headers.get("CF-Connecting-IP") || "";
        address = `ws://${ip.includes(":") ? `[${ip}]` : ip}:${port}`;
      }
      const state = { address, players: Math.max(0, Math.min(players, 64)), t: Date.now() };
      const raw = await env.SERVER.get("server");
      const old = raw ? JSON.parse(raw) : null;
      const age = old ? state.t - old.t : Infinity;
      const write = !old || old.address !== state.address || age > REWRITE_MS ||
        (old.players !== state.players && age > PLAYERS_MS);
      if (write) await env.SERVER.put("server", JSON.stringify(state));
      return json({ ok: true, address });
    }

    if (request.method === "GET") {
      const raw = await env.SERVER.get("server");
      const state = raw ? JSON.parse(raw) : null;
      if (!state || Date.now() - state.t > STALE_MS) return json({ online: false });
      return json({ online: true, address: state.address, players: state.players });
    }

    return json({ error: "fel metod" }, 405);
  },
};
