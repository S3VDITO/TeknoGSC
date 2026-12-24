---
date: 2026-12-23T21:37:28+0300
author: Evgeniy Chepack
commit: 4139793
branch: main
repository: TeknoGSC-ref
topic: "infect-custom-rework"
tags: [intent, frd, gsc, infect, killstreaks, loadouts, tekno, juggernaut]
status: ready
last_updated: 2026-12-23T21:37:28+0300
last_updated_by: Evgeniy Chepack
---

# FRD: переделка режима заражения — откат на сток + своя схема киллстриков

## Summary
Откатить `infect_custom.gsc` до сток-состояния режима infect (снять все накопленные твик-слои и FINAL ROGUE), полностью снести `infect_extras.gsc`, и написать поверх стока собственную схему прогрессии выжившего: спавн-лодаут (рандомный дробовик + FiveSeven + 2 флешки + бетти) и 3 киллстирика с ручным вызовом через маркер (C#-флоу: счётчики киллов 2/6/10 → маркер → ящик в точке → кит). Единственная зомби-доработка, пережи­вающая откат: рандомный пистолет без патронов + обязательный метательный нож.

## Problem & Intent
Формулировка разработчика (verbatim, из запроса):
> «надо удалить тот examples/infect/infect_extras.gsc вообще, и намутить новую логику режима заражения dist/custom_scripts/maps/mp/infect_custom.gsc … При спавне у игроков рандомно выдается 1ый лодаут, который включает рандомный дробовик, пистолет, две световых гранату и бетти мину, так же у них есть 3киллстрика. 1-ый киллстрик - это посылка с рандом снайперкой, так же лодаут это, клеймор и светошумойо гранатой. 2-ой киллстрик - это посылка с броней, трофи и семтекс. 3ий киллстрик - это костюм джаггернаута, с рандомным пулеметом, не тот что в ориге. И там на своё усмотрение сделай аддоны для ствола»

Замысел (Step 2): «Своя схема вместо порта» — авторская схема (3 киллстирика, свои лудауты) вместо копии C# InfectedServer; свежий геймплей, а не портированный. В ходе интервью замысел уточнён радикальным откатом: «Всё что мы вписали в инфект кастом, надо вернуть в сток режим и на сток всю логику написать!» — то есть базой становится чистый сток infect, и новая логика — единственный кастом поверх него.

## Goals
- infect_custom.gsc = сток-геймплей infect (1:1) + ровно один кастом-слой: лодаут выжившего + 3 киллстирика.
- infect_extras.gsc снесён полностью (обе копии, ссылки, сборка, файл в папке игры).
- Прогрессия выжившего: 3 киллстирика, заработанные киллами (2/6/10), вызываемые игроком вручную через маркер, доставка ящиком в точке маркера (аутентичный C#-геймплей InfectedServer).
- Зомби: сток-поведение + рандомный «холостой» пистолет и метательный нож (проп для ИИ ботов).

## Non-Goals
- Стоковые слоты киллстриков (`loadoutKillstreak1-3` + `givekillstreak` / `pers["killstreaks"]`) — отвергнуты: задокументированный крэш Tekno (0x4DECA6), проверен дважды на этой сборке.
- FINAL ROGUE (105мм последнему выжившему) и вся rogue-механика — убраны.
- Антикемп-джагга, welcome-HUD («Hi имя!»), damage-feedback иконки — снести вместе с extras, не переносить.
- Зомби-твики скорости (1.35), HP (65), числа начальных заражённых (2), survivor-HP, кастомного draft-времени — откатить к стоку (1.0 / сток / 1 / сток).
- Никаких новых dvar-твиков стоковых параметров — новые dvar'ы только для нового слоя (мастер-выключатель, пороги).

## Functional Requirements
1. **Спавн-лодаут выжившего**: при каждом спавне в команде allies — пер-плеерный клон гейммод-лодаута с рандомным дробовиком из пула (`iw5_spas12`, `iw5_striker`, `iw5_1887`, `iw5_ksg`), `iw5_fnfiveseven` (xmags + tactical) в secondary, `flash_grenade_mp` в offhand (нативно = ровно 2 флешки), `bouncingbetty_mp` в equipment.
2. **Аттачменты стволов**: подобрать исполнителю на своё усмотрение для дробовиков, FiveSeven, снайперок KS1 и LMG KS3 (видимые, функциональные; через `loadoutPrimaryAttachment`/`2` и `loadoutSecondaryAttachment`/`2`).
3. **KS1 (2 килла)** — посылка с рандомной снайперкой; после захвата ящика лодаут становится: рандомная снайперка в primary (пул: `iw5_msr`, `iw5_l96a1`, `iw5_dragunov`, `iw5_mk14`), клеймор (`claymore_mp`) в equipment, флешка в offhand; FiveSeven остаётся в secondary.
4. **KS2 (6 киллов)** — посылка с бронёй, трофи и семтексом: захват даёт стоковую лайт-броню (`_perkfunctions::givelightarmor`), `trophy_mp` (offhand/perk), `semtex_mp` в equipment; текущий primary сохраняется.
5. **KS3 (10 киллов)** — джаггернаут со случайным пулемётом (НЕ стоковый `iw5_m60jugg`; пул LMG: `iw5_m60`, `iw5_mk46`, `iw5_pecheneg`, `iw5_sa80`, `iw5_mg36`) и портативным радаром как у recon-джага.
6. **Начисление и вызов** (C#-флоу, без стоковых слотов): собственные счётчики киллов выживших (только allies-убийцы); на пороге стрик становится «готовым»; игрок вызывает его сам — маркер-оружие в action slot 4; бросок маркера → ящик падает в точке маркера → захват удержанием (сток `cratesetupforuse` + capture-тинки) → применение кита. Один маркер в инвентаре одновременно (очередь готовых).
7. **Киты применяются через класс-апплайер**: `pers["gamemodeLoadout"]` (клон) + `_class::giveloadout` — никакой раздачи «сырыми» `giveweapon` для китов; выдача/применение — вне notify-кадра (0.3 s defer, проверенный паттерн).
8. **Зомби-доработка (единственная поверх стока)**: у каждого зомби рандомный пистолет из пула (`iw5_p99`, `iw5_usp45`, `iw5_mp412`, `iw5_fnfiveseven`) с нулевым боезапасом (и clip, и stock) + `throwingknife_mp` обязателен; скорость/HP зомби и все прочие параметры — сток.
9. **Откат infect_custom.gsc к стоку**: снести `scr_infect_custom_initial/survivorhp/zombiehp/zombiespeed/drafttime/zombiegun/zombieattach/roguegun/rogueammo/roguestock` и связанную логику (cfg-функции, hp_loop, zombie-speed loop, баннер, final rogue, кастомный survivor-лодаут как отдельный слой); тела сток-функций остаются 1:1.
10. **Снос infect_extras.gsc**: удалить обе копии (`examples/infect/infect_extras.gsc`, `dist/custom_scripts/maps/mp/infect_extras.gsc`); вычистить в infect_custom.gsc вызовы `infx_start` (:300), `infx_anticamp_fx` (:772), `infx_onkill` (:775) и ссылки в комментариях (:18, :98, :1065, :1076, :1092); убрать из `tools/compile_all.sh` (:32, :54, :55); при деплое снести файл из папки игры.
11. **Маркер-безопасность конверсии**: на каждом пути конверсии (draft, infc-convert, setinitialtonormal) снять маркер-оружие из инвентаря до спавна зомби (документированная VM-коррупция от «чужого» оружия в инвентаре при конверсии); сброс счётчиков/готовых стриков при переходе в axis.
12. **Dvar-конвенция нового слоя**: мастер-выключатель + пороги строкой (по образцу старого `scr_infect_custom_ladder`), дефолты = целевое состояние; остальные параметры константами.
13. **Зомби никогда не получают наград**: gate по команде на начислении, вызове и захвате ящика (как было в `infx_onkill`).

## Non-Functional Requirements
- **Performance**: начисление — на килл-событии (хук в `onplayerkilled`), не поллингом;落地-детект ящика — как в текущем (origin-стабильность, ≤30 с).
- **Security**: N/A (офлайн-сервер); эксплойт-поверхность не расширять: не добавлять записей в `killstreaksState`/`pers["killstreaks"]`, не писать `setarchive` с конкатенацией в notify-контекстах.
- **UX / Accessibility**: игрок видит, что стрик готов (выдача маркера в action slot 4 — сам канал и есть индикация, как в C#-оригинале); хинт ящика — стоковые хинт-строки.
- **Reliability**: никакой работы с сущностями в «connected»-notify; перекрёстных far-call'ов в окне подключения; `SetPlayerData` — запрещён в notify-контекстах (0x4DECA6); переменный бюджет: infect_custom.gsc остаётся full-size скриптом (см. шапку файла про «exceeded maximum number of parent script variables»).

## Constraints & Assumptions
- Движок TeknoMW3 с загрузчиком GSC: документированные зоны крэша (0x4DECA6) — работа с сущностями в connected-notify, SetPlayerData в notify-окнах, слоты киллстриков на infect-лодауте (крэш на первом спавне бота, проверен дважды), чужое оружие в инвентаре при конверсии.
- Пайплайн сборки: `examples/` — источник истины → `tools/compile_all.sh` компилит и кладёт в `dist/custom_scripts/` → `tools/bots_smoke.ps1` копирует `dist/custom_scripts/maps` в папку игры. Файл в папке игры (`C:/Games/Call of Duty - Modern Warfare 3/custom_scripts/maps/mp/infect_extras.gsc`) сносится вручную при деплое.
- Боты: `bots.gsc` читает `level.infect_custom_active` и флаги; пустой пистолет зомби нужен ИИ (`can_fire() == false` → нож-мейли) — не нарушать инвариант «зомби без патронов».
- Сток-референс: `C:/Users/evgen/iw5-scripts` (декомпил gsc-tool); сравнение поведения — с ним.
- Предположение: сток `cratesetupforuse` + `crateownercapturethink`/`crateothercapturethink` + `deletecrate` переиспользуемы на самозаспавненном `script_model` (уже доказано текущим infect_extras).
- Предположение: маркер-оружие можно дать и положить в action slot 4 из GSC без слот-таблиц (C# делал GiveWeapon + SetActionSlot; точное имя маркера — определить в research по `killstreakTable.csv`/`_airdrop.gsc`).

## Acceptance Criteria
- [ ] `bash tools/compile_all.sh` собирается без infect_extras.gsc: в списке компиляции его нет, в `dist/custom_scripts/maps/mp/` файла нет.
- [ ] `grep -ri "infect_extras\|infx_"` по репо (кроме .git и этого артефакта) не находит ссылок.
- [ ] В `infect_custom.gsc` нет `scr_infect_custom_initial/_survivorhp/_zombiehp/_zombiespeed/_drafttime/_roguegun/_rogueammo/_roguestock/_zombiegun/_zombieattach` — зомби-лодаут содержит только доработку из ФР-8.
- [ ] На сервере: выживший на спавне имеет рандомный дробовик, FiveSeven (xmags+tactical), ровно 2 флешки, бетти.
- [ ] 2 килла → маркер доступен в action slot 4; бросок → ящик падает в точке маркера; захват → рандомная снайперка + клеймор + флешка, дробовик заменён.
- [ ] 6 киллов → ящик; захват → лайт-броня (максимум HP 200 + оверлей), трофи в offhand, семтекс в equipment.
- [ ] 10 киллов → джагг: модель/оверлей джагга, рандомный LMG (не `iw5_m60jugg`), вражеские блипы радара видны.
- [ ] Зомби: пистолет (рандомный) не стреляет (clip=0 и stock=0), метательный нож в инвентаре; скорость зомби = сток (1.0).
- [ ] Конверсия выжившего с готовым/полученным маркером и после любого кита — без крэша; в `gsc_hook.log` нет «exceeded maximum number of» и 0x4DECA6-симптомов за сессию с конверсиями.
- [ ] В лодаут-таблицах нет `loadoutKillstreak1-3`; GSC не пишет `killstreaksState` и `pers["killstreaks"]`.
- [ ] FINAL ROGUE отсутствует: последний выживший не получает 105мм.
- [ ] После деплоя в `C:/Games/Call of Duty - Modern Warfare 3/custom_scripts/maps/mp/` нет `infect_extras.gsc` (и его `.cache`-артефактов).

## Recommended Approach
Вся новая логика живёт в `infect_custom.gsc` (= зеркально в `examples/infect/`), который откатывается до 1:1 сток-порта и получает: (1) пер-плеерные клоны лодаута при спавне — выжившему рандомный дробовик, зомби рандомный пустой пистолет (паттерн текущего `infc_loadout_survivor`); (2) слой 3 киллстриков на собственных счётчиках: хук в `onplayerkilled` (gate allies) → пороги 2/6/10 → маркер-оружие в action slot 4 → бросок → ящик (`script_model` + `clonebrushmodeltoscriptmodel(level.airdropcratecollision)` + сток `cratesetupforuse`/capture-тинки из `_airdrop.gsc`) → захват → клон лодаута + `_class::giveloadout`; KS3 — сток `_juggernaut::givejuggernaut` + пост-свап стволов на рандомный LMG (пул из ФР-5) с сохранением радара recon-варианта; маркер снимается на всех путях конверсии. `infect_extras.gsc` сносится целиком вместе со ссылками и строками `tools/compile_all.sh`.

## Decisions

### Замысел: своя схема вместо порта
**Question**: Какой главный смысл переделки: что должно измениться для игроков по сравнению с текущей лестницей ящиков?
**Recommended**: n/a — `intent` вопрос
**Chosen**: «Своя схема вместо порта» — авторская схема (3 киллстирика, свои лодауты) вместо копии C# InfectedServer, свежий геймплей.
**Rationale**: генеративный ответ разработчика; вопрос замысла без рекомендаций.

### Две флешки на спавне — нативно через таблицу
**Question**: «Две световых гранаты» на спавне: делаем нативно через таблицу лодаута?
**Recommended**: Да, нативно
**Chosen**: Да, нативно через таблицу
**Rationale**: evidence: iw5-scripts/maps/mp/gametypes/_class.gsc:1100-1108 (`flash_grenade_mp` в offhand получает `setweaponammoclip(2)`) + confirmed.

### Киллстрики — НЕ стоковые слоты, C#-флоу на своих счётчиках
**Question**: 3 киллстирика — вручную по порогам или стоковые слоты? (крэш-эвиденс по слотам и SetPlayerData; C#-вариант с маркерами работал годами)
**Recommended**: C#-флоу, свои счётчики
**Chosen**: Сначала выбраны «стоковые слоты», после корректирующего переспроса с полным крэш-эвиденсом — «C#-флоу, свои счётчики» (ручной вызов, маркер, ящик в точке).
**Rationale**: evidence: infect_custom.gsc (шапка, слоты крэшат Tekno дважды верифицированно), iw5-scripts/_killstreaks.gsc:1080 (killstreaksState playerdata) — подтверждено разработчиком после предъявления фактов.

### Доставка награды — ящик через маркер
**Question**: KS1/KS2 доставляются посылкой-ящиком возле убийцы, как сейчас?
**Recommended**: Да, ящик возле убийцы
**Chosen**: «Ящик через маркер!» — маркер бросает игрок, ящик падает в точке маркера (аутентичный C#-оригинал, не возле убийцы).
**Rationale**: выбор разработчика — аутентичный геймплей оригинального InfectedServer.

### Полный снос infect_extras.gsc
**Question**: Согласен с полным объёмом удаления (обе копии + ссылки + compile_all.sh + ручной снос в папке игры)?
**Recommended**: Да, полный снос
**Chosen**: Да, полный снос
**Rationale**: evidence: агент-локатор — все ссылки перечислены (infect_custom.gsc:300/772/775, compile_all.sh:32/54/55, копии examples+dist, файл в игре) + confirmed.

### Побочные слои extras — снести всё
**Question**: Что с антикемпом, welcome-HUD и damage-feedback при удалении extras?
**Recommended**: Антикемп перенести, остальное снести
**Chosen**: Снести всё — чистая новая схема без них
**Rationale**: решение разработчика; джагг KS3 сможет кемперить — принято сознательно.

### Полный откат infect_custom на сток
**Question**: FINAL ROGUE оставляем? / «Всё вернуть в сток режим» — докуда откатывать?
**Recommended**: FINAL ROGUE оставить; (по откату вариантов не предлагалось — корректировка разработчика)
**Chosen**: «убрать!!! Всё что мы вписали в инфект кастом, надо вернуть в сток режим и на сток всю логику написать!» — откат всего к стоку; с одним исключением (см. ниже).
**Rationale**: явная корректировка scope разработчиком с перевесом на чистую сток-базу.

### Зомби-доработка: рандомный пустой пистолет + метательный нож
**Question**: «Всё вернуть в сток» — но с доработкой: «зомби ходят без патронов, с любым пистолетом но обязательно с тактикал ножом, и без патронов!» Рандомный или фиксированный пистолет?
**Recommended**: Рандомный каждому
**Chosen**: Рандомный пистолет каждому зомби (пул P99/USP45/MP412/FiveSeven), нулевой боезапас, метательный нож обязателен
**Rationale**: выбор разработчика («с любым пистолетом» + подтверждение); инвариант ИИ ботов сохранён (can_fire()==false → нож).

### Файл-структура: bridge + infect_custom остаются
**Question**: Куда пишем новую логику — один файл infect.gsc или оставить bridge + infect_custom?
**Recommended**: Один файл infect.gsc
**Chosen**: Оставить bridge + infect_custom; extras снести
**Rationale**: выбор разработчика; infect_custom вычищается до стока и получает новую логику на префиксах.

### Пороги киллстриков: 2 / 6 / 10
**Question**: Стоимость KS1/KS2/KS3 в киллах? (вызов игроком через маркер когда захочет)
**Recommended**: 2 / 6 / 10
**Chosen**: 2 / 6 / 10
**Rationale**: подтверждено; средняя прогрессия между «как старые первые ступени» и «медленной».

### KS3: сток-джагг + свап LMG + радар как у recon
**Question**: Как реализуем джаггернаута со случайным пулемётом (не iw5_m60jugg)?
**Recommended**: givejuggernaut + пост-свап оружия
**Chosen**: Вариант 1 + «ещё я бы хотел с радаром его сделать, как рекон джаг!» — givejuggernaut (модель/500 HP/оверлей/снятие при конверсии) → пост-свап на рандомный LMG + портативный радар recon-варианта
**Rationale**: выбор разработчика; радар = `specialty_portable_radar` (ветка `juggernaut_recon` в _class.gsc:686-706 / `giveperk`), LMG-пул из ФР-5.

### Пистолет выжившего: FiveSeven tactical
**Question**: Пистолет в стартовом лодауте выжившего?
**Recommended**: FiveSeven tactical
**Chosen**: FiveSeven tactical (iw5_fnfiveseven, xmags+tactical)
**Rationale**: подтверждено; в исходном запросе «пистолет» без пометки «рандомный».

### Аттачменты стволов — на усмотрение исполнителя
**Question**: (явно делегировано в исходном запросе) «и там на своё усмотрение сделай аддоны для ствола»
**Recommended**: n/a
**Chosen**: Исполнитель подбирает аттачменты сам (дробовики, FiveSeven, снайперки, LMG) через поля лодаута
**Rationale**: явное делегирование разработчиком в формулировке задачи.

## Open Questions
Нет отложенных вопросов — все ветки интервью закрыты решениями. (Точное имя маркер-оружия для action slot 4 — не вопрос разработчику, а задача research: найти стоковый маркер в `killstreakTable.csv`/`_airdrop.gsc` или способ регистрации собственного; см. Constraints.)

## Suggested Follow-ups
- `dist/release-bots/custom_scripts/maps/mp/infect_custom.gsc` — отдельная старая копия (без extras-слоя, со своими rogue-строками); в снос и в новую логику не входит — при желании parity обновляется отдельной задачей.
- `admin/Server.cfg` и README-доки: после отката останутся мёртвые строки `scr_infect_custom_*` (initial/survivorhp/zombiehp/zombiespeed/drafttime/rogue*/zombiegun/zombieattach/extras/ladder/anticamp/welcome) — вычистить при деплое (вне scope этой задачи).
- `.cache` в папке игры (`infect_extras.code/.hash`) — регенерируется движком, но старый файл можно снести вместе с .gsc при деплое.

## References
- `C:/Users/evgen/TeknoGSC-ref/dist/custom_scripts/maps/mp/infect_custom.gsc` (1094 стр., читан полностью)
- `C:/Users/evgen/TeknoGSC-ref/dist/custom_scripts/maps/mp/infect_extras.gsc` (638 стр., читан полностью; идентичен `examples/infect/infect_extras.gsc`)
- `C:/Users/evgen/TeknoGSC-ref/examples/infect/infect.gsc` (bridge)
- `C:/Users/evgen/iw5-scripts/maps/mp/gametypes/_class.gsc` (giveloadout, jugg-ветка, offhand/equipment-валидация)
- `C:/Users/evgen/iw5-scripts/maps/mp/killstreaks/_juggernaut.gsc`, `_airdrop.gsc`, `_killstreaks.gsc`
- `C:/Users/evgen/iw5-scripts/maps/mp/perks/_perkfunctions.gsc` (givelightarmor)
- `C:/Users/evgen/TeknoGSC-ref/tools/compile_all.sh`, `tools/bots_smoke.ps1` (пайплайн examples→dist→игра)
- `C:/Games/Call of Duty - Modern Warfare 3/custom_scripts/` (деплой-цель)
