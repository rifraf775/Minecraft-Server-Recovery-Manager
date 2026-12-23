# Minecraft Server Recovery Manager — v0.1 Alpha

Lekki menedżer Bash do samodzielnie hostowanego Minecraft Java Edition na Linuksie. Automatyczny restart procesu Java, kontrolowany backup online i opcjonalne odzyskiwanie po serii zakończeń procesu. Projekt powstał w 2022 roku, a w 2026 został przebudowany na potrzeby pierwszego publicznego wydania Alpha.

[English README](README.md) · [Instrukcja instalacji](docs/pl/INSTALL.md) · [Raport testów](docs/pl/TEST_REPORT.md)

**Wersja Alpha — nie jest gotowa do użycia produkcyjnego.** Testy automatyczne symulują proces Java i RCON. Test na prawdziwym świecie Minecraft nie został jeszcze wykonany. Przed użyciem wypróbuj program na kopii testowej i przechowuj niezależne kopie offline.

## Najważniejsze

- Sam ustawiasz ścieżki, nazwę JAR, katalog świata, przydział RAM, terminy kopii i limit zakończeń procesu.
- Dwie nowsze kopie (`latest`, `previous`) i jedna rzadziej aktualizowana (`archive`).
- SHA-256, sprawdzenie oczekiwanych plików i automatyczne przywracanie tylko po świadomym włączeniu.
- Uszkodzony katalog nie jest kasowany: trafia do kwarantanny. Jeśli wszystkie kopie zawiodą, manager się zatrzymuje.

**Uwaga: anty-crash liczy również zwykłe restarty!** Zakończenie JVM z kodem 0, także po komendzie stop w grze/RCON, również zwiększa licznik. Przykładowo trzy zakończenia w ciągu dziesięciu minut mogą uruchomić rollback. Przy konserwacji zatrzymaj sam manager (Ctrl+C albo SIGTERM) i poczekaj na zakończenie JVM. Przywracanie danych jest domyślnie wyłączone.

Kopie online mają ograniczenia: save-off nie zatrzymuje wszystkich zapisów, m.in. plików graczy, statystyk i osiągnięć. Poprawna suma kontrolna nie dowodzi spójności całego świata. Zachowaj kopie offline poza tym systemem.

## Autorzy

Piotr Danielewicz (rifraf775) — pomysł i pierwotne skrypty z 2022 roku, właściciel projektu.

ChatGPT (OpenAI) — współpraca z AI przy rozwoju, przeglądzie kodu, implementacji, testowaniu i dokumentacji.

[Pełne podziękowania](docs/pl/CREDITS.md)

Licencja MIT. Niezależny projekt społecznościowy, niepowiązany z Mojang Studios ani Microsoft.
