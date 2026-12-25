# PrawkoMac: wcześniejszy termin egzaminu na prawo jazdy

Darmowa aplikacja open source na Maca, która pilnuje za Ciebie wolnych terminów egzaminu na prawo jazdy
w portalu info-kierowca.pl. Gdy w wybranym WORD-zie zwolni się termin wcześniejszy niż Twój, dostajesz powiadomienie
na Macu i telefonie, a aplikacja otwiera rezerwację na właściwym dniu. Działa z paska menu, na teorię i praktykę.

*Free, open-source macOS menu bar app that watches info-kierowca.pl for earlier Polish driving exam slots.*

**Podoba Ci się PrawkoMac albo udało Ci się dzięki niemu złapać wcześniejszy termin?** Możesz postawić mi kawę.
Aplikacja jest darmowa, a wsparcie całkowicie dobrowolne.

<a href="https://www.buymeacoffee.com/barteks79" target="_blank"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me a Coffee" width="217" height="60"></a>

<img src="docs/menu.png" width="499" alt="Menu aplikacji: ostatnie i następne sprawdzenie, data egzaminu, najbliższe wolne terminy i zużycie pamięci">

- **Szuka sama** co 7, 10, 15 albo 30 minut, w jednym ośrodku lub w maksymalnie pięciu naraz.
- **Jest lekka:** zajmuje 1,5 MB na dysku i około 60 MB pamięci, a między sprawdzeniami nie obciąża procesora.
- **Niczego nie rezerwuje bez Twojej zgody**, chyba że sam włączysz tę opcję.

## Czego potrzebujesz

- Maca z systemem macOS 13 lub nowszym, z procesorem Apple lub Intel,
- numeru PKK (Profil Kandydata na Kierowcę),
- telefonu z aplikacją mObywatel do zalogowania się w portalu.

## Instalacja

### Sposób 1: gotowa aplikacja

Potrzebne jest darmowe konto na GitHubie, bo bez zalogowania nie da się pobrać pliku.

1. Na stronie projektu otwórz zakładkę **Actions** i kliknij najnowszy przebieg **build** z zielonym znaczkiem.
2. Na dole strony, w sekcji **Artifacts**, pobierz **PrawkoMac** i rozpakuj. Jeśli w środku jest drugi plik ZIP, rozpakuj go też.
3. Przeciągnij **PrawkoMac** do folderu **Aplikacje** i otwórz.
4. macOS zablokuje pierwsze uruchomienie, bo aplikacja nie ma płatnego podpisu Apple. Zamknij komunikat, wejdź w
   **Ustawienia systemowe → Prywatność i ochrona**, przewiń w dół i kliknij **Otwórz mimo to**.

### Sposób 2: zbuduj samodzielnie

Nie wymaga konta ani odblokowywania aplikacji.

1. Na stronie projektu kliknij **Code → Download ZIP** i rozpakuj plik.
2. Otwórz **Terminal** i zainstaluj darmowe narzędzia Apple (pełny Xcode nie jest potrzebny). Poczekaj, aż instalacja się skończy.
   Jeśli już je masz, zobaczysz błąd, który można zignorować.

   ```bash
   xcode-select --install
   ```

3. Wpisz `cd` i spację, przeciągnij rozpakowany folder na okno Terminala i naciśnij Enter.
4. Zbuduj aplikację, przenieś ją do Aplikacji i uruchom:

   ```bash
   bash build.sh
   mv build/PrawkoMac.app /Applications/
   open /Applications/PrawkoMac.app
   ```

## Pierwsze uruchomienie

1. **Zezwól na powiadomienia**, gdy macOS o nie zapyta.
2. **Zaloguj się.** Aplikacja sama otworzy portal na ekranie z kodem QR. Zeskanuj go w mObywatelu. Kod jest ważny 5 minut.
3. **Uzupełnij ustawienia**, które otworzą się po zalogowaniu, i kliknij **Zapisz**:
   - **Numer PKK** i **Kategoria** – aplikacja podpowie je z portalu, sprawdź, czy się zgadzają.
   - **Rodzaj egzaminu** – teoria, praktyka albo oba.
   - **Data obecnego egzaminu** – aplikacja zaalarmuje tylko o terminach przed tym dniem. Nie masz jeszcze egzaminu?
     Wpisz datę, przed którą chcesz zdawać.
   - **Ośrodki** – do pięciu naraz albo jeden. Przy jednym portal pokazuje terminy dalej w przyszłość.

<img src="docs/ustawienia.png" width="580" alt="Okno ustawień, karta Egzamin: numer PKK, kategoria, rodzaj egzaminu, data obecnego egzaminu i ośrodki">

Gotowe. Aplikacja od razu sprawdza terminy, a potem robi to sama, dopóki jest uruchomiona i zalogowana.

### Powiadomienia na telefon

1. Zainstaluj na telefonie darmową aplikację [ntfy](https://ntfy.sh).
2. W PrawkoMac otwórz **Ustawienia → Ogólne** i przy polu **Temat** kliknij **Kopiuj**.
3. W ntfy dodaj subskrypcję i wklej ten temat.

Kto zna temat, może czytać Twoje powiadomienia, więc go nie udostępniaj. Jeśli nie chcesz powiadomień na telefon,
wyłącz oba przełączniki w tej samej karcie. Wtedy do ntfy nic nie jest wysyłane.

## Na co dzień

Wszystko jest pod ikoną na pasku menu:

| Ikona | Znaczenie |
| --- | --- |
| samochód | jesteś zalogowany, aplikacja szuka |
| czerwony samochód z datą | jest wcześniejszy termin |
| osoba z wykrzyknikiem | trzeba się zalogować |
| pauza | szukanie wstrzymane |

W menu widać do trzech najbliższych wolnych terminów. Gwiazdka ★ oznacza termin wcześniejszy niż Twój, a kliknięcie otwiera rezerwację.

Co aplikacja robi po znalezieniu wcześniejszego terminu, wybierasz w **Ustawienia → Szukanie → Działanie**:

| Działanie | Co się stanie |
| --- | --- |
| Tylko powiadom | dostaniesz samo powiadomienie |
| Zmień istniejącą rezerwację | otworzy się lista wolnych terminów dla Twojej rezerwacji; nowy wybierasz i potwierdzasz sam |
| Nowa rezerwacja: otwórz formularz (domyślnie) | formularz otworzy się na właściwym dniu, resztę robisz sam |
| Nowa rezerwacja: dojdź do podsumowania | termin będzie zaznaczony, zostanie Ci zatwierdzenie |
| Nowa rezerwacja: utwórz bez pytania | powstanie **prawdziwa rezerwacja, którą trzeba szybko opłacić** |

Nowa rezerwacja nie odwołuje poprzedniego egzaminu. Po zmianie terminu wpisz w ustawieniach nową datę egzaminu.

W tej samej karcie ustawisz najwcześniejszą datę, godziny egzaminu i częstotliwość sprawdzania.

## Logowanie bez skanowania kodu

Portal kończy sesję mniej więcej po godzinie. Z mObywatelem trzeba wtedy zeskanować kod ponownie: aplikacja otworzy okno
logowania i wyśle powiadomienie, a do zalogowania niczego nie sprawdza. Jeśli masz Profil Zaufany i iPhone'a,
aplikacja może logować się sama, odczytując kod SMS z Wiadomości na Macu.

1. Na iPhonie wejdź w **Ustawienia → Aplikacje → Wiadomości → Przekazywanie SMS-ów** i zaznacz swojego Maca.
   Kody Profilu Zaufanego muszą przychodzić SMS-em, a nie jako powiadomienia w mObywatelu.
2. W PrawkoMac otwórz **Ustawienia → Logowanie**, wybierz **Profil Zaufany**, wpisz login i hasło i kliknij **Zapisz**.
3. W **Ustawienia systemowe → Prywatność i ochrona → Pełny dostęp do dysku** włącz **PrawkoMac**
   (jeśli nie ma go na liście, dodaj przyciskiem +), a potem uruchom aplikację ponownie.

Po odrzuceniu hasła lub kodu aplikacja nie próbuje ponownie, żeby nie zablokować konta. Po innych błędach próbuje do 3 razy
z rzędu, co 5 minut, a potem pokazuje okno logowania.

> **Zanim to włączysz.** Hasło i kody SMS są wtedy na jednym komputerze, więc kto przejmie odblokowanego Maca, może użyć
> Twojego Profilu Zaufanego, także do podpisywania pism. macOS nie pozwala udostępnić samych SMS-ów, dlatego potrzebna jest
> zgoda na odczyt wszystkich plików. Aplikacja czyta tylko Wiadomości i szuka w nich kodu Profilu Zaufanego.

## Niskie zużycie

PrawkoMac może działać cały dzień w tle. Pomiar na Macu z M2 Pro i macOS 27:

| | |
| --- | --- |
| Procesor między sprawdzeniami | 0% |
| Pamięć aplikacji | około 60 MB |
| Pamięć razem z procesami pomocniczymi macOS | około 80 MB |
| Miejsce na dysku | 1,5 MB |

- **Między sprawdzeniami czeka jeden zegar.** System może go przesunąć o 30 sekund, żeby nie budzić procesora osobno.
- **Sprawdzenie to dwa krótkie zapytania**, bez otwierania strony portalu. W przerwach dłuższych niż 10 minut dochodzi jedno, które podtrzymuje sesję.
- **Przeglądarka działa tylko w oknie logowania lub rezerwacji** i wtedy pamięci potrzeba więcej. Okno logowania mObywatelem zamyka się samo po 6 minutach.
- **Bieżące zużycie pamięci widać na dole menu.** Mierzone jest tylko wtedy, gdy menu jest otwarte.

Jeszcze oszczędniej będzie, gdy w **Ustawienia → Szukanie** wybierzesz rzadsze sprawdzanie.

## Co warto wiedzieć

- **Uśpiony Mac nie sprawdza terminów.** Zrobi to zaraz po wybudzeniu. W **Ustawienia → Ogólne** możesz zabronić usypiania
  podczas szukania. Działa to tylko na zasilaczu i przy otwartej klapie, a ekran może zgasnąć.
- **Aplikacja może startować razem z Makiem.** Włączysz to w tej samej karcie. Po starcie trzeba się zalogować, chyba że używasz Profilu Zaufanego.
- **Portal pozwala na około 10 wyszukiwań na godzinę.** Aplikacja sama pilnuje limitu i zostawia jedno wyszukiwanie na otwarcie
  formularza. „Sprawdź teraz” i każdy zapis ustawień też go zużywają.
- **Portal pokazuje terminy dopiero od pojutrza**, więc data obecnego egzaminu musi być późniejsza.
- **To nieoficjalny program.** Nie jest związany z portalem, WORD-ami ani firmą Apple i korzystasz z niego na własną odpowiedzialność.

## Prywatność

- Aplikacja łączy się tylko z portalem i stronami logowania, a przy włączonych powiadomieniach na telefon także z ntfy.sh.
- Do ntfy.sh trafia treść powiadomień (ośrodek, data, godzina), bez numeru PKK.
- Ustawienia, w tym numer PKK, są zapisane tylko na Twoim Macu. Sesja portalu jest w pamięci i znika po zamknięciu aplikacji.
- Hasło Profilu Zaufanego leży wyłącznie w Pęku kluczy i znika z niego, gdy wrócisz do logowania mObywatelem.
  Kodów SMS aplikacja nie zapisuje.

## Gdy coś nie działa

| Problem | Rozwiązanie |
| --- | --- |
| Nie widać ikony na pasku menu | Może być schowana pod wcięciem ekranu. Otwórz aplikację jeszcze raz, a pokaże ustawienia. |
| Okno z kodem QR się zamknęło | Kliknij ikonę i wybierz „Zaloguj się (mObywatel)…”. |
| „Limit portalu, przerwa do…” | Poczekaj. Aplikacja sama wznowi szukanie o podanej godzinie. |
| „Nie ma dostępu do hasła Profilu Zaufanego” | Wpisz hasło ponownie w Ustawienia → Logowanie. |
| „Aplikacja nie ma dostępu do SMS-ów” | Włącz pełny dostęp do dysku i uruchom aplikację ponownie. Po aktualizacji usuń stary wpis przyciskiem − i dodaj aplikację od nowa. |
| Brak powiadomień na telefonie | Sprawdź, czy temat w ntfy jest taki sam jak w ustawieniach i czy przełączniki są włączone. |

Dziennik z ostatniej godziny, przydatny przy zgłaszaniu błędu:

```bash
/usr/bin/log show --last 1h --predicate 'subsystem == "local.prawkomac"'
```

**Aktualizacja.** Zakończ aplikację, przenieś starą do Kosza i zainstaluj nową tak samo jak za pierwszym razem. Ustawienia zostaną.
Jeśli logujesz się Profilem Zaufanym, włącz ponownie pełny dostęp do dysku i pozwól na użycie hasła z Pęku kluczy, gdy macOS o to zapyta.

**Odinstalowanie.** Jeśli używasz Profilu Zaufanego, najpierw przełącz logowanie na mObywatel i zapisz, żeby usunąć hasło z Pęku kluczy.
Potem zakończ aplikację i przenieś ją do Kosza.

## Dla programistów

Aplikacja jest napisana w Swifcie, bez zewnętrznych bibliotek. Testy, inaczej niż budowanie, wymagają na Macu pełnego Xcode:

```bash
DEVELOPER_DIR=/Applications/Xcode.app swift test
```

| Miejsce | Zawartość |
| --- | --- |
| `Sources/Core` | wyszukiwanie, limity, daty, sesja, kody SMS (działa i testuje się też na Linuksie) |
| `Sources/App` | pasek menu, okna, powiadomienia |
| `Resources` | lista ośrodków, ikona (rysuje ją `icon.swift`) i `page.js`, czyli kroki wykonywane na stronie portalu |

Jeśli portal zmieni wygląd i automat przestanie klikać, poprawki robi się w `Resources/page.js`.

## Licencja i autorzy

Kod jest dostępny na [licencji MIT](LICENSE). Mac i macOS to znaki towarowe Apple Inc.

Autorem PrawkoMac jest Bartosz Sarnowski. To napisana od nowa w Swifcie wersja projektu
[info-kierowca-notifier](https://github.com/FilipNowakowicz/info-kierowca-notifier), którego autorem jest Filip Nowakowicz.
