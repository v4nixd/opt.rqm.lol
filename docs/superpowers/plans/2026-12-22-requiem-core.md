# Requiem Optimizer: план 1, ядро

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** рабочая прога по команде `irm https://opt.rqm.lol | iex`: меню на двух языках, установка обычных программ через winget, настройки Windows с откатом, батник и обновление.

**Architecture:** исходники лежат частями в `src/`, каталог пунктов в JSON. `build.ps1` склеивает их в один `dist/requiem.ps1`, Railway раздаёт его через Caddy. Логика (каталог, выбор, план, откат, кадр меню) написана чистыми функциями и тестируется без изменений в системе.

**Tech Stack:** Windows PowerShell 5.1, Pester 5 (только для разработки), winget, Docker + Caddy на Railway.

**Spec:** [design.md](../../../design.md), состав пунктов: [preset-draft.md](../../../preset-draft.md)

## Все планы

Дизайн разбит на пять планов. Каждый даёт работающую прогу, следующий добавляет к ней часть. Планы 2–5 пишутся после проб из задачи 1: от их итогов зависят команды.

| План | Что добавляет |
|---|---|
| **1. Ядро** | этот файл |
| 2. Windhawk | моды и экран их настроек |
| 3. Особые программы | Arke, Millennium, OBS, Helium по умолчанию и расширения, AyuGram, BatteryHub, NVIDIA App, eclean, замена «Ножниц», поиск устройств, автозапуск |
| 4. До Atlas | проверки ПК, Atlas Manager, сетевой драйвер, инструкция, FACEIT |
| 5. Проверка | полный проход на Windows 11, на Atlas, на ноутбуке |

## Global Constraints

- Код работает в Windows PowerShell 5.1. Нельзя: `??`, `?.`, тернарный оператор, `&&`, `ForEach-Object -Parallel`, `ConvertFrom-Json -AsHashtable`
- Поддержка: Windows 11 x64
- Имя: `Requiem Optimizer`. Папка: `%ProgramFiles%\Requiem Optimizer`. Данные лежат там же: `state.json` и `logs`
- Адрес только с `https://`: `irm https://opt.rqm.lol | iex`. Без него `irm` пойдёт по незащищённому HTTP
- Все функции с приставкой `Rqm`: `Get-RqmCatalog`
- Любой видимый текст есть на `ru` и `en`
- Цвета: фон `#0A0A0A`, текст `#D9D9D9`, приглушённый `#8A8A90`, рамка `#45454A`, выделенная строка `#474747`, акцент `#80CBC4`, успех `#A3C679`, внимание `#D5B05F`, ошибка `#C85E60`, ссылка `#6EBAD7`
- Файлы темы Vira в репозиторий не кладём, только значения цветов
- Ошибка одного пункта не останавливает остальные. «Готово» только после проверки результата
- Тесты не меняют настройки ПК разработчика: реестр только через `TestRegistry:`, файлы через `TestDrive:`
- Прогу целиком запускаем только в виртуальной машине

## Review Focus

1. Друг снял рекомендованную галочку, прошёл установку и открыл прогу снова: галочка остаётся снятой, пункт не применяется (задача 4)
2. `state.json` повреждён или обрезан: прога сохраняет его как `state.json.bad`, предупреждает и не откатывает наугад (задача 5)
3. Друг сам поменял настройку после проги, потом снял галочку: его значение остаётся (задача 6)
4. Обновление скачалось не полностью или не совпал SHA-256: остаётся старая версия (задача 10)
5. Окно терминала меньше 90×28 или его меняют во время работы: видна просьба увеличить окно, прога не падает (задача 8)

## Структура файлов

```
build.ps1                 сборка в dist/
catalog/catalog.json      пункты
catalog/strings.json      тексты интерфейса
src/10-text.ps1           языки
src/20-system.ps1         сведения о ПК
src/30-catalog.ps1        чтение и проверка каталога, выбор
src/40-state.ps1          state.json
src/50-registry.ps1       реестр и откат
src/55-custom.ps1         питание, игры в окне
src/60-winget.ps1         программы
src/70-runner.ps1         план и выполнение
src/80-render.ps1         кадр меню, без ввода и вывода
src/85-app.ps1            клавиши и цикл меню
src/90-bootstrap.ps1      права, установка, батник, обновление
src/99-main.ps1           одна строка: Start-Requiem
tests/*.Tests.ps1         тесты
Dockerfile, Caddyfile     выдача на Railway
docs/probes.md            итоги проб
```

---

### Task 1: Пробы в виртуальной машине

Самое рискованное проверяем до кода. Нужна виртуальная машина с Windows 11 25H2. VirtualBox у разработчика стоит, образ Windows и создание машины согласовать с пользователем.

**Files:** Create: `docs/probes.md`

**Interfaces:** Produces: ответы, на которых строятся планы 2 и 3, и список пунктов, которые Atlas уже делает сам.

- [ ] **Step 1:** Репозиторий: `git init`, перенести в него `design.md`, `preset-draft.md` и этот план, `.gitignore` со строкой `dist/`, коммит
- [ ] **Step 2:** Чистая Windows 11, снимок машины. Записать вывод `winget --version`
- [ ] **Step 3:** Windhawk 2.0.0-beta.1: тихая установка (`/S`). Затем `windhawk-cli.exe mod install taskbar-volume-control`, `mod settings write` с `{"middleClickToMute":0}` и остальными значениями из `mod settings get`, `mod settings get --json`. Записать команды, коды выхода и заданные вопросы
- [ ] **Step 4:** Arke: тихая установка, запуск, закрытие через `--quit`, правка `open_folders_in_arke` и `win_e_opens_arke` в `settings.json`, запуск. Проверить Win+E и двойной клик по папке, затем `--restore-explorer`
- [ ] **Step 5:** Steam без входа, распаковать `millennium-v3.8.0-windows-x86_64.zip` в папку Steam, добавить тему MetroSteam и плагин extendium с GitHub, включить в `config.json`. Проверить, видны ли они после запуска
- [ ] **Step 6:** Поставить Atlas 0.6.2. Записать `winget --version` и значения всех путей реестра из таблицы задачи 6. Отметить те, что уже равны нашим
- [ ] **Step 7:** Для каждой пробы записать в `docs/probes.md`: команда, результат, вывод «берём / берём запасной путь». Коммит

Если Step 3 не прошёл, план 2 пишется под Windhawk 1.7.3 и запись в реестр. На остальные задачи этого плана пробы 3–5 не влияют.

---

### Task 2: Сборка и тексты

**Files:** Create: `build.ps1`, `catalog/strings.json`, `src/10-text.ps1`, `src/99-main.ps1`, `tests/Build.Tests.ps1`, `tests/Text.Tests.ps1`

**Interfaces:** Produces:
- `build.ps1 [-Version <string>]` создаёт `dist/requiem.ps1` и `dist/version.json` вида `{"version":"1.0.0","sha256":"<hex в нижнем регистре>"}`
- в собранном файле есть строки `$RqmVersion`, `$RqmCatalogJson`, `$RqmStringsJson`
- `Get-RqmText([string]$Key, [string]$Lang) -> [string]`
- `Get-RqmDefaultLanguage([string]$Culture) -> 'ru'|'en'`

- [ ] **Step 1:** `Install-Module Pester -MinimumVersion 5.5 -Scope CurrentUser -Force -SkipPublisherCheck`: встроенный Pester 3.4 не подходит
- [ ] **Step 2: Тесты**

```powershell
It 'собирает файл, который разбирается без ошибок' {
    & "$root/build.ps1" -Version '1.2.3'
    $e = $null
    [void][Management.Automation.Language.Parser]::ParseFile("$root/dist/requiem.ps1", [ref]$null, [ref]$e)
    $e.Count | Should -Be 0
}
It 'пишет UTF-8 без BOM, иначе irm | iex ломается на первом символе' {
    [IO.File]::ReadAllBytes("$root/dist/requiem.ps1")[0] | Should -Not -Be 0xEF
}
It 'version.json совпадает с файлом' {
    $v = Get-Content "$root/dist/version.json" -Raw | ConvertFrom-Json
    $v.sha256 | Should -Be (Get-FileHash "$root/dist/requiem.ps1" -Algorithm SHA256).Hash.ToLower()
}
It 'у каждого текста есть ru и en' {
    $s = Get-Content "$root/catalog/strings.json" -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($p in $s.PSObject.Properties) { $p.Value.ru | Should -Not -BeNullOrEmpty; $p.Value.en | Should -Not -BeNullOrEmpty }
}
It 'выбирает язык' {
    Get-RqmDefaultLanguage 'uk-UA' | Should -Be 'ru'
    Get-RqmDefaultLanguage 'be-BY' | Should -Be 'ru'
    Get-RqmDefaultLanguage 'cs-CZ' | Should -Be 'en'
}
It 'неизвестный ключ возвращает сам ключ' { Get-RqmText 'no.such' 'ru' | Should -Be 'no.such' }
```

- [ ] **Step 3:** Запустить `powershell -NoProfile -Command "Invoke-Pester tests -Output Detailed"`, ожидается FAIL
- [ ] **Step 4:** Написать `build.ps1`: файлы `src/*.ps1` по имени, JSON вставляются как `@'…'@` перед ними. Скрипт должен работать и в PowerShell 7 на Linux: там его запускает Docker
- [ ] **Step 5:** Написать функции `10-text.ps1`. `99-main.ps1` содержит только `Start-Requiem`
- [ ] **Step 6:** Тесты проходят. Коммит `add build and texts`

---

### Task 3: Сведения о ПК и каталог

**Files:** Create: `src/20-system.ps1`, `src/30-catalog.ps1`, `catalog/catalog.json`, `tests/Catalog.Tests.ps1`

**Interfaces:** Produces:
- `Get-RqmSystemInfo() -> { Build:int; Edition:string; IsX64:bool; IsLaptop:bool; HasNvidia:bool; MonitorCount:int; IsAtlas:bool }`
- `Get-RqmCatalog([string]$Json) -> object[]`
- `Test-RqmCatalog([object[]]$Items) -> string[]`, пустой массив означает «ошибок нет»
- `Select-RqmVisible([object[]]$Items, $System) -> object[]`

Пункт каталога:

```json
{
  "id": "lightshot", "section": "apps", "parent": null,
  "default": true, "defaultLaptop": true, "when": [],
  "type": "winget", "data": { "packages": ["Skillbrains.Lightshot"] },
  "title": { "ru": "Lightshot", "en": "Lightshot" },
  "desc": { "ru": "Скриншоты по PrtSc.", "en": "Screenshots with PrtSc." }
}
```

`section`: `before`, `apps`, `mods`, `windows`. `type`: `winget`, `registry`, `custom`. `when`: `nvidia`, `multimonitor`, `laptop`; показывать, если верны все. `defaultLaptop` необязателен и заменяет `default` на ноутбуке.

- [ ] **Step 1: Тесты**

```powershell
It 'каталог в репозитории без ошибок' { Test-RqmCatalog $items | Should -BeNullOrEmpty }
It 'ловит повтор id' { (Test-RqmCatalog @($a, $a)) -join ' ' | Should -Match 'duplicate id: steam' }
It 'ловит несуществующего родителя' { (Test-RqmCatalog @($orphan)) -join ' ' | Should -Match 'unknown parent' }
It 'ловит пустой перевод' { (Test-RqmCatalog @($noEnglish)) -join ' ' | Should -Match 'missing en' }
It 'скрывает пункт NVIDIA без карты' { (Select-RqmVisible @($nv) $sysAmd).Count | Should -Be 0 }
It 'скрывает ребёнка вместе с родителем' { (Select-RqmVisible @($nv, $nvChild) $sysAmd).Count | Should -Be 0 }
```

- [ ] **Step 2:** Тесты падают
- [ ] **Step 3:** Написать функции. Источники: `CurrentBuildNumber` и `EditionID` из `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion`, `Win32_SystemEnclosure.ChassisTypes` (ноутбук: 8, 9, 10, 14, 30, 31, 32), `Win32_VideoController` с `VEN_10DE`, `[Windows.Forms.Screen]::AllScreens`, папка `%windir%\AtlasDesktop`
- [ ] **Step 4:** Внести программы. `[x]` означает `default: true`

| id | пакеты winget | |
|---|---|---|
| `steam` | `Valve.Steam` | [x] |
| `discord` | `Discord.Discord` | [x] |
| `helium` | `ImputNet.Helium` | [x] |
| `archivers` | `7zip.7zip`, `RARLab.WinRAR` | [x] |
| `vcredist` | `Microsoft.VCRedist.2015+.x64`, `Microsoft.VCRedist.2015+.x86` | [x] |
| `lightshot` | `Skillbrains.Lightshot` | [x] |
| `wiztree` | `AntibodySoftware.WizTree` | [x] |
| `fileconverter` | `AdrienAllard.FileConverter` | [x] |
| `eartrumpet` | `File-New-Project.EarTrumpet` | [x] |
| `translucenttb` | `CharlesMilette.TranslucentTB` | [x] |
| `everything` | `voidtools.Everything`, `srwi.EverythingToolbar.Launcher` | [ ] |
| `qbittorrent` | `qBittorrent.qBittorrent` | [ ] |
| `hwinfo` | `REALiX.HWiNFO` | [ ] |
| `afterburner` | `Guru3D.Afterburner` | [ ] |
| `epic` | `EpicGames.EpicGamesLauncher` | [ ] |
| `ea` | `ElectronicArts.EADesktop` | [ ] |
| `ubisoft` | `Ubisoft.Connect` | [ ] |
| `battlenet` | `Blizzard.BattleNet` | [ ] |
| `gog` | `GOG.Galaxy` | [ ] |
| `ghub` | `Logitech.GHUB` | [ ] |
| `steelseries` | `SteelSeries.GG` | [ ] |

Описания взять из `preset-draft.md`. Riot переносится в план 3: в winget есть только установщики отдельных игр.

- [ ] **Step 5:** Тесты проходят. Коммит `add catalog and system info`

---

### Task 4: Выбор галочек

**Files:** Modify: `src/30-catalog.ps1`. Test: `tests/Selection.Tests.ps1`

**Interfaces:** Produces:
- `New-RqmSelection([object[]]$Items, $System, [hashtable]$Saved) -> [hashtable]` id → bool
- `Set-RqmSelection([hashtable]$Selection, [object[]]$Items, [string]$Id, [bool]$Value) -> void`

- [ ] **Step 1: Тесты**

```powershell
It 'первый запуск берёт пресет' { (New-RqmSelection $items $pc @{})['steam'] | Should -BeTrue }
It 'снятая раньше галочка остаётся снятой' { (New-RqmSelection $items $pc @{ steam = $false })['steam'] | Should -BeFalse }
It 'новый пункт каталога получает значение пресета' { (New-RqmSelection $items $pc @{ steam = $false })['discord'] | Should -BeTrue }
It 'ноутбук использует defaultLaptop' { (New-RqmSelection $items $laptop @{})['power-plan'] | Should -BeFalse }
It 'снятый родитель снимает детей' { Set-RqmSelection $s $items 'parent' $false; $s['child'] | Should -BeFalse }
It 'отмеченный ребёнок отмечает родителя' { Set-RqmSelection $s $items 'child' $true; $s['parent'] | Should -BeTrue }
```

- [ ] **Step 2:** Тесты падают → написать функции → тесты проходят. Коммит `add selection rules`

---

### Task 5: Состояние

**Files:** Create: `src/40-state.ps1`, `tests/State.Tests.ps1`

**Interfaces:** Produces:
- `Get-RqmState([string]$Path) -> { Lang:string; Selection:hashtable; Applied:hashtable; Warning:string }`. `Applied`: id → массив записей отката
- `Save-RqmState($State, [string]$Path) -> void`

- [ ] **Step 1: Тесты**

```powershell
It 'нет файла: пустое состояние' { (Get-RqmState 'TestDrive:\none.json').Applied.Count | Should -Be 0 }
It 'сохраняет и читает без потерь' {
    $s = Get-RqmState $path; $s.Selection['steam'] = $false
    $s.Applied['w1'] = @(@{ path = 'HKCU:\X'; name = 'A'; existed = $false; oldKind = $null; oldValue = $null; newValue = 0 })
    Save-RqmState $s $path; $r = Get-RqmState $path
    $r.Selection['steam'] | Should -BeFalse
    $r.Applied['w1'][0].existed | Should -BeFalse
}
It 'битый файл уходит в .bad с предупреждением' {
    Set-Content $path '{"Applied":'
    (Get-RqmState $path).Warning | Should -Not -BeNullOrEmpty
    Test-Path "$path.bad" | Should -BeTrue
}
```

- [ ] **Step 2:** Тесты падают → написать функции. Запись через временный файл рядом и `[IO.File]::Replace`, чтобы выключение ПК не оставило половину файла. JSON превращать в hashtable своей функцией → тесты проходят. Коммит `add state file`

---

### Task 6: Настройки Windows и откат

**Files:** Create: `src/50-registry.ps1`, `src/55-custom.ps1`, `tests/Registry.Tests.ps1`. Modify: `catalog/catalog.json`

**Interfaces:** Produces:
- `Set-RqmRegistry([object[]]$Values, [object[]]$Previous) -> object[]` записи отката. `$Previous` не пуст, если пункт уже применялся: старые значения из него не перезаписываются
- `Undo-RqmRegistry([object[]]$Records) -> { Restored:int; Kept:int }`
- `Test-RqmRegistry([object[]]$Values) -> bool`
- `Invoke-RqmCustom([string]$Id, [string]$Action, [object[]]$Records) -> object[]`, `$Action`: `apply`, `undo`, `test`

- [ ] **Step 1: Тесты**

```powershell
It 'запоминает, что значения не было, и удаляет его при откате' {
    $r = Set-RqmRegistry @(@{ path = $k; name = 'A'; kind = 'DWord'; value = 0 }) @()
    $r[0].existed | Should -BeFalse
    [void](Undo-RqmRegistry $r)
    (Get-Item $k).GetValueNames() | Should -Not -Contain 'A'
}
It 'возвращает старое значение и его тип' {
    New-ItemProperty $k 'B' -Value '400' -PropertyType String
    [void](Undo-RqmRegistry (Set-RqmRegistry @(@{ path = $k; name = 'B'; kind = 'String'; value = '100' }) @()))
    (Get-ItemProperty $k).B | Should -Be '400'
    (Get-Item $k).GetValueKind('B') | Should -Be 'String'
}
It 'повторное применение не затирает исходное значение' {
    New-ItemProperty $k 'C' -Value 5 -PropertyType DWord
    $v = @(@{ path = $k; name = 'C'; kind = 'DWord'; value = 0 })
    $second = Set-RqmRegistry $v (Set-RqmRegistry $v @())
    $second[0].oldValue | Should -Be 5
}
It 'не трогает то, что человек поменял сам' {
    $r = Set-RqmRegistry @(@{ path = $k; name = 'D'; kind = 'DWord'; value = 0 }) @()
    Set-ItemProperty $k 'D' 7
    (Undo-RqmRegistry $r).Kept | Should -Be 1
    (Get-ItemProperty $k).D | Should -Be 7
}
It 'строка DirectX меняет только свой ключ' {
    Merge-RqmDirectXSettings 'AutoHDREnable=0;VRROptimizeEnable=0;' 'SwapEffectUpgradeEnable' '1' |
        Should -Be 'AutoHDREnable=0;VRROptimizeEnable=0;SwapEffectUpgradeEnable=1;'
}
```

- [ ] **Step 2:** Тесты падают → написать функции → тесты проходят
- [ ] **Step 3:** Внести пункты. `Adv` = `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced`. Тип `DWord`, если не указано другое

| id | значения | |
|---|---|---|
| `w1` | `Adv\TaskbarAl`=0 | [x] |
| `w2` | `Adv\ShowTaskViewButton`=0, `Adv\TaskbarMn`=0, `Adv\ShowCopilotButton`=0, `HKCU:\Software\Microsoft\Windows\CurrentVersion\Search\SearchboxTaskbarMode`=0, `HKLM:\SOFTWARE\Policies\Microsoft\Dsh\AllowNewsAndInterests`=0 | [x] |
| `w3` | `Adv\TaskbarDeveloperSettings\TaskbarEndTask`=1 | [x] |
| `w4` | `Adv\Start_Layout`=1, `Adv\Start_IrisRecommendations`=0, `Adv\Start_TrackDocs`=0 | [x] |
| `w5` | `HKCU:\Software\Policies\Microsoft\Windows\Explorer\DisableSearchBoxSuggestions`=1, `HKCU:\Software\Microsoft\Windows\CurrentVersion\Search\BingSearchEnabled`=0 | [x] |
| `w6` | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize`: `AppsUseLightTheme`=0, `SystemUsesLightTheme`=0, `EnableTransparency`=1 | [x] |
| `w7` | `HKCU:\Control Panel\Desktop\JPEGImportQuality`=100 | [ ] |
| `w8` | `HKCU:\Control Panel\Desktop\MenuShowDelay`="100" String | [x] |
| `w9` | `Adv\HideFileExt`=0 | [x] |
| `w10` | `Adv\Hidden`=1 | [x] |
| `w11` | `HKCU:\Control Panel\Mouse`: `MouseSpeed`, `MouseThreshold1`, `MouseThreshold2`="0" String | [x] |
| `w12` | `HKCU:\Control Panel\Accessibility\StickyKeys\Flags`="506" String | [x] |
| `w13` | `Adv\DisallowShaking`=1 | [x] |
| `w15` | `HKCU:\Software\Microsoft\Clipboard\EnableClipboardHistory`=1 | [x] |
| `w16` | `HKCU:\System\GameConfigStore\GameDVR_Enabled`=0, `HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR\AppCaptureEnabled`=0, `HKCU:\Software\Microsoft\GameBar\UseNexusForGameBarEnabled`=0 | [x] |
| `w17` | `HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\HwSchMode`=2 | [x] |
| `w18` | custom `windowed-games`: `SwapEffectUpgradeEnable=1` в `HKCU:\Software\Microsoft\DirectX\UserGpuPreferences\DirectXUserGlobalSettings` | [x] |
| `power-plan` | custom: `powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c`, запомнить прежний GUID. `defaultLaptop: false` | [x] |

Виджеты выключаем политикой: по нашим данным, запись `TaskbarDa` Windows защищает. Поле `after` у пункта: `explorer` (w1–w6, w9, w10, w13), `signout` (w7, w8, w11, w12), `reboot` (w17). Пункты, которые по пробе из задачи 1 уже делает Atlas, остаются: на обычной Windows они нужны.

- [ ] **Step 4:** Все тесты проходят. Коммит `add windows tweaks with undo`

---

### Task 7: Программы и выполнение

**Files:** Create: `src/60-winget.ps1`, `src/70-runner.ps1`, `tests/Runner.Tests.ps1`

**Interfaces:**
- Consumes: функции задач 4–6
- Produces:
  - `Install-RqmPackage([string]$PackageId) -> { Ok:bool; Message:string }`
  - `Test-RqmPackage([string]$PackageId) -> bool`
  - `Initialize-RqmWinget() -> bool`
  - `New-RqmPlan([object[]]$Items, [hashtable]$Selection, $State) -> object[]` из `{ Item; Action }`, `Action`: `install`, `apply`, `undo`
  - `Invoke-RqmPlan([object[]]$Plan, $State, [string]$StatePath, [scriptblock]$OnProgress) -> object[]` из `{ Id; Status; Message; After }`, `Status`: `done`, `skipped`, `error`

- [ ] **Step 1: Тесты** (`Install-RqmPackage` и `Test-RqmPackage` через `Mock`)

```powershell
It 'снятая настройка, которую применяли, откатывается' { (New-RqmPlan $items @{ w1 = $false } $applied)[0].Action | Should -Be 'undo' }
It 'снятая настройка, которую не применяли, не попадает в план' { @(New-RqmPlan $items @{ w1 = $false } $empty).Count | Should -Be 0 }
It 'снятая программа не удаляется' { @(New-RqmPlan $items @{ steam = $false } $empty).Count | Should -Be 0 }
It 'ошибка не останавливает остальные' { ($r | Where-Object Id -eq 'discord').Status | Should -Be 'done' }
It 'ребёнок упавшего родителя пропущен' { ($r | Where-Object Id -eq 'child').Status | Should -Be 'skipped' }
It 'установщик вернул успех, но программы нет: ошибка' { ($r | Where-Object Id -eq 'steam').Status | Should -Be 'error' }
It 'уже установленное не ставится снова' { Should -Invoke Install-RqmPackage -Times 0 }
It 'состояние сохраняется после каждого пункта' { Should -Invoke Save-RqmState -Times $plan.Count }
```

- [ ] **Step 2:** Тесты падают → написать функции → тесты проходят
  - установка: `winget install --id <id> -e --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity`
  - проверка: `winget list --id <id> -e`, код выхода 0
  - порядок: `install`, `apply`, `undo`, внутри групп порядок каталога, родитель раньше ребёнка
  - без winget: пакет `Microsoft.DesktopAppInstaller` и его зависимости из последнего релиза `microsoft/winget-cli`, сверка SHA-256 из данных релиза, `Add-AppxPackage`
  - журнал: `%ProgramData%\Requiem Optimizer\logs\<дата-время>.log`, вывод winget целиком, имя пользователя в путях заменять на `%USERNAME%`
  - параллельные загрузки в этом плане не делаем: winget качает и ставит сам
- [ ] **Step 3:** Коммит `add app install and runner`

---

### Task 8: Кадр меню

**Files:** Create: `src/80-render.ps1`, `tests/Render.Tests.ps1`

**Interfaces:** Produces:
- `Format-RqmFrame($View) -> string[]`, ровно `$View.Height` строк
- `$View`: `{ Screen; Width; Height; Lang; Color:bool; Section; Cursor; Items; Selection; Results; System }`, `Screen`: `menu`, `summary`, `progress`, `result`
- `Get-RqmVisibleLength([string]$Text) -> int` без управляющих кодов

- [ ] **Step 1: Тесты**

```powershell
It 'каждая строка ровно по ширине окна' { foreach ($l in Format-RqmFrame $view) { Get-RqmVisibleLength $l | Should -Be 100 } }
It 'маленькое окно просит увеличить' { (Format-RqmFrame $small) -join '' | Should -Match '90×28' }
It 'без цвета нет управляющих кодов' { (Format-RqmFrame $mono) -join '' | Should -Not -Match "$([char]27)" }
It 'длинный список прокручивается к курсору' { (Format-RqmFrame $last) -join "`n" | Should -Match 'SteelSeries' }
It 'состояние видно без цвета' { (Format-RqmFrame $mono) -join "`n" | Should -Match '\[■\] Steam' }
```

- [ ] **Step 2:** Тесты падают → написать функции по макету: шапка со сведениями о ПК, разделы, список слева, описание справа, клавиши внизу. Цвета через 24-битные коды из Global Constraints → тесты проходят
- [ ] **Step 3:** Коммит `add menu rendering`

---

### Task 9: Управление и цикл меню

**Files:** Create: `src/85-app.ps1`, `tests/App.Tests.ps1`

**Interfaces:**
- Consumes: `Format-RqmFrame`, `Set-RqmSelection`, `New-RqmPlan`, `Invoke-RqmPlan`
- Produces:
  - `Step-RqmApp($View, [ConsoleKeyInfo]$Key) -> string`: `none`, `run`, `quit`; меняет `$View`
  - `Start-RqmApp($State, [string]$StatePath) -> void`

- [ ] **Step 1: Тесты:** `→` на последнем разделе ведёт на первый; `↓` на последнем пункте ведёт на первый; пробел меняет галочку; `S` открывает сводку, Enter в ней возвращает `run`; Esc из сводки возвращает в меню; `L` меняет `ru` на `en`; клавиша `S` работает и в русской раскладке (проверять `$Key.Key`, не `KeyChar`); `S` без изменений остаётся в меню и показывает «Нечего делать»
- [ ] **Step 2:** Тесты падают → написать функции
  - кадр выводится одним `[Console]::Write` с возвратом курсора в начало, без очистки экрана, чтобы не мигало
  - цикл ждёт клавишу через `[Console]::KeyAvailable` и раз в 100 мс сверяет размер окна
  - сводка показывает: сколько ставится, меняется и откатывается, нужны ли выход из системы или перезагрузка
  - во время установки Ctrl+C спрашивает подтверждение и останавливает после текущего пункта
  - итог: готово, пропущено, ошибки с причиной и путём к журналу, `R` повторяет только ошибки
  - при выходе вернуть курсор, цвета и прежний экран, в том числе после сбоя (`finally`)
- [ ] **Step 3:** Тесты проходят. Коммит `add menu controls`

---

### Task 10: Запуск, батник и обновление

**Files:** Create: `src/90-bootstrap.ps1`, `tests/Bootstrap.Tests.ps1`

**Interfaces:** Produces:
- `Start-Requiem() -> void`
- `Install-RqmLocalCopy([string]$BaseUrl, [string]$Folder) -> bool`
- `Update-RqmLocalCopy([string]$BaseUrl, [string]$Folder) -> 'current'|'updated'|'failed'`
- `New-RqmLauncher([string]$Desktop, [string]$ScriptPath) -> void`

- [ ] **Step 1: Тесты** (`Invoke-WebRequest` через `Mock`)

```powershell
It 'несовпавший хеш не заменяет файл' {
    Set-Content "$dir\requiem.ps1" 'old'
    Update-RqmLocalCopy $url $dir | Should -Be 'failed'
    Get-Content "$dir\requiem.ps1" | Should -Be 'old'
}
It 'локальная копия сохраняется с BOM, иначе PowerShell 5.1 портит русский текст' {
    [void](Install-RqmLocalCopy $url $dir)
    [IO.File]::ReadAllBytes("$dir\requiem.ps1")[0..2] | Should -Be 0xEF, 0xBB, 0xBF
}
It 'нет сети: failed без исключения' { Update-RqmLocalCopy $url $dir | Should -Be 'failed' }
It 'существующий батник не перезаписывается' {
    Set-Content $bat 'mine'; New-RqmLauncher $desk $script; Get-Content $bat | Should -Be 'mine'
}
```

- [ ] **Step 2:** Тесты падают → написать функции → тесты проходят
  - порядок `Start-Requiem`: UTF-8 в консоли → проверка Windows 11 x64 → права → локальная копия → батник → меню → проверка обновления в фоновом задании
  - хеш считать по скачанным байтам, до добавления BOM
  - повышение прав из `irm | iex`: `Start-Process powershell -Verb RunAs` с командой `$RqmUserSid='<SID>'; irm https://opt.rqm.lol | iex`. Временный файл не нужен
  - повышение прав из батника: то же, но `& '<путь к локальной копии>'`
  - если `$RqmUserSid` не равен SID текущего процесса, остановиться и объяснить, что нужно войти под учётной записью администратора
  - отказ в запросе прав: понятное сообщение, без красной ошибки PowerShell
  - рабочий стол: `[Environment]::GetFolderPath('Desktop')`
  - батник: `powershell -NoProfile -ExecutionPolicy Bypass -File "%ProgramFiles%\Requiem Optimizer\requiem.ps1"`
- [ ] **Step 3:** Коммит `add bootstrap and updates`

---

### Task 11: Railway

**Files:** Create: `Dockerfile`, `Caddyfile`, `README.md`, `.github/workflows/test.yml`

**Interfaces:** Produces: `GET /` отдаёт `requiem.ps1`, `GET /version.json` отдаёт версию.

- [ ] **Step 1:** `Dockerfile` в два этапа: `mcr.microsoft.com/powershell` запускает `build.ps1`, `caddy:2-alpine` раздаёт `dist/`. Порт из `PORT`. Версия из файла `VERSION`
- [ ] **Step 2:** `Caddyfile`: `/` и `/requiem.ps1` с `Content-Type: text/plain; charset=utf-8`, `/version.json` с `application/json`, для всех `Cache-Control: no-cache`, остальное 404
- [ ] **Step 3:** GitHub Actions на `windows-latest`: тесты в `powershell` (5.1), затем сборка
- [ ] **Step 4:** Проверить контейнер локально:

```powershell
docker build -t requiem . ; docker run --rm -d -p 8080:8080 -e PORT=8080 --name requiem requiem
(Invoke-WebRequest http://localhost:8080/ -UseBasicParsing).Headers['Content-Type']
```

Ожидается `text/plain; charset=utf-8`

- [ ] **Step 5:** README: команда запуска, что прога меняет, где журнал и как откатить. Коммит `add hosting`
- [ ] **Step 6:** С разрешения пользователя: публичный репозиторий на GitHub, сервис Railway, запись `opt` для домена `rqm.lol`. Вход в аккаунты и DNS делает пользователь. В настройках ветки `main` включить обязательные тесты

---

### Task 12: Полный проход в виртуальной машине

**Files:** Modify: `docs/probes.md`

- [ ] **Step 1:** Чистая Windows 11: `irm https://opt.rqm.lol | iex`, пресет целиком, пуск. Все пункты «готово» или с понятной ошибкой
- [ ] **Step 2:** Запуск батником: меню открывается до ответа сервера, выбор сохранён, уже сделанное помечено
- [ ] **Step 3:** Снять `w1`, `w6`, `power-plan`: значения вернулись
- [ ] **Step 4:** Отключить сеть посреди установки: ошибка у текущего пункта, после включения сети `R` доделывает
- [ ] **Step 5:** То же, что Step 1, на снимке с Atlas 0.6.2
- [ ] **Step 6:** Записать итоги, исправить найденное, коммит. После этого писать план 2
