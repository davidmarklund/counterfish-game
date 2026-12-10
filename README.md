# Counterfish

FPS i Godot 4 som efterliknar rörelserna och vapnen i Counter-Strike 1.6. Allt (banor, vapen, ljud, menyer) byggs i kod. Det finns inga bilder eller modeller från andra spel.

Spelet finns som exe för Windows och som webbversion. Båda laddas upp till Cloudflare R2. Exe:n uppdaterar sig själv när det finns en ny version.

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
| F4 | byt bana (inte online) |
| F11 | helskärm |

Självtest: `godot --path . -- --selftest`, som ska sluta med `KLART, fel: 0`.

## Bygga

- Exe: exportera "Windows Desktop" i Godot till `release/`.
- Webb: `./export_web.sh`. Skriptet exporterar till `release/web` och rättar `index.js` så att det går snabbare i webbläsaren. Exportera inte webbversionen direkt från Godot.

## Spela online

Det finns en server som alla hamnar på. Den tar emot spelarna över WebSocket på TCP-port 27015. I menyn trycker man SPELA ONLINE.

Servern talar en gång i minuten om för Cloudflare-workern `counterfish` (mappen `worker/`) var den finns, och spelet frågar workern. Under knappen står om servern är igång och hur många som spelar. Servern behöver miljövariabeln `COUNTERFISH_KEY`, samma nyckel som workerns hemlighet `SERVER_KEY`. Workern sparar IP-adressen som servern hör av sig från. Står servern bakom en tunnel eller domän sätts adressen i stället med `COUNTERFISH_ADDRESS=wss://...`.

För test går det fortfarande att ansluta direkt med `--join=adress` (på webben `?join=adress`).

Exe-spelare kan ansluta direkt till en IP-adress. Webbversionen ligger på https och kan därför bara ansluta till en säker adress (`wss://` eller `https://`). Det kräver en domän med certifikat eller en Cloudflare-tunnel framför servern.

### Servern med Docker

Varje push till `main` bygger en ny serverversion på GitHub. Den läggs på `ghcr.io/davidmarklund/counterfish-server` för både vanliga datorer och ARM.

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
