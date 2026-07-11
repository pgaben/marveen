# Marveen Dockerben Synology NAS-on (DS1522+)

Ez az útmutató végigvezet, hogyan futtasd a Marveent Docker konténerben egy
Synology NAS-on (konkrétan DS1522+ / x86_64, de bármely Intel/AMD Synology
modellen működik). A cél: a NAS-on fusson a Marveen, és ott folytasd az
email-/dokumentum-elemzést.

> **Miért Docker és nem a natív telepítő?** Az `install-linux.sh` systemd
> user service-eket használ, amit a DSM nem ad meg tisztán. A Docker izolált,
> újraindítás-biztos, és a Container Managerből felügyelhető.

---

## 0. Miért pont ez a felépítés

- **Alapkép: Debian (bookworm), nem Alpine.** A `better-sqlite3` natív modul és
  a Claude Agent SDK beágyazott `claude` binárisa is **glibc/x86_64**-re épül.
  Alpine (musl) alatt az SDK a rossz variánst választaná (`ld-musl-* not found`).
- **DS1522+** AMD Ryzen R1600 → x86_64/glibc → ✅ támogatott.
- **Perzisztencia:** minden állapot a `./data/` alá mountolódik, így konténer
  újraépítés után is megmarad (DB, Claude login, Gmail tokenek).

---

## 1. Előfeltételek

1. **DSM 7.2+** és a **Container Manager** csomag telepítve (Csomagközpont).
2. **SSH engedélyezve** (Vezérlőpult → Terminál és SNMP → SSH engedélyezése).
3. Ellenőrizd az architektúrát (kell, hogy `x86_64` legyen):
   ```bash
   uname -m        # → x86_64  ✅
   ```
4. A kód a NAS-ra kerüljön. Két mód:
   - **Git:** ha a repo elérhető: `git clone <repo-url> /volume1/docker/marveen`
   - **Másolás:** másold a Marveen mappát a NAS `docker` megosztott mappájába
     (pl. File Station vagy hálózati megosztás), pl. `/volume1/docker/marveen`.

Innentől SSH-n a projekt mappájában dolgozunk:
```bash
cd /volume1/docker/marveen
```

---

## 2. Konfiguráció (`.env`)

```bash
cp .env.docker.example .env
vi .env        # vagy szerkeszd File Stationből
```

Töltsd ki legalább:
- `OWNER_NAME`, `BOT_NAME`
- `WEB_HOST=0.0.0.0` (már benne van — így éred el a dashboardot a NAS-ról)
- **Claude auth** — válassz:
  - **(A) API kulcs:** `ANTHROPIC_API_KEY=sk-ant-...`
  - **(B) Előfizetés (OAuth):** hagyd üresen, később a konténerben jelentkezel be.

> A Marveen a configot a **`/app/.env` fájlból** olvassa (nem a shell
> környezetből), ezért ide írd az értékeket. A compose ezt a fájlt read-only
> bemountolja, és `env_file`-ként is betölti (hogy az SDK lássa az API kulcsot).

---

## 3. Build és indítás

### Parancssorból (ajánlott)
```bash
docker compose build          # első build ~pár perc (natív modulok fordulnak)
docker compose up -d
docker compose logs -f        # figyeld az indulást (Ctrl-C a kilépéshez)
```

### Vagy Container Manager GUI-ból
Projekt → Létrehozás → válaszd a mappát, ahol a `docker-compose.yml` van →
a Container Manager felismeri és felépíti.

---

## 4. Claude hitelesítés (csak OAuth esetén)

Ha **nem** API kulcsot használsz, egyszer be kell jelentkezni a konténerben:
```bash
docker exec -it marveen claude
```
Kövesd a bejelentkezést a böngészőben megjelenő kóddal, majd `Ctrl-D`.
A token a `./data/home/.claude` alá mentődik és túléli az újraindítást.

Ellenőrzés:
```bash
docker compose logs marveen | grep -i "Claude auth"
```

---

## 5. Dashboard elérése

Böngészőben: **`http://<NAS-IP>:3420`**

> Ha kívülről (interneten át) is eléred, MINDENKÉPP állíts be `DASHBOARD_TOKEN`-t
> a `.env`-ben, és inkább a Synology fordított proxyját + HTTPS-t használd.

---

## 6. Email-elemzés bekötése

A Marveen az emailt a **Gmail MCP connectoron** és a **heartbeaten** keresztül
kezeli. A tokenek a mountolt `./data/home` alatt maradnak:
- `./data/home/.gmail-mcp/gcp-oauth.keys.json` — OAuth kliens креds
- `./data/home/.config/google-calendar-mcp/tokens.json` — token

A connectorok beállítását lásd: [`connectors-hu.md`](connectors-hu.md).
Röviden: a dashboardon / a botnak írva kérd a Gmail connector bekötését, az
OAuth-flow a fenti fájlokba menti a tokent.

### Ha helyi fájlokat/dokumentumokat is elemeznél
A NAS-on lévő megosztott mappát (pl. a régi `document-hub` tartalmát, ha
felmásolod egy Synology megosztásba) bemountolhatod a konténerbe. A
`docker-compose.yml`-ben vedd ki a komment jelet, és igazítsd az utat:
```yaml
      - /volume1/alllock/laptop-gabez/document-hub:/data/document-hub:ro
```
Ezután az agent a `/data/document-hub` úton éri el a fájlokat (csak olvasásra).

> A `\\10.90.80.32\alllock\...` egy Windows hálózati megosztás. Ha ez a
> megosztás magán a NAS-on van, add meg a `/volume1/...` helyi utat. Ha másik
> gépen, előbb csatold (File Station → Csatlakoztatás / mount), vagy másold a
> tartalmat egy NAS-megosztásba.

---

## 7. Vektoros memória (opcionális, Ollama)

Alapból a memória FTS5 (szöveges) kereséssel megy — Ollama nélkül is működik.
Ha a szemantikus/vektoros keresést is akarod:

1. A `docker-compose.yml`-ben vedd ki a komment jelet az `ollama` service-nél.
2. A `marveen` service `environment`-jébe: `OLLAMA_URL=http://ollama:11434`.
3. ```bash
   docker compose up -d ollama
   docker exec -it ollama ollama pull nomic-embed-text
   docker compose up -d marveen
   ```

---

## 8. Üzemeltetés

```bash
docker compose logs -f marveen      # logok
docker compose restart marveen      # újraindítás
docker compose down                 # leállítás (adat megmarad a ./data alatt)
docker compose up -d --build        # frissítés + újraépítés kód után
```

Adatmentés: a teljes `./data/` mappa mentése elég (DB + login + tokenek).

---

## 9. Ismert korlátok / hibaelhárítás

- **„ld-musl / native binary not found":** Alpine alapképet használtál — maradj
  a mellékelt Debian Dockerfile-nál.
- **Dashboard nem jön be:** `WEB_HOST=0.0.0.0` a `.env`-ben? A 3420 port
  mappelve? Synology tűzfal engedi?
- **„nincs Claude hitelesítés" a logban:** add meg az `ANTHROPIC_API_KEY`-t,
  vagy `docker exec -it marveen claude` és jelentkezz be.
- **Telegram/Slack csatorna:** csak akkor kell, ha chaten át kommunikálnál. Az
  email-elemzéshez nem feltétel. A Telegram poller `bun`-t használ, ami a
  képben már benne van.
- **ARM Synology:** ez a setup x86_64-re készült. ARM (aarch64) modellen a
  Claude SDK-nak nincs előreépített binárisa — külön munka, szólj ha az kell.

> **Megjegyzés:** ezt a Docker-setupot nem tudtam a te NAS-odon élőben
> tesztelni (izolált build-környezetből készült). A felépítés a Marveen tényleges
> függőségeire épül, de az első indításnál számíts kisebb igazításokra —
> a logokkal (`docker compose logs -f`) együtt tudjuk finomhangolni.
