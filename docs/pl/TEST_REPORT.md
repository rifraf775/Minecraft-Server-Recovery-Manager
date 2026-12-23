# v0.1 Alpha — raport testów

## Zakres
 
**Wynik: 10/10 testów integracyjnych zaliczonych (67,351 s); walidacja składni Bash zaliczona.**

Środowisko Linux. Walidacja składni Bash oraz 10 automatycznych symulacji integracyjnych w katalogach tymczasowych, z atrapami Java/RCON oraz rzeczywistym TAR, sumami kontrolnymi, nadzorem procesów, operacjami na plikach i blokadami. Python 3 z biblioteką standardową służy wyłącznie do testów.

Uruchom testy jako użytkownik bez uprawnień roota:

```bash
bash -n start.sh
python3 tests/test_manager.py
```

| Test | Oczekiwany wynik |
|---|---|
| Walidacja bez zmian / błędny RAM | Brak katalogu kopii i komend RCON; odrzucone odwrócone limity RAM |
| Nakładające się ścieżki / dowiązania | Oba przypadki odrzucone |
| Konserwacja i blokada instancji | Drugi manager odrzucony; kontrolowany stop nie jest liczony |
| Rotacja kopii | Trzy oddzielne generacje, starsze archive zachowane |
| Czas archive | Archive aktualizuje się po ustawionym czasie |
| Błąd save-all flush | Zachowany poprzedni indeks; próba save-on |
| Poprawne zakończenia JVM | Kod 0 również liczony; domyślnie stop po przekroczeniu limitu |
| Brak backupu | Zatrzymanie bez zmian katalogu serwera |
| Uszkodzone latest | Pominięcie złej sumy, przywrócenie previous, zachowanie starego katalogu i ukrytego pliku |
| Wyczerpanie odzyskiwania | Maks. trzy różne próby na incydent, potem stop |
| Błąd save-on | Zatrzymanie managera i procesu, brak nowej kopii, kod 5 |

Rotacja i błąd zapisu są sprawdzane w jednym teście integracyjnym; 11 zachowań w 10 metodach testowych.

## Testy na prawdziwym serwerze do wykonania

- Rzeczywista wersja Minecraft Java Edition, realne zakończenia JVM, odpowiedzi Tiiffi/mcrcon i zatrzymanie.
- Odtworzenie i gra na izolowanym świecie testowym ze wszystkich trzech generacji, wraz z danymi graczy.
- Brak miejsca, utrata praw, awaria zasilania, wymuszony kill, długi backup, ogromne światy, równoległe działania graczy.
- Weryfikacja zapory ograniczającej RCON do lokalnego dostępu.
- Próba na docelowej dystrybucji Linuksa, z niezależną kopią offline i początkowo wyłączonym automatycznym odzyskiwaniem.

Wynik symulacji nie dowodzi spójności świata ani odporności na wszystkie uszkodzenia. Program nie wykrywa zawieszeń nadal działającej JVM, nie dowodzi poprawności danych graczy/świata, nie gwarantuje atomowości przy nagłej utracie zasilania. Backup online nie jest migawką systemu plików. Po błędzie sprawdź logi i zachowane katalogi przed ponownym uruchomieniem. Nie włączaj automatycznego rollbacku cennych danych produkcyjnych przed niezależną próbą odzyskania.
