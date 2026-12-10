// Cloudflare-workern counterfish: håller reda på var spelservern finns, så att spelet kan hitta den
// utan att någon skriver in en IP-adress. Det finns bara en server.
// Läggs ut med npx wrangler deploy i mappen worker/.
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

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (request.method === "OPTIONS") return new Response(null, { headers: CORS });
    if (url.pathname !== "/server") return json({ error: "finns inte" }, 404);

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
