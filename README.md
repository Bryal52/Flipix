<p align="center">
  <img src="docs/icon.png" width="140" alt="Flipix">
</p>

<h1 align="center">Flipix</h1>

<p align="center">
  <b>Исправляет текст, набранный не в той раскладке: ghbdtn → привет</b><br>
  дважды нажали Option — слово переписано и раскладка переключена · без интернета, без телеметрии, без обновлений
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4?logo=windows" alt="Windows 10 / 11">
  <img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" alt="Swift 6">
  <img src="https://img.shields.io/badge/.NET-10-512BD4?logo=dotnet&logoColor=white" alt=".NET 10">
  <img src="https://img.shields.io/badge/%D1%81%D0%B5%D1%82%D1%8C-%D0%BD%D0%B8%D0%BA%D0%BE%D0%B3%D0%B4%D0%B0-7C3AED" alt="Сеть: никогда">
  <img src="https://img.shields.io/badge/%D0%B7%D0%B0%D0%B2%D0%B8%D1%81%D0%B8%D0%BC%D0%BE%D1%81%D1%82%D0%B8-0-7C3AED" alt="Зависимостей: 0">
  <a href="https://github.com/Bryal52/Flipix/releases/latest"><img src="https://img.shields.io/badge/%D0%B2%D0%B5%D1%80%D1%81%D0%B8%D1%8F-1.0.0-A855F7" alt="Версия 1.0.0"></a>
</p>

<p align="center">
  <a href="https://github.com/Bryal52/Flipix/releases/latest/download/Flipix-1.0.0.dmg"><img src="https://img.shields.io/badge/%D0%A1%D0%BA%D0%B0%D1%87%D0%B0%D1%82%D1%8C_%D0%B4%D0%BB%D1%8F_macOS-1.0.0-000000?style=for-the-badge&logo=apple&logoColor=white" alt="Скачать для macOS" height="36"></a>
  &nbsp;
  <a href="https://github.com/Bryal52/Flipix/releases/latest/download/Flipix-1.0.0-Setup.exe"><img src="https://img.shields.io/badge/%D0%A1%D0%BA%D0%B0%D1%87%D0%B0%D1%82%D1%8C_%D0%B4%D0%BB%D1%8F_Windows-1.0.0-0078D4?style=for-the-badge&logo=windows&logoColor=white" alt="Скачать для Windows" height="36"></a>
</p>

<p align="center">
  <a href="https://github.com/Bryal52/Flipix/releases/latest/download/Flipix-1.0.0-windows-x64-portable.zip">Windows без установки (zip)</a>
</p>

<p align="center">
  <img src="docs/screenshots/general.png" width="560" alt="Настройки Flipix">
</p>

---

## ✨ О программе

Flipix живёт в строке меню (на Windows — в трее) и помнит, что вы только что напечатали. Набрали «ghbdtn», забыв переключить раскладку, — дважды нажмите Option, и слово превратится в «привет», а раскладка переключится сама. Нажмите ещё раз — вернётся как было.

Это аналог Punto Switcher и RuSwitcher, написанный так, чтобы ему можно было доверять: программа, которая видит каждое нажатие клавиши, не должна выходить в интернет.

## 🔒 Приватность — главное отличие

- **Ни одного обращения к сети.** Нет проверки обновлений, статистики, аналитики и «облака». `build.sh` проверяет исходники и готовый бинарник и **не соберёт** программу, если в ней появится хоть один сетевой вызов.
- **Сеть закрыта ядром macOS.** При запуске Flipix навсегда отказывается от сети, записи файлов, запуска других программ и открытия ссылок (`Lockdown.swift`). Даже если в процесс попадёт чужой код, соединиться он не сможет. Без этого запрета Flipix не запустится. На Windows то же самое делает фильтр ядра (Windows Filtering Platform, `Lockdown.cs`): при первом запуске система один раз попросит права администратора. Он работает, даже если брандмауэр Windows выключен.
- **Ноль зависимостей.** На Mac — только Swift и фреймворки Apple (десять файлов в `Sources/Flipix`), на Windows — только .NET и сама Windows (`windows/Flipix.Windows`). Весь код можно прочитать за вечер.
- **Набранное — только в памяти.** Последние ~120 нажатий текущей фразы. Буфер стирается при щелчке мышью, стрелках, Enter, сочетаниях клавиш и смене приложения. На диск пишутся только настройки.
- **Пароли.** Поля паролей macOS скрывает от всех программ. На Windows Flipix сам пропускает стандартные поля паролей; поля в браузерах Windows отличить не даёт.
- **Словари офлайн.** Для автоисправления используется встроенная проверка орфографии macOS или Windows.

## 🚀 Возможности

### ⌥⌥ Исправить последнее слово
Дважды Option на Mac, дважды Alt на Windows (можно выбрать Shift, Control, Command/Win, левую или правую клавишу, одиночное нажатие). Меню программы и «Пуск» при этом не открываются. Если ничего не набрано — исправляется слово перед курсором.

### 🖍 Исправить выделенный текст
Выделите текст и нажмите то же сочетание. Каждое слово переворачивается по своему алфавиту, так что смешанный текст тоже исправляется. **Умная конвертация** меняет только слова, набранные не в той раскладке, а правильные оставляет.

### ⚡ Автоисправление при наборе
По желанию: слово, которого нет в словаре, но которое есть в другой раскладке, исправляется после пробела. Отменили исправление — Flipix запомнит это слово и больше его не тронет.

### 🔠 Смена регистра и раскладки
Отдельные сочетания: слово → Слово → СЛОВО и просто переключение раскладки.

### 🚫 Исключения
Приложения, где Flipix не работает (добавить текущее можно прямо из меню), и списки слов «никогда не исправлять» и «всегда исправлять».

### 🏳️ Значок в строке меню
Знак Flipix или флаг текущей раскладки — белый, в стиле системных значков, или цветной. Раскладку можно запоминать для каждого приложения.

<p align="center">
  <img src="docs/screenshots/exceptions.png" width="480" alt="Исключения">
</p>

## 📥 Установка

### macOS

Откройте `Flipix-1.0.0.dmg` и перетащите Flipix в «Программы». Программа подписана локально, поэтому при первом запуске macOS может её не открыть: щёлкните правой кнопкой → «Открыть» или выполните `xattr -dr com.apple.quarantine /Applications/Flipix.app`.

Затем выдайте доступ: *Системные настройки → Конфиденциальность и безопасность → Универсальный доступ → Flipix*. Без него Flipix не видит клавиатуру. Перезапуск не нужен.

Если у вас запущен RuSwitcher или Punto Switcher — закройте его, иначе обе программы будут исправлять одни и те же слова.

### Windows

Запустите `Flipix-1.0.0-Setup.exe` или распакуйте portable zip. При первом запуске Flipix попросит права администратора, чтобы закрыть себе интернет. Программа не подписана, поэтому SmartScreen может предупредить: «Подробнее» → «Выполнить в любом случае». Flipix появится в трее; если значка не видно — он в скрытых значках у часов.

Для автоисправления нужен словарь русского языка: *Параметры → Время и язык → Язык и регион → Русский → Языковые параметры → «Проверка орфографии»*. Если Punto Switcher запущен — Flipix предложит его закрыть.

## 🛠 Сборка из исходников

```sh
./build.sh      # тесты, проверка «нет сети», Flipix.app в /Applications и dist/Flipix-<версия>.dmg
```

```sh
Flipix --selftest           # проверки конвертации на раскладках этого Mac
Flipix --snapshot DIR       # окна настроек в PNG
```

Windows собирается в GitHub Actions (`.github/workflows/windows.yml`): проверка «нет сети», самотест на настоящей Windows, установщик Inno Setup. Локально тоже собирается, даже на Mac: `dotnet build windows/Flipix.Windows`.

Swift 6 · AppKit · без Xcode, хватает Command Line Tools. Windows: C# · .NET 10 · WinForms. Иконка и котик рисуются кодом: `tools/make-icon.swift`, `tools/make-kitten.swift`.

## ☕ Поддержать автора

<img src="Resources/donate/kitten.png" width="120" align="right" alt="Котик">

Flipix бесплатный и таким останется. Если хочется угостить автора кофе — в меню Flipix (и в трее на Windows) есть пункт «Поддержать автора ☕». Спасибо!

<br clear="right">
