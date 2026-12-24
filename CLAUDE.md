# TeknoGSC — портирование iw5_bot_warfare на TeknoMW3 (заметки для ассистента)

## Быстрые проверки (ВАЖНО)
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
- Боты подключаются/входят (pump). Инициализация bw_init чистая (марки B4–B24).
- Блокер: отложенные импорт-сайты (сток→сток и наши в _bw_stock_local) не патчатся из-за
  отсутствующих канонических строк → VM ghost при старте геймплея.
