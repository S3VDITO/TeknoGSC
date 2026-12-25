# TeknoGSC — портирование iw5_bot_warfare на TeknoMW3 (заметки для ассистента)

## Быстрые проверки (ВАЖНО)
- **СТЕЙЛ-ПРОЦЕССЫ: перед любыми серверными операциями убивать ВСЁ Tekno** (включая
  TeknoMW3_Client_Launcher юзера!): клиент держит gsc_hook.log/hangdump (ротация логов
  невозможна: "Device or resource busy") и свою копию лоадера с пумпой (жёсткий cap
  ботфилла "live=X/17" из ниоткуда = клиентская пумпа). Проверка:
  `powershell "Get-Process | ? { $_.ProcessName -like '*Tekno*' }"` — должно быть пусто.

- **Краш/фатал ловится за 40 секунд**: любой краш VM (0x4DECA6 ghost), Com_Error("unknown function")
  или HANG при загрузке скриптов происходит в первые ~20–40 с после старта сервера.
  НЕ запускать смоки на 2–3 минуты для проверки крашей — хватит `-Minutes 1`:
  `powershell -ExecutionPolicy Bypass -File tools/bots_smoke.ps1 -Tag X -Minutes 1 -Gametype war -Map mp_dome -Dspl "mp_dome,TDM_default,1" -Bots 10`
  Полные 2–3-минутные прогоны — только для проверки боёв ботов (kill-feed).
- `.cache` чистить перед каждым прогоном: `rm -rf "/c/Games/Call of Duty - Modern Warfare 3/custom_scripts/.cache"`
- Логи: `<game>/smoke/<tag>/gsc_hook.log`; grep-маркеры: `CRASH code`, `defimport:`, `FATAL GSCVM`,
  `Com_Error buffer`, `Scripts initialized successfully`, `Loaded 209 waypoints`, `ClientBegin`.

## Архитектурные факты (проверено реверсом и прогонами)
- Loader компилирует .gsc встроенным xsk-gsc (iw5_pc). Служит stack+code парой из `.cache`.
- `nh->data = cb - size` в hook_core.h — НЕ ТРОГАТЬ (funcAddr = data+len+off = cb+off).
- Far-call из loader-built скрипта в СТОК-скрипт = призрачный прыжок (клон шаблона заголовка,
  чужой import-list). Все сток-вызовы мода локализованы в `_bw_stock_local.gsc` (457 функций,
  сгенерировано `tools/bw_stock_local.py` из `C:\Users\evgen\iw5-scripts`).
- Отложенный резолвер импортов FUN_004d6800(scriptId, funcId, sitePtr): при отсутствии
  канонической строки функции — FATAL Com_Error("unknown function") на 0x4d6858.
  Текущий фикс: C-детур 0x4d6800 (fixupfix.c `SoftenDeferredImportFatal`) — патчит сайт сам.
- Пролог 0x4D6800: `83 EC 18 | 56 | 8B 74 24 20 | 57` (sub esp,0x18; push esi; mov esi,[esp+0x20]; push edi).
- Crashcatch пишет `GSCVM state: scriptId/funcId/codecur` при краше; conlog — `FATAL GSCVM state`
  при чистом шатдауне.
- Канонические строки: движковый SL = varpool 0x1D87B00 (16 б/запись), hash 0x1D67B00;
  GetString 0x4d8910, get-or-create 0x4d9ab0, mark 0x4d9220, pair lookup 0x4d90a0 (edx = loaded).

## Сборка/деплой
- DLL: `cd loader && cmd //c ".\\build.bat"` (VS, ~1 мин). Итог: `dist/d3d9.dll` → деплой смоком.
- Пайплайн скриптов: `python tools/port_iw5bw.py` → `tools/bw_bridge.py` (мост выключен, ок) →
  локализатор (см. transcript handoff) → `--verify` → `--compile`.
- `python` (не python3); консоль cp1252 (без unicode в выводе); `/tmp` = `%TEMP%`.
- rizin: `/c/Tools/Cutter/Cutter-v2.5.0-Windows-x86_64/rizin.exe`; exe: `iw5mp_server.exe`.

## Статус порта (см. .rpiv/artifacts/handoff-iw5bw-port.md)
- Боты играют, двигаются, убивают; РОТАЦИЯ КАРТЫ ПРОХОДИТ (0 крашей, rotfix2 17:54).
- ПОЧИНЕНО (2026-12-24 вечер #6): 25-с стоп на prematch_done = vest spin
  (level.vest_boxes был undefined при задгейтнутом auditModels -> hot loop в
  bot_box_think_loop); фикс = vest_boxes=[] над гейтом + гейты в _bot_script.
  Вылет после ротации = rotation ghost (170 неполных сток-сайтов _bw_stock_local +
  компилятор биндит неквал. вызовы к сток-gscbin); фикс = bw_stock_local.py v2
  (транзитивное замыкание + квалификация всех вызовов в себя, 488 фн, 0 сток-сайтов).
- Остаток: киллфид games_mp.log не пишется с 12-22; botmeleeparams BAD TYPE (нож);
  bots_skill 7 не перепроверен; спавн-лаги 5/10 (join retry).
  отсутствующих канонических строк → VM ghost при старте геймплея.


## КАРТА ПРОЕКТА (что где лежит)
- **Игра**: `C:\Games\Call of Duty - Modern Warfare 3` — рабочий сервер (iw5mp_server.exe, TeknoMW3).
  - `d3d9.dll` — наш loader (деплой из `dist/d3d9.dll`; старые копии `.prev-*`).
  - `custom_scripts/` — деплой `dist/custom_scripts` (наши .gsc + `_preload.txt`).
  - `custom_scripts/.cache/` — xsk-скомпилированные пары (stack/.code/.hash/.imports); чистить перед тестом.
  - `custom_scripts/stock/` — стоковые .gscbin для include-резолва компилятора.
  - `smoke/<tag>/gsc_hook.log` — логи прогонов; `scripts/games_mp.log` — киллфид; `crash_*.dmp`.
  - `main/default.dspl`, `admin/server.cfg` (bots_add 10, bots_skill 1).
- **Репо**: `C:\Users\evgen\TeknoGSC-ref` (cwd по умолчанию).
  - `loader/` — исходник loader'а: `d3d9.c` (вход+install), `hook_core.h` (весь хук-флоу,
    varpool/pool fixes, HookFindAsset/ReadRawFile/LoadScriptHook, p90-guard/env-gated),
    `hotload.cpp` (xsk-компилятор + HotWriteSidecar), `hotdisasm.cpp` (/EHa SEH-обёртка),
    `botcmd.c` (setarchive-диспетчер: botmovement/botangles/botaction/... + SV_BotUsercmd),
    `entryhook.c` (server-frame init + BotCmd_Reassert), `fixupfix.c` (Scr_FixupFarCalls +
    soften 0x4d6858), `farlog.c` (0x4d6800 hook: BwLinkAll + ghost re-patch/unpatch + ring),
    `crashcatch.c` (VEH: GSCVM state + farring dump), `conlog.c` (консоль→лог + FATAL dump),
    `canonlog.c` (выключен: валил mono), `build.bat` (`cmd //c ".\build.bat"`, нужен VS).
  - `loader/hotload.cpp` exports: HotCompile/HotSourceHash/HotTokenName/HotWriteSidecar.
  - `dist/` — всё для деплоя: `d3d9.dll` + `custom_scripts/` (наш GSC-мод).
  - **FF-экстракция скриптов** (`tools/ff_scripts.py <file.ff>`): любой zone-файл MW3 ->
    .zone + ВСЕ скомпилированные GSC-ассеты -> gsc-tool decomp. Формат: IWffu100 = один
    zlib @0x15; IWff0100+IWffs100 = authed chunks (9-байт preamble @0x0C, чанки 0x2000 от
    0x2015, группы 257 = 1 hash + 256 data, данные с 0x4015). Ассет скрипта в зоне:
    [csize][usize][codelen][-1][-1][имя\0][zlib stack][raw bytecode] (безымянные = SL-id
    вместо -1). gscbin для gsc-tool: [имя\0][csize][usize][codelen][zlib][bytecode].
    Полезно: имена скриптов в FF в основном числовые слоты (967/968...); модели и fx
    перкарточные (hummer только в dome FF, на hardhat машин нет вовсе).
  - `tools/`: `bots_smoke.ps1` (старый смок), `port_iw5bw.py` (ре-порт: re-copy + tekno_patch;
    после него нужен ручной фикс _custom_map.gsc!), `bw_bridge.py` (выключенный мост),
    `bw_stock_local.py` (генератор _bw_stock_local из `C:\Users\evgen\iw5-scripts`),
    `gsc-tool.exe` (CLI xsk), `compile_all.sh`.
  - `dist/custom_scripts/maps/mp/bots/` — мод: `_bot.gsc` (вход, connected, bw_tekno_join,
    bw_status_logger), `_bot_script.gsc` (динамоза; диаг-принты BCS/OBS/SBT можно удалить),
    `_bot_internal.gsc` (spawned/doBotMovement_loop/walk/bw_aim; TKMOVE-пробы можно удалить),
    `_bot_utility.gsc`, `_bw_adapter_tekno.gsc` (bot_builtins + setarchive-обёртки),
    `_bw_stock_local.gsc` (457 локализованных сток-функций, генерируется), `_bw_stock_bridge.gsc`
    (пустой), `_menu.gsc`, `_wp_editor.gsc`, `_bw_stub.gsc`, `waypoints/_custom_map.gsc`
    (ручной фикс: dispatch на bots_wp_cur + пустой doTheCheck_), `maps/mp/gametypes/_tweakables.gsc`.
  - `.rpiv/artifacts/handoff-iw5bw-port.md` — полный handoff (читать первым!).
- **Внешние**: `C:\Users\evgen\iw5-scripts` — стоковые исходники IW5; `third_party/gsc-tool` —
  xsk (дизасм/опкоды); `/c/Tools/Cutter/Cutter-v2.5.0-Windows-x86_64/rizin.exe` — реверс exe.
- **Быстрый прогон**: `%TEMP%\quickrun.sh` (bash): purge .cache → deploy → сервер N сек → kill
  → лог в `smoke/<tag>/`. Синтаксис: `bash "$TMP/quickrun.sh" <tag> war "mp_dome,TDM_default,1" 55`.
  Ставит TEKNO_GSC_TRACE=1, TEKNO_BOT_TRACE=1.
- **Статус**: боты играют, двигаются, убивают (skill 1 = медленно; 100 очков у пары ботов).
  **Остаток**: `bots_skill 7` (агрессия) = ЗАВИСАНИЕ сервера на 7-м боте — лог
  `gsc_hook.hang7.log`, разбор = первый пункт handoff UPDATE HANG REPORT. Остальное:
  5/10 спавнятся с задержкой (join retry 40×2s стоит), киллфид (games_mp.log) ротируется
  GameLogger'ом, другие режимы (dm/dom/koth) не гонялись.
