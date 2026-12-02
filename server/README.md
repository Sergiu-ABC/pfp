# Serverul online PFP

Un singur proces ține mai multe camere (implicit cel mult 32, 64 de conexiuni). Folosește **UDP**, portul implicit **24680**. Nu are conturi și nu salvează nimic în afară de jurnale. Protocolul e în `DESIGN.md`, secțiunea „Online”.

Clientul și serverul trebuie să aibă aceeași versiune a jocului și aceleași fișiere `data/*.json`; altfel serverul răspunde cu un mesaj clar (EN/RO) și închide conexiunea.

## Ce conține arhiva

`build/PFP-server-<versiune>.tar.gz` (produsă pe PC-ul de dezvoltare cu `npm run build:server`):

- `PFP-server.x86_64` și `PFP-server.pck`, Linux x86_64. Fără resurse vizuale (export „dedicated server”).
- `pfp-server.service`, unitul systemd.
- `README.md`, acest fișier.

Arhiva e făcută pe Windows, deci binarul poate să nu aibă bitul de execuție: pasul `chmod +x` de mai jos e obligatoriu.

## Opțiunea 1: VPS Linux (Oracle Cloud Always Free sau oricare altul)

Serverul e ușor: o instanță mică (1 vCPU, 1 GB RAM) ajunge. Pe Oracle Cloud Always Free alege imaginea Ubuntu 22.04/24.04 și forma `VM.Standard.E2.1.Micro` (x86_64). Formele Ampere (ARM) nu pornesc acest binar, care e x86_64.

### 1. Rețeaua (Oracle Cloud)

În consola Oracle: *Networking > Virtual Cloud Networks > rețeaua instanței > Security Lists > Add Ingress Rules*:

- Source CIDR: `0.0.0.0/0`
- IP Protocol: **UDP**
- Destination Port Range: `24680`

La alt furnizor, deschide UDP 24680 în firewall-ul lui (grup de securitate).

### 2. Firewall-ul din mașină

Imaginile Ubuntu de pe Oracle vin cu reguli `iptables` care blochează tot în afară de SSH. Adaugă regula înaintea regulii `REJECT` și salveaz-o:

```bash
sudo iptables -I INPUT 6 -m state --state NEW -p udp --dport 24680 -j ACCEPT
sudo apt-get install -y iptables-persistent   # răspunde „Yes” la salvare
sudo netfilter-persistent save
```

Dacă folosești `ufw`: `sudo ufw allow 24680/udp`.

### 3. Utilizatorul dedicat și instalarea

Copiază arhiva pe server (de pe PC-ul tău): `scp build/PFP-server-<versiune>.tar.gz ubuntu@<IP>:~/`. Apoi, pe server:

```bash
sudo useradd --system --home /opt/pfp-server --shell /usr/sbin/nologin pfp
sudo mkdir -p /opt/pfp-server
sudo tar -xzf ~/PFP-server-<versiune>.tar.gz -C /opt/pfp-server --strip-components=1
sudo chmod +x /opt/pfp-server/PFP-server.x86_64
sudo chown -R root:root /opt/pfp-server
sudo cp /opt/pfp-server/pfp-server.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now pfp-server
```

Unitul pornește serverul ca utilizatorul `pfp`, îl repornește la cădere și îi dă singur directorul `/var/lib/pfp-server` (jurnalul `server.log` și jurnalele camerelor, în `jurnale/`). Comanda pe care o rulează:

```text
/opt/pfp-server/PFP-server.x86_64 --headless -- --server --port=24680 --log=/var/lib/pfp-server/server.log --journals=/var/lib/pfp-server/jurnale
```

Alt port: schimbă `--port=` în unit (și în firewall), apoi `sudo systemctl daemon-reload && sudo systemctl restart pfp-server`. Opțiuni: `--max-rooms=N` (implicit 32).

### 4. Verificarea

```bash
systemctl status pfp-server          # „active (running)”
sudo ss -ulpn | grep 24680           # procesul ascultă pe UDP 24680
```

Din joc: Setări > „Server online”, scrie `<IP>:24680`, apoi „Joacă online”. UDP nu răspunde la `nc`/`telnet`, deci proba reală e clientul.

### 5. Jurnalul

```bash
journalctl -u pfp-server -f                 # în direct
journalctl -u pfp-server --since "1 hour ago"
journalctl -u pfp-server -b --no-pager | grep -i "eroare\|respins\|depășire"
```

Liniile au timestamp și acoperă crearea și închiderea camerelor, intrările și ieșirile, intențiile respinse cu motivul, depășirile de limită și durata fiecărei runde. Aceleași linii sunt și în `/var/lib/pfp-server/server.log`.

### 6. Actualizarea

Cât timp rulează camere, o repornire le întrerupe; verifică întâi `journalctl` să nu fie o partidă în curs. Clienții cu altă versiune sunt respinși, deci actualizează serverul și clientul împreună.

```bash
sudo systemctl stop pfp-server
sudo tar -xzf ~/PFP-server-<versiune-nouă>.tar.gz -C /opt/pfp-server --strip-components=1
sudo chmod +x /opt/pfp-server/PFP-server.x86_64
sudo systemctl start pfp-server
journalctl -u pfp-server -n 5 --no-pager    # linia „server pornit: ... versiune=<nouă>”
```

## Opțiunea 2: serverul pe PC-ul tău Windows

Fără VPS. Prietenii se conectează la IP-ul tău public; PC-ul trebuie să fie pornit cât se joacă.

1. Pornește serverul (din folderul jocului, cu Godot din `Downloads`; folosește varianta `console` ca să vezi jurnalul):

   ```powershell
   godot --headless --path game -- --server --port=24680 --log=build/server.log
   ```

   Cu un export Windows al jocului (`PFP.exe` din `npm run build:win`): `PFP.exe --headless -- --server --port=24680`.
2. **Firewall Windows:** la prima pornire Windows întreabă dacă permite aplicația în rețele; alege *rețele private* (și publice, dacă routerul e direct pe internet). Sau, într-un PowerShell ca administrator: `New-NetFirewallRule -DisplayName "PFP server" -Direction Inbound -Protocol UDP -LocalPort 24680 -Action Allow`.
3. **Port forwarding pe router:** în pagina routerului (de obicei `192.168.0.1` sau `192.168.1.1`), regulă *Port Forwarding / Virtual Server*: protocol **UDP**, port extern `24680`, port intern `24680`, IP intern = IP-ul PC-ului (`ipconfig`; rezervă-i un IP fix în DHCP ca regula să nu se strice).
4. IP-ul public îl afli de pe un site gen „what is my IP”. Prietenii scriu `<IP-public>:24680` în Setări > „Server online”. Dacă furnizorul tău folosește CGNAT (IP public comun, port forwarding imposibil), folosește Opțiunea 1 sau 3.
5. Tu te conectezi la `127.0.0.1:24680` (valoarea implicită).

## Opțiunea 3: tunel UDP gratuit (doar ca variantă)

Serviciile de tunel UDP, de exemplu playit.gg, pot expune portul 24680 fără port forwarding și funcționează și în spatele CGNAT. Ele cer un cont la furnizor, pe care îl creezi tu; aici nu s-a creat niciunul și nu s-a testat. Pornești serverul ca la Opțiunea 2, iar tunelul îți dă o adresă `gazdă:port` pe care o trimiți prietenilor. Latența crește cu drumul prin tunel.

## Adresa implicită a clientului

Clientul ia adresa implicită din `online.json`:

- în joc exportat, fișierul **de lângă executabil** (`online.json`, copiat de `npm run build:win`); se editează fără rebuild;
- în proiect, `game/data/online.json` (în pachet, deci acolo se schimbă cu rebuild).

```json
{ "server": "play.exemplu.ro:24680" }
```

Ce scrie jucătorul în Setări > „Server online” are întâietate și se păstrează în setările lui; dacă șterge câmpul, revine la valoarea din `online.json`.

## Ce rămâne pentru tine

- Crearea VPS-ului (cont Oracle Cloud, instanța, regula de rețea UDP 24680).
- Un nume DNS (înregistrare `A` către IP-ul VPS), opțional, apoi scris în `online.json`. Fără DNS merge și cu IP-ul.
- Rularea pașilor de mai sus pe VPS. Binarul Linux nu a putut fi pornit pe Windows, deci prima pornire pe Linux e proba reală.
