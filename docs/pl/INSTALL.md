# Instalacja / Linux

## Zanim rozpoczniesz

- Używaj dedykowanego konta bez uprawnień administratora i lokalnego systemu plików. Wymagania: Bash 4+, GNU coreutils, GNU tar, GNU findutils, awk, grep, util-linux (flock/mountpoint), Java zgodna z Twoją wersją Minecraft i klient [Tiiffi/mcrcon](https://github.com/Tiiffi/mcrcon) (oryginalny klient C).
- Zainstaluj zależności z zaufanych pakietów dystrybucji lub zgodnie z instrukcją autora. Nie ma instalatora wymagającego roota.
- Najpierw uruchom i zatrzymaj Minecraft ręcznie; zaakceptuj EULA wyłącznie jeśli zgadzasz się z jej warunkami. Serwer musi już zawierać JAR, katalog świata z plikiem level.dat oraz server.properties. Alpha jest przeznaczona dla typowego Vanilla Java Edition z uruchomieniem -jar ... nogui.
- Katalog serwera musi być osobny, należeć do Ciebie, być zapisywalny, znajdować się w zapisywalnym katalogu nadrzędnym i nie być punktem montowania. Nie używaj dowiązań, plików specjalnych, zagnieżdżonych montowań, sieciowych systemów plików, zewnętrznych światów/baz danych ani konkurencyjnych usług. Wyłącz każdy inny manager i serwer korzystający z tych plików.
- Projekt, konfigurację, plik z hasłem i backupy trzymaj poza katalogiem serwera. Przeznacz pusty, prywatny katalog na kopie, z prawami 700 (manager może go utworzyć). Zachowaj niezależne kopie offline. Archiwa zawierają prywatne pliki serwera, w tym server.properties; nie publikuj ich.
- RCON nie może być dostępny publicznie. Ogranicz dostęp do portu TCP zaporą wyłącznie do lokalnej administracji; nie przekierowuj portu RCON na routerze. Klient łączy się wyłącznie z 127.0.0.1. RCON nie jest szyfrowany. Używaj oddzielnego portu dla każdego serwera.

## Konfiguracja

Wybierz swoje ścieżki i ilość RAM. Przy wyłączonym serwerze uzupełnij server.properties (hasło wygeneruj sam, nie używaj przykładu):

```properties
enable-rcon=true
rcon.port=25575
rcon.password=TWOJE_WLASNE_DLUGIE_LOSOWE_HASLO
```

Identyczne hasło zapisz w jednej linii w osobnym prywatnym pliku, poza katalogiem serwera i backupów. Użyj 16–128 znaków z zakresu: litery, cyfry, podkreślenie, myślnik. Prawa pliku 600. Sam server.properties również powinien być prywatny.

```bash
chmod 600 /twoja/sciezka/plik-z-haslem
chmod 600 /twoj/serwer/server.properties
cp config.example.conf config.conf
chmod 600 config.conf
nano config.conf
chmod +x start.sh
./start.sh --check
```

Ścieżki z przykładu to wyłącznie placeholdery. Konfiguracja jest źródłem kodu Bash — używaj tylko własnego, zaufanego pliku. --check nie uruchamia JVM, nie wysyła komend RCON i nie inicjalizuje kopii.
Nazwy JAR i katalogu świata muszą być prostymi nazwami względnymi ASCII (litery, cyfry, podkreślenia, kropki i myślniki; bez separatorów katalogów i spacji).

## Uruchomienie i konserwacja

```bash
./start.sh --run
```

Możesz podać inną konfigurację: `./start.sh --run /twoja/sciezka/config.conf`. Terminal wyświetla konsolę Java i log managera. Opcjonalnie przekieruj wyjście do pliku poza katalogiem serwera i backupów. Jeśli chcesz pracować w tle, uruchom sam manager w screen/tmux, nie samą Javę. Steruj konsolą Minecraft przez RCON. Nie dodawaj drugiego automatycznego nadzorcy restartów.

Aby wykonać konserwację, naciśnij Ctrl+C w terminalu managera lub wyślij SIGTERM do PID managera (nie losowego PID Java). Manager próbuje stop przez RCON, czeka, w razie potrzeby wysyła SIGTERM i czeka na zakończenie procesu Java. Nie wymusza SIGKILL. Długi backup, powolna komenda lub zawieszona JVM mogą opóźnić zatrzymanie. Wymuszone zabicie/zasilanie może pozostawić automatyczny zapis wyłączony do ręcznego włączenia lub restartu serwera — zweryfikuj to niezwłocznie. Zatrzymanie przez manager nie zwiększa licznika.

**Każde inne zakończenie JVM jest liczone, również z kodem 0.** Celowy restart przez komendę stop w Minecraft również podlega anty-crashowi. Uważaj na kilka planowanych restartów pod rząd przy AUTO_RESTORE=yes. Alpha nie diagnozuje zawieszeń procesu, który nadal działa.

## Backupy i odzyskiwanie

Czasy w sekundach, RAM w MiB. Automatyczny rollback jest w przykładzie wyłączony. Kopiowanie zaczyna się po MIN_UPTIME_FOR_BACKUP. Po udanej kopii odliczany jest BACKUP_INTERVAL; po błędzie próba ponawia się po BACKUP_RETRY_DELAY.

Backup i odzyskiwanie nie pracują równolegle. Przez RCON manager wysyła save-off, save-all flush, a potem próbuje save-on również po niejednoznacznym błędzie. Jeśli powrót zapisu nie jest potwierdzony, a JVM nadal działa, manager żąda zatrzymania serwera. Kopia TAR online zużywa przestrzeń dyskową i tymczasowo wstrzymuje automatyczne zapisy świata; większy świat może oznaczać dłuższą przerwę w zapisie. Wyłączone są tylko katalogi logs oraz crash-reports najwyższego poziomu. Kopiowane są także pliki ukryte. Zmiany w czasie kopiowania mogą spowodować odrzucenie kopii przez TAR; nawet sukces nie gwarantuje spójności całego stanu gry.

Zatrzymaj manager i wykonaj:

```bash
./start.sh --list
```

Katalog backupów zawiera prywatne katalogi migawek i indeks generacji. Pierwsze dwie kopie wypełniają latest i previous, trzecia przenosi dotychczasowe previous do archive. Następnie archive zmienia się nie częściej niż ARCHIVE_INTERVAL. Przy błędzie dotychczasowy indeks zwykle się nie zmienia; przerwana publikacja może zostawić nadmiarową kopię do ręcznej kontroli. Nie edytuj indeksu podczas pracy managera. Potrzebujesz miejsca na trzy TAR-y, dodatkową kopię tymczasową, katalog przygotowanego odzyskania oraz kwarantanny. Kwarantanny nie są automatycznie usuwane.

Po samodzielnym sprawdzeniu odtworzenia i startu każdej kopii na odizolowanym świecie testowym (inne porty, nie dane produkcyjne) możesz ustawić AUTO_RESTORE=yes. MAX_EXITS zakończeń w EXIT_WINDOW uruchamia odzyskiwanie. Próby idą od najnowszej poprawnej kopii do najstarszej, jeśli kolejne zakończenia nadal przekraczają limit. Maksymalnie trzy różne próby na jeden incydent. Backupy są zamrożone podczas odzyskiwania do czasu nieprzerwanego działania przez EXIT_WINDOW i odpowiedzi RCON list. Jeśli kopie się skończą, manager się zatrzymuje. Ponowne ręczne uruchomienie resetuje licznik; Alpha nie posiada trwałego dziennika stanu incydentu.

Przywracanie przygotowuje osobny katalog, sprawdza sumę kontrolną i wymagane pliki, w tym aktualne dane RCON, przenosi uszkodzone dane do sąsiedniej kwarantanny .msrm-quarantine.*, potem instaluje przygotowaną kopię. Te dwie operacje zmiany nazwy nie są atomowe względem utraty zasilania. Jeśli operacja została przerwana, zatrzymaj wszystko i sprawdź katalog kwarantanny oraz przygotowany katalog przed ręcznym odzyskaniem. Nie kasuj kwarantanny przed weryfikacją świata i zabezpieczeniem potrzebnego nowszego postępu. Brak lub niepoprawność wymaganych plików w początkowej walidacji zatrzymuje manager bez rollbacku (może być konieczne ręczne odzyskanie). Nie importuj niezaufanych archiwów.

## Dezinstalacja

Zatrzymaj manager i poczekaj na zakończenie JVM. Jeśli chcesz, ręcznie usuń katalog projektu, pozostawiając serwer i backupy. Skrypt nie tworzy usług, autostartu ani systemowych modyfikacji. Puste pliki blokad mogą pozostać — to normalne. Zależności, Java i Minecraft nie są usuwane.

## Odnośniki

- [Komendy zapisu Minecraft](https://minecraft.wiki/w/Commands/save)
- [Tiiffi/mcrcon](https://github.com/Tiiffi/mcrcon)

## Kody wyjścia managera

- 0 — kontrolowane zatrzymanie.
- 1/2 — błąd konfiguracji, zależności, walidacji lub użycia.
- 3 — limit zakończeń osiągnięty przy wyłączonym odzyskiwaniu.
- 4 — brak/wyczerpanie kopii lub niemożliwe dalsze odzyskiwanie.
- 5 — krytyczny brak potwierdzenia save-on lub błąd synchronizacji odzyskania.
