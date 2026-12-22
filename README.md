# PrawkoMac: wcześniejszy termin egzaminu na prawo jazdy

Darmowa aplikacja open source na Maca, która szuka wolnych terminów egzaminu na prawo jazdy w WORD-ach przez info-kierowca.pl.
Gdy pojawi się termin przed Twoim obecnym egzaminem, powiadamia na Macu i telefonie i otwiera formularz
nowej rezerwacji na właściwym dniu albo zmianę terminu istniejącej. Działa z paska menu, na teorię i praktykę.

*Free, open-source macOS menu bar app that watches info-kierowca.pl for earlier Polish driving exam slots.*

To napisana od nowa w Swifcie wersja projektu
[info-kierowca-notifier](https://github.com/FilipNowakowicz/info-kierowca-notifier) (MIT, Filip Nowakowicz).
Nie jest to oficjalna aplikacja portalu ani firmy Apple. Mac i macOS to znaki towarowe Apple Inc.

> **Stan:** na Macu działają kompilacja, logowanie przez mObywatel, automatyczne logowanie Profilem Zaufanym z kodem SMS
> i wyszukiwanie terminów. Klikanie w formularzu nowej rezerwacji sprawdzono tylko na jego makiecie.

## Instalacja

Potrzebny jest macOS 13 lub nowszy.

**Na Macu.** Skopiuj ten folder i w Terminalu, będąc w nim, wpisz:

```bash
xcode-select --install
bash build.sh
mv "build/PrawkoMac.app" /Applications/
open "/Applications/PrawkoMac.app"
```

Pierwsze polecenie instaluje darmowe narzędzia Apple. Jeśli już je masz, wypisze błąd, który można zignorować.
Pełny Xcode nie jest potrzebny.

**Bez Maca pod ręką.** Po umieszczeniu projektu w repozytorium na GitHubie akcja „build” zbuduje aplikację sama. Gotowy plik
jest na stronie przebiegu, w sekcji Artifacts. Aplikacja nie ma płatnego podpisu Apple, więc po pobraniu macOS
zablokuje pierwsze uruchomienie. Odblokujesz ją w Ustawienia systemowe → Prywatność i ochrona → Otwórz mimo to.

## Pierwsze uruchomienie

1. W oknie z kodem QR zeskanuj go aplikacją mObywatel. Aplikacja sama przechodzi do tego ekranu.
2. W ustawieniach sprawdź numer PKK, wybierz ośrodki i podaj datę obecnego egzaminu.
   Jeśli nie masz jeszcze egzaminu, podaj datę, przed którą chcesz zdawać.
3. Powiadomienia na telefon: zainstaluj aplikację [ntfy](https://ntfy.sh) i zasubskrybuj temat z ustawień.
   Nie chcesz ich? Wyłącz w ustawieniach „Ogólne” oba powiadomienia na telefon, a do ntfy nic nie zostanie wysłane.

Dalej wszystko jest pod ikoną samochodu na pasku menu.

## Automatyczne logowanie Profilem Zaufanym

Zamiast skanować kod co godzinę, możesz pozwolić aplikacji logować się samej: wpisuje hasło, odczytuje kod
z aplikacji Wiadomości i wraca do szukania.

1. Na iPhonie włącz Ustawienia → Aplikacje → Wiadomości → Przekazywanie SMS-ów i zaznacz tego Maca. Kody muszą przychodzić
   SMS-em, a nie jako powiadomienia w mObywatelu.
2. W ustawieniach aplikacji wybierz logowanie „Profil Zaufany” i podaj login oraz hasło.
3. W Ustawienia systemowe → Prywatność i ochrona → Pełny dostęp do dysku włącz „PrawkoMac” i uruchom
   aplikację ponownie.

Okno logowania pojawia się tylko wtedy, gdy automat sobie nie poradzi. Po odrzuceniu hasła lub kodu nie próbuje ponownie,
żeby nie zablokować konta. Po innych błędach próbuje do 3 razy z rzędu, co 5 minut.

**Zanim włączysz.** Hasło i kody SMS są wtedy na jednym komputerze, więc kto przejmie odblokowanego Maca, może użyć
Twojego Profilu Zaufanego, także do podpisywania pism. Pełny dostęp do dysku pozwala aplikacji czytać wszystkie Twoje pliki,
bo macOS nie udostępnia samych SMS-ów. Po każdej nowej wersji aplikacji trzeba go włączyć od nowa (usuń stary wpis
przyciskiem − i dodaj aplikację jeszcze raz), a macOS może też zapytać o zgodę na użycie hasła z Pęku kluczy.

## Co warto wiedzieć

- **Logowanie mniej więcej co godzinę.** Po tym czasie portal kończy sesję, a mObywatel wymaga zeskanowania kodu.
  Aplikacja pokaże wtedy okno logowania i wyśle powiadomienie. Do zalogowania niczego nie sprawdza.
  Z Profilem Zaufanym zaloguje się sama.
- **Uśpiony Mac nie sprawdza terminów.** Sprawdzi zaraz po wybudzeniu. W ustawieniach możesz zabronić usypiania podczas
  szukania. Działa to tylko na zasilaczu i przy otwartej klapie; ekran może zgasnąć. Gdy sesja wygaśnie, Mac znów
  może zasnąć.
- **Limit portalu to około 10 wyszukiwań na godzinę.** Aplikacja sama go pilnuje, dlatego najkrótszy odstęp to 7 minut,
  a jedno wyszukiwanie zostaje na otwarcie formularza. „Sprawdź teraz” i każdy zapis ustawień też zużywają limit.
- **Zmiana istniejącej rezerwacji.** Po wybraniu tej opcji w ustawieniach aplikacja znajduje Twoją rezerwację
  po dacie obecnego egzaminu, klika „Zmień termin” i „Zmień termin rezerwacji” i zatrzymuje się na liście wolnych terminów.
  Nowy termin wybierasz i potwierdzasz sam; szukany jest w tytule okna. Potem wpisz nową datę egzaminu w ustawieniach.
- **Rezerwowanie bez pytania jest domyślnie wyłączone.** Po włączeniu tworzy prawdziwą rezerwację, którą trzeba szybko
  opłacić. Poprzedni egzamin nie jest odwoływany.
- **Prywatność.** Sesja jest tylko w pamięci i znika po zamknięciu aplikacji. Ustawienia, w tym numer PKK, są zapisane
  na Macu. Hasło Profilu Zaufanego leży tylko w Pęku kluczy i znika z niego, gdy wrócisz do mObywatela. Kodów SMS
  aplikacja nie zapisuje. Do ntfy.sh trafia treść powiadomień (ośrodek, data, godzina), bez numeru PKK. Kto zna temat ntfy, może je
  czytać, więc go nie udostępniaj.

## Zużycie baterii

Między sprawdzeniami działa jeden zegar, a system może go przesunąć o 30 sekund, żeby połączyć go z innymi zadaniami.
Sprawdzenie to dwa krótkie zapytania. W przerwach dłuższych niż 10 minut dochodzi jedno, które podtrzymuje sesję.
Przeglądarka (systemowy WebKit) istnieje tylko w otwartym oknie logowania lub rezerwacji. Okno logowania zamyka się
samo po 6 minutach. Menu powstaje dopiero po kliknięciu, a zużycie pamięci na jego dole jest mierzone tylko wtedy,
gdy menu jest otwarte.

## Czego tu nie ma

W porównaniu z oryginałem brakuje: odczytu kodów SMS z telefonu z Androidem, Telegrama, Pushovera, panelu w przeglądarce, wysyłania
kodu QR na telefon oraz pracy na serwerze.

## Gdy coś nie działa

Dziennik z ostatniej godziny:

```bash
log show --last 1h --predicate 'subsystem == "local.prawkomac"'
```

Jeśli portal zmieni wygląd i automat przestanie klikać, poprawki robi się w `Resources/page.js`.

| Miejsce | Zawartość |
| --- | --- |
| `Sources/Core` | wyszukiwanie, limity, daty, sesja, kody SMS (działa i testuje się też na Linuksie: `swift test`) |
| `Sources/App` | pasek menu, okna, powiadomienia |
| `Resources` | lista ośrodków, kroki wykonywane na stronie portalu i ikona (rysuje ją `icon.swift`) |
