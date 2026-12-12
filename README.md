# Counterfish

FPS i Godot 4 som efterliknar rörelserna och vapnen i Counter-Strike 1.6. Allt (banor, vapen, ljud, menyer) byggs i kod. Det finns inga bilder eller modeller från andra spel.

Spelet finns som exe för Windows och som webbversion. Webbversionen spelas på https://counterfish.app/. Båda laddas upp till Cloudflare R2. Exe:n uppdaterar sig själv när det finns en ny version.

## Köra projektet

Öppna `project.godot` i Godot 4.7.2 och tryck F5.

| Tangent | Gör |
|---|---|
| WASD | gå |
| Mellanslag | hoppa |
| Ctrl (C i webbläsaren) | ducka |
| Shift | gå tyst |
| Vänster / höger musknapp | skjut / knivens stick |
| R | ladda om |
| 1 / 2 / 3 / Q | AK-47 / Glock / kniv / förra vapnet |
| G | släpp vapnet |
| T | spraya |
| Tab | poängtavla |
| Esc | meny |
| F3 | grafiknivå |
| F11 | helskärm |

Självtest: `godot --path . -- --selftest`, som ska sluta med `KLART, fel: 0`.

## Bygga

- Exe: exportera "Windows Desktop" i Godot till `release/`.
- Webb: `./export_web.sh`. Skriptet exporterar till `release/web` och rättar `index.js` så att det går snabbare i webbläsaren. Exportera inte webbversionen direkt från Godot.

## Släppa en ny version

1. Höj `config/version` i `project.godot` och kör självtestet.
2. Committa och pusha till main. GitHub bygger serveravbildningen, och servern hämtar den inom fem minuter.
3. Exportera exe:n till `release/counterfish.exe`, zippa den till `release/counterfish.zip` och kör `./export_web.sh`.
4. Signera: `godot --headless --path . -s tools/sign_update.gd -- "Vad som är nytt."`. Det skriver `release/version.json`.
5. Vänta tills servern kör den nya versionen. En ny klient släpps då in: `godot --headless --path . -- --join=wss://game.flashfish.app` skriver `NÄT: med på servern`. En gammal server svarar i stället `rpc node checksum failed` om nätverksanropen har ändrats.
6. Ladda upp till R2 i bucketen `counterfish` med `npx wrangler r2 object put counterfish/<namn> --file <fil> --remote` (i `release/`): de webbfiler som ändrats under `web/`, sedan `counterfish.zip` och sist `version.json`. Webbfilerna och `version.json` laddas upp med `--cache-control no-cache`.

Nya eller borttagna `@rpc`-funktioner gör att gamla klienter inte kan prata med den nya servern och tvärtom. Därför byts servern först och klienterna laddas upp direkt efter.

### Webbadressen

Workern `counterfish` (mappen `worker/`) visar webbversionen på https://counterfish.app/ och läser filerna direkt ur R2, så det som laddas upp syns där med en gång. `/` är `web/index.html`, `/counterfish.zip` och `/version.json` ligger i bucketens rot och allt annat i `web/`. www.counterfish.app och http skickas vidare till https://counterfish.app/. Ändras workern läggs den ut med `npx wrangler deploy` i `worker/`.

Workern sitter på routes för `counterfish.app/*` och `www.counterfish.app/*`. De gamla DNS-posterna för de två namnen finns kvar men används inte, eftersom workern svarar själv. De måste dock vara proxade (orange moln) i Cloudflare för att trafiken ska nå workern. MX-posten för e-post rörs inte.

Exe:n och nedladdningsrutan hämtar fortfarande `version.json` och zipen från R2-adressen `pub-….r2.dev`, eftersom exe-filer som redan finns ute frågar där och zipen måste ligga bredvid `version.json`. Bucketen har därför en CORS-regel som låter https://counterfish.app läsa filerna (`npx wrangler r2 bucket cors list counterfish`).

### Signerade uppdateringar

Exe:n installerar bara en uppdatering om `version.json` är signerad med den hemliga nyckeln och zipen stämmer med kontrollsumman och storleken i den. Zipen måste dessutom ligga bredvid `version.json`. Den offentliga nyckeln står i `update.gd`.

Den hemliga nyckeln skapades en gång med `tools/update_key.gd` och ligger i `%USERPROFILE%\.counterfish\counterfish_update.key`, utanför projektet. Den får aldrig hamna i git, R2 eller en molnmapp. Spara en säkerhetskopia. Försvinner nyckeln godtar spelet inga fler uppdateringar, och alla får ladda ner nästa version för hand.

## Spela online

Det finns en server som alla hamnar på. Den tar emot spelarna över WebSocket på TCP-port 27015. I menyn trycker man SPELA ONLINE.

Servern talar en gång i minuten om för Cloudflare-workern `counterfish` (mappen `worker/`) var den finns, och spelet frågar workern på `counterfish.marklund-david.workers.dev/server`. Under knappen står om servern är igång och hur många som spelar. Servern behöver miljövariabeln `COUNTERFISH_KEY`, samma nyckel som workerns hemlighet `SERVER_KEY`. Workern sparar IP-adressen som servern hör av sig från. Står servern bakom en tunnel eller domän sätts adressen i stället med `COUNTERFISH_ADDRESS=wss://...`.

För test går det fortfarande att ansluta direkt med `--join=adress` (på webben `?join=adress`).

Exe-spelare kan ansluta direkt till en IP-adress. Webbversionen ligger på https och kan därför bara ansluta till en säker adress (`wss://` eller `https://`). Det kräver en domän med certifikat eller en Cloudflare-tunnel framför servern.

### Servern med Docker

Varje push till `main` bygger en ny serverversion på GitHub. Den läggs på `ghcr.io/davidmarklund/counterfish-server` för både vanliga datorer och ARM. En push som bara ändrar `worker/`, `.md`-filer, `export_presets.cfg` eller `export_web.sh` bygger ingenting (`paths-ignore` i `.github/workflows/server.yml`), så servern startas inte om i onödan. Bygget kan också startas för hand under Actions på GitHub.

På servern, i en mapp med `docker-compose.yml` från det här repot och en fil `server.env` med raden `COUNTERFISH_KEY=...`:

```
docker compose up -d
```

Öppna sedan TCP-port 27015 i routern och brandväggen mot servern.

Compose-filen startar också en uppdaterare. Den kollar var femte minut om det finns en ny serverversion och startar i så fall om servern med den. Efter en push är servern alltså uppdaterad inom några minuter.

Om avbildningen på ghcr.io är privat måste servern logga in en gång med `docker login ghcr.io`, med ett GitHub-token som har behörigheten `read:packages`. Uppdateraren behöver då också inloggningen; se kommentaren i `docker-compose.yml`.

Bygga och köra lokalt utan GitHub:

```
docker build -t counterfish-server .
docker run -p 27015:27015 counterfish-server
```

### Servern utan Docker

Samma exe som spelet, med `COUNTERFISH_KEY` satt: `counterfish.exe --headless -- --server`, eller med en annan port: `-- --server --port=27016`.
