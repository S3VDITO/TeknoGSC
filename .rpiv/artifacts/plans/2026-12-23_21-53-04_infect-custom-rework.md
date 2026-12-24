---
date: 2026-12-23T21:53:04+0300
author: Evgeniy Chepack
commit: 4139793
branch: main
repository: TeknoGSC-ref
topic: infect-custom-rework
tags: [gsc, infect, killstreaks, marker, crate, juggernaut, rollback, tekno]
status: ready
parent: .rpiv/artifacts/discover/2026-12-23_21-37-28_infect-custom-rework.md
phase_count: 4
phases:
  - { n: 1, title: Stock rollback + zombie pistol + survivor spawn kit, files: [examples/infect/infect_custom.gsc], depends_on: [] }
  - { n: 2, title: Killstreak runtime layer (marker, crate, kits), files: [examples/infect/infect_custom.gsc], depends_on: [1] }
  - { n: 3, title: Integration wiring, files: [examples/infect/infect_custom.gsc], depends_on: [2] }
  - { n: 4, title: Extras demolition + build, files: [examples/infect/infect_extras.gsc, dist/custom_scripts/maps/mp/infect_extras.gsc, tools/compile_all.sh], depends_on: [1] }
unresolved_phase_count: 0
last_updated: 2026-12-23T21:53:04+0300
last_updated_by: Evgeniy Chepack (blueprint headless run — Step 8 triage applied)
---

# Infect Custom Rework — Stock Rollback + Survivor Killstreak Ladder Implementation Plan

## Overview

`examples/infect/infect_custom.gsc` откатывается до сток-порта infect 1:1 (сохраняется только crash-инфраструктура: draft-фильтр выживших, DSR-override зомби-лодаута, reuse `setspawnpoint`, отказ от `clearkillstreaks`), поверх которого живёт ровно один кастом-слой: пер-плеерный спавн-кит выжившего (рандомный дробовик + FiveSeven tactical + 2 флешки + бетти), рандомный пустой пистолет зомби + метательный нож, и 3 киллстирика (2/6/10) на собственных счётчиках — маркер `airdrop_marker_mp` в action slot 4, бросок → ящик в точке маркера → стоковый capture → кит через клон `pers["gamemodeLoadout"]` + `_class::giveloadout`; KS3 — сток `givejuggernaut` + пост-свап на рандомный LMG + портативный радар recon-варианта. `infect_extras.gsc` сносится целиком (обе копии, вызовы, `compile_all.sh`).

## Requirements

- Спавн-лодаут выжившего: рандомный дробовик (`iw5_spas12`/`iw5_striker`/`iw5_1887`/`iw5_ksg`) + `iw5_fnfiveseven` (xmags+tactical) + ровно 2 флешки (нативно через offhand-таблицу) + `bouncingbetty_mp` (ФР-1).
- Аттачменты на усмотрение исполнителя: дробовики xmags, снайперки vzscope, LMG grip+reflex (ФР-2 + research `_class.gsc:1793-1837`).
- KS1 (2 килла): ящик → рандомная снайперка (`iw5_msr`/`iw5_l96a1`/`iw5_dragunov`/`iw5_mk14`) + клеймор + флешка, FiveSeven остаётся (ФР-3).
- KS2 (6 киллов): ящик → лайт-броня (`_perkfunctions::givelightarmor`) + `trophy_mp` (offhand — единственный валидный слот) + `semtex_mp` (equipment — единственный валидный слот) (ФР-4).
- KS3 (10 киллов): джаггернаут со случайным LMG (НЕ `iw5_m60jugg`; пул `iw5_m60`/`iw5_mk46`/`iw5_pecheneg`/`iw5_sa80`/`iw5_mg36`) + портативный радар как у recon-джага (ФР-5).
- Начисление на килл-событии (только allies-убийцы), вызов игроком вручную через маркер в action slot 4, один маркер в инвентаре одновременно, очередь готовых стриков (ФР-6).
- Киты — только через класс-апплайер (клон `pers["gamemodeLoadout"]` + `_class::giveloadout`), выдача вне notify-кадра (defer 0.3 s) (ФР-7).
- Зомби: рандомный пистолет из пула (`iw5_p99`/`iw5_usp45`/`iw5_mp412`/`iw5_fnfiveseven`) с clip=0 И stock=0 + `throwingknife_mp` обязателен; всё остальное — сток (ФР-8).
- Откат: снести `scr_infect_custom_initial/survivorhp/zombiehp/zombiespeed/drafttime/zombiegun/zombieattach/roguegun/rogueammo/roguestock` и связанную логику (ФР-9).
- Снос `infect_extras.gsc`: обе копии + вызовы `infx_start`/`infx_anticamp_fx`/`infx_onkill` + комментарии + строки `tools/compile_all.sh` (ФР-10).
- Маркер-безопасность конверсии: на каждом пути конверсии снять маркер, сбросить счётчики/очередь (ФР-11).
- Dvar-конвенция: `scr_infect_custom_streaks` (мастер, default "1") + `scr_infect_custom_ladder` (пороги, default "2,6,10") (ФР-12).
- Зомби никогда не получают награды — gate по команде на начислении, вызове и захвате (ФР-13).

## Current State Analysis

`infect_custom.gsc` (1094 стр.) = сток-порт + 10 накопленных твик-слоёв (dvar-функции, hp_loop, zombie-speed loop, баннер, final rogue AC130, extras-трединг). `infect_extras.gsc` (638 стр., НЕ в git — untracked!) = C#-порт лестницы 1/5/9/18/30: ящик возле убийцы БЕЗ маркера (маркер сознательно убран из-за «чужое оружие в инвентаре сжигает конверсию»), киты через класс-апплайер, джаг через `givejuggernaut`, антикемп, welcome-HUD, damage-feedback. Bridge `infect.gsc` делегирует сток-энтрипоинты в `infc_*`.

### Key Discoveries

- **Маркер существует в стоке**: `airdrop_marker_mp` — валидатор `iw5-scripts/maps/mp/killstreaks/_airdrop.gsc:2005-2021` (`isairdropmarker`), резолвится из `killstreakTable.csv` col 12 (`_killstreaks.gsc:1342-1344`), прецедент precache: `iw5-scripts/maps/mp/_unnamed/1556_0614.gsc:6` (`precacheitem( "airdrop_marker_mp" )`). Бросок = `grenade_fire` notify → детонация `explode` (`_airdrop.gsc:559-580, :593-621`); застрявший маркер детонирует сам (`airdropdetonateonstuck`, `:2041-2046`).
- **Action slot 4**: сток `givekillstreakweapon` — `maps\mp\_utility::_giveweapon( var_0, 0 ); maps\mp\_utility::_setactionslot( 4, "weapon", var_0 );` (`_killstreaks.gsc:1174-1181`); враппер `_setactionslot` кэширует слот для респавна (`_utility.gsc:1418-1423`). `giveloadout` ЧИСТИТ слот 4 (`_class.gsc:839`) — после применения кита маркер надо пере-выдать.
- **Loadout-валидация пропускается для gamemode-пути** (`_class.gsc:705`) — валидировать сами: `trophy_mp` только `loadoutOffhand` (`isvalidoffhand :1964-1980`, применяется как перк `:1090-1108`), `semtex_mp` только `loadoutEquipment` (`isvalidequipment :1947-1962`; текущий extras кладёт semtex в offhand — `infect_extras.gsc:219`, не-нативно), `bouncingbetty_mp` в equipment валиден. Снайперские прицелы — АТТАЧМЕНТЫ (`vzscope` → `<weapon>scopevz`; без аттачмента buildweaponname сам ставит `<weapon>scope`), reticle только `ret1..ret6` (extras' `loadoutPrimaryReticle = "msrscope"` — не-нативный хак). LMG-пул полностью валиден (`isvalidprimary :1664-1712`).
- **Capture-механика**: `cratesetupforuse` + `crateownercapturethink` (0.5 s) + `crateothercapturethink` (3 s) + `deletecrate` (`_airdrop.gsc:838-920, :1585-1609, :1847-1863`); notify — `"captured"` с игроком; `validateopenconditions` (`:1611-1626`) блокирует захват держателю киллстрик-оружия (включая наш маркер) — последовательный флоу «бросил → захватил» совместим. `level.airdropcratecollision` существует не на всех картах — нужен guard.
- **Джаг**: `givejuggernaut("juggernaut")` (`_juggernaut.gsc:22-113`); recon-радар = физический энтити-радар `makeportableradar` + `radarmover` (`:74-79, :85-97`) + перк; снятие — `notify( "lost_juggernaut" ); wait 0.05;` (сток-infect прецедент `iw5-scripts/maps/mp/gametypes/infect.gsc:202-208`), `juggremover` сам чистит оверлей/перк/радар (`:117-146`).
- **Боты не могут использовать слот-4 оружие из GSC**: `switchtoweapon` на промахе longjmp'ит (commit `693c3b1`), «switchtoweapon(<streak weapon>) does not switch a test client» (v0.5.0) — ботам ящик спавнится сразу возле них (форма live-проверенного extras `infx_spawn_crate`), людям — полный маркер-флоу.
- **Снос extras**: все ссылки перечислены — `infect_custom.gsc:18,98,300,772,775,1065,1076,1092` (1076 — мёртвое имя `infx_loadout_survivor`), `compile_all.sh:27,32,54,55`; loader/ и bots-модули чисты; единственный контракт с ботами — `level.infect_custom_active` (`bots.gsc:1367`).
- **Live-домены extras проверены**: спавн ящика `script_model` + `clonebrushmodeltoscriptmodel(level.airdropcratecollision)` + `physicslaunchserver` + origin-стабильность + сток capture — работает на этой сборке (`infect_extras.gsc:373-445`).

## Desired End State

Выживший на спавне: рандомный дробовик с xmags, FiveSeven xmags+tactical, 2 флешки, бетти. Отстреливает 2 зомби → в action slot 4 появляется маркер; бросок → в точке маркера падает ящик → захват (удержание) → снайперка vzscope + клеймор + флешка. 6 киллов → второй ящик → броня 200 HP + трофи (перк) + семтекс. 10 киллов → ящик → джаггернаут: модель/оверлей/500 HP, случайный LMG (grip+reflex, не `iw5_m60jugg`), вражеские блипы портативного радара. Конверсия с маркером в руках — без крэша: маркер снят, счётчики сброшены. Зомби — нож + метательный нож + случайный пустой пистолет (ИИ: `can_fire()==false`). FINAL ROGUE, ускорение зомби, кастомные HP/драфт — отсутствуют; `infect_extras.gsc` не существует.

## What We're NOT Doing

- Стоковые слоты киллстриков (`loadoutKillstreak1-3`, `givekillstreak`, `pers["killstreaks"]`, `killstreaksState`) — отвергнуты навсегда (крэш 0x4DECA6-класса на первом спавне бота, верифицирован дважды).
- FINAL ROGUE и вся rogue-механика (в т.ч. `arm_final_rogue`/`take_rogue_gun`/`last_rogue_reward`).
- Антикемп-джагга, welcome-HUD, damage-feedback — сносятся вместе с extras, НЕ переносятся.
- Зомби-твики скорости/HP/числа начальных заражённых/драфт-времени/выживший-HP — откат к стоку.
- Антикемп-шелл `infx_anticamp_fx` в `onplayerkilled` (bomb_site_mp) — не переносится.
- Двойной начальный-инфект цикл (`infc_convert` + `cfg_initial`) — удаляется целиком (сток конвертирует одного).
- Доки (`README.md`, `dist/release-bots/README.txt`, `Server.cfg.bots-snippet.txt`) и стейл-копия `dist/release-bots/custom_scripts/maps/mp/infect_custom.gsc` — вне scope (FRD Suggested Follow-ups).
- `bots.gsc` — не трогается (его dormant-фолбэки `bots_infect_hp`/`bots_infect_extra` остаются спящими под `level.infect_custom_active`).

## Decisions

### Маркер-оружие = airdrop_marker_mp, слот 4 через сток-враппер
**Ambiguity**: точное имя маркера и способ выдачи (FRD Open Question).
**Explored**: (A) `airdrop_marker_mp` из сток-таблицы — валидатор `_airdrop.gsc:2005`, прецедент precache `_unnamed/1556_0614.gsc:6`; (B) собственное оружие — регистрация в fastfile невозможна из GSC.
**Decision**: (A). Выдача = `maps\mp\_utility::_giveweapon( "airdrop_marker_mp" )` + `maps\mp\_utility::_setactionslot( 4, "weapon", "airdrop_marker_mp" )` (сток `givekillstreakweapon`, `_killstreaks.gsc:1174-1181`). Прекеш в `infc_onprecachegametype`.

### Боты получают ящик сразу, люди — маркер (headless decision)
**Ambiguity**: боты не могут выбрать слот-4 оружие из GSC (`693c3b1`: switchtoweapon longjmp; v0.5.0: не свитчит тест-клиент) — на бот-фулл сервере прогрессия умерла бы для 90% выживших.
**Explored**: (A) гейт всей прогрессии на людей — режим выглядит мёртвым в тестах/на бот-фулл сервере; (B) ботам ящик возле бота при готовности стрика (форма live-проверенного `infx_spawn_crate`), людям полный маркер-флоу.
**Decision**: (B). Различие — `issubstr( self.name, "bot" )` (установленная конвенция репо, extras AC130-ранг). ⚠️ Headless-решение — разработчику проверить на живом сервере, что боты захватывают ящики (внесено в Manual Verification).
**Rationale**: сохраняет C#-геймплей для людей и видимую прогрессию для ботов; доставка повторяет код, живший на этой сборке месяцами.

### Слоты trophy/semtex — по сток-валидаторам
**Decision**: `trophy_mp` → `loadoutOffhand` (единственный валидный слот, `isvalidoffhand`, применяется перком); `semtex_mp` → `loadoutEquipment` (единственный валидный, `isvalidequipment`) — чинит не-нативный `loadoutOffhand = "semtex_mp"` из extras (`infect_extras.gsc:219`). `bouncingbetty_mp` — equipment (валиден).

### Аттачменты: xmags дробовикам, vzscope снайперкам, grip+reflex LMG
**Decision**: дробовики — `xmags` (валиден, live на FiveSeven); снайперки — `vzscope` + reticle none (buildweaponname сам ставит вари-зум `<weapon>scopevz`); LMG — `grip`+`reflex` (сток gun.gsc/oic.gsc LMG-таблицы); FiveSeven — xmags+tactical без изменений (ФР-1). Reticle-хак extras (`"msrscope"` в `loadoutPrimaryReticle`) не повторяется.

### Откат сохраняет crash-инфраструктуру (headless decision)
**Decision**: «сток 1:1» трактуется как геймплей 1:1; сохраняются: draft-фильтр выживших (двойная конверсия бота), DSR-override зомби-лодаута (`0x40007` garbage-index крэш), reuse `setspawnpoint` (лив энтити), отсутствие `clearkillstreaks` (SetPlayerData mid-death), NOTE-комментарии о крэшах. FRD Non-Goals перечисляет только геймплейные dvar-слои — инфраструктура в список отката не входит.

### KS3 = givejuggernaut + пост-свап + физический радар recon
**Decision**: `givejuggernaut( "juggernaut" )` (модель/HP/оверлей/джагремовер), затем deferred: `takeweapon( "iw5_m60jugg_mp" )` → `_giveweapon( buildweaponname( lmg, "grip", "reflex", "none", "none" ) )` → `switchtoweapon` (единственные сырые weapon-опы — это и есть «пост-свап» ФР-5; все киты идут через класс-апплайер) + физический радар как в recon-ветке: `spawn script_model` + `makeportableradar` + `_juggernaut::radarmover` + `giveperk( "specialty_portable_radar" )` (`_juggernaut.gsc:74-79`). Снятие при конверсии — уже работающий `lost_juggernaut`/`death` в `juggremover` (чистит и `personalradar`).

### Один маркер = очередь готовых через refresh
**Decision**: `self.infc_ks_marker_streak` — индекс стрика текущего маркера; пока он определён, новые готовые стрики ждут; после capture/timeout ящика `infc_ks_refresh_marker()` выдаёт следующий готовый (и пере-выдаёт маркер после того, как `giveloadout` кита зачистил слот 4 — `_class.gsc:839`).

### Снятие маркера — во всех путях конверсии + санитарный свип
**Decision**: `infc_ks_reset()` (очередь/счётчики/takeweapon маркера/чистка слота 4) вызывается в `choosefirstinfected` (драфт), `setinitialtonormalinfected`, `onplayerkilled` (конверсионная ветка; takeweapon на мёртвом теле — прецедент `infc_take_rogue_gun`); плюс `infc_empty_zombie_clip` (тредится после КАЖДОГО `spawnplayer()` конверсии — commit `56dbf79`) свипает маркеры из инвентаря уже живого зомби — двойная страховка всех путей.

### Ящик = проверенная форма extras
**Decision**: `spawn script_model` на высоте `airstrikeheight` (fallback +850) + `setmodel( "com_plasticcase_friendly" )` + `clonebrushmodeltoscriptmodel( level.airdropcratecollision )` (guard на undefined) + `physicslaunchserver` + origin-стабильность ≤30 s + `cratesetupforuse` + обе capture-тинки + `deletecrate` + timeout 60 s (`infect_extras.gsc:373-445` — live-проверено). Хинты: `heli_sniper_hint`/`light_armor_hint`/`juggernaut_hint` (маппинг extras). Зомби-захват = denial (кит не выдаётся, gate allies).

## Phase 1: Stock rollback + zombie pistol + survivor spawn kit

### Overview

Переписать `examples/infect/infect_custom.gsc`: сток-тела 1:1 (по референсу `iw5-scripts/maps/mp/gametypes/infect.gsc`) с сохранённой crash-инфраструктурой, новый зомби-слой (пер-плеерный клон с рандомным пустым пистолетом), новый спавн-кит выжившего; снести все dvar-слои и rogue. Compiles standalone. Depends on: nothing (foundation).

### Changes Required:

#### 1. examples/infect/infect_custom.gsc

**File**: examples/infect/infect_custom.gsc
**Changes**: MODIFY — полная перезапись: шапка, сток-тела с инфраструктурой, зомби-слой ФР-8, спавн-кит ФР-1; удаление cfg-функций/hp_loop/zombie_speed/banner/rogue/extra-initial-loop.

```
// infect_custom.gsc - the custom Infected gametype (TeknoGSC).
//
// This is the stock maps/mp/gametypes/infect.gsc (gsc-tool decompile from
// github.com/S3VDITO/iw5-scripts) ported 1:1 into a NEW script - every function keeps its
// stock body, renamed with the infc_ prefix (gsc-tool encodes token-table names like "main"
// as numeric slots; a collision would call the stock function instead). The bridge
// maps/mp/gametypes/infect.gsc keeps the stock names/order and delegates here.
//
// Gameplay = STOCK infect, plus exactly ONE custom layer - the survivor progression, in
// three parts (all defined in this file's custom sections):
//   1. the survivor spawn kit: a random shotgun + the FiveSeven tactical + 2 flash
//      grenades (native offhand clip) + a bouncing betty, per player (dvar-gated);
//   2. three survivor killstreaks (2/6/10 kills): an airdrop marker in action slot 4 ->
//      a care-package crate -> the stock capture machinery applies the kit;
//   3. zombies: knife + throwing knife + a RANDOM EMPTY pistol (the AI melee prop) - the
//      only zombie deviation, always on, no dvar.
// Everything else (speed, HP, draft time, initial infected count, rogue) is STOCK.
//
// Mode facts (why the logic looks like this):
//   - infect is a ONE-round mode: survivors win on time limit, zombies win when the last
//     survivor is converted. A death IS the conversion: onplayerkilled moves the victim to
//     axis and respawns them (faux_spawn + spawnplayer). "spawned_player" therefore fires
//     for the round-start spawn and for every conversion - ordinary players just sit in the
//     "connected" state. Bots that connect after the round start are pushed into the game
//     by bots.gsc's per-connect fixspawn (bots_infect_fixspawn_player) - kept there, it is
//     bot infrastructure.
//   - The variable budget: a SMALL new script overflowed its pool running this logic
//     ("exceeded maximum number of parent script variables", see bots.gsc history). This
//     file is a full-size script (like bots.gsc) declaring the same names the stock script
//     did - the stock script ran this exact allocation profile inside its own slot, so the
//     budget matches. If "exceeded maximum number of" ever appears in gsc_hook.log, the
//     fallback is variant B: this file becomes a thin config layer and the logic moves
//     back into bots.gsc.
//
// Crash infrastructure kept from the previous layers (do not remove):
//   - the draft picks a random SURVIVOR (alive + allies) - stock's level.players pick
//     double-converts bots that sit on axis after a late join / stale balance switch;
//   - our zombie loadout overrides the DSR defaultClasses - the DSR's axis class leaks a
//     throwingknife primary that falls back to iw5_usp45 and drives the bot weapon-select
//     into a garbage index (0x40007, live crash);
//   - the faux-spawn script_model is REUSED across conversions (IW5 never frees spawned
//     entities - a fresh model per conversion leaks entries every death);
//   - NO stock clearkillstreaks() anywhere: clearkillstreaks -> resetadrenaline ->
//     SetPlayerData on a player mid-death corrupted the VM (death on the third conversion,
//     every crash correlated with it).
//
// Ownership (do not blur): gametype rules (teams, score, conversions, win conditions,
// loadouts, HP) live HERE; bot behaviour (hunting, joining, aim, spawn polling) lives in
// bots.gsc and only READS flags this file sets (level.infect_custom_active,
// level.bots_infect_no_teamfix is set by bots.gsc itself).

// ================================================================================================
// stock port - entry points (the bridge calls these by name, in the stock order)
// ================================================================================================

infc_main()
{
	// the bots.gsc gate flag: set before anything else loads - bots_infect_init runs inside
	// this call stack (_tweakables is a _globallogic dependency) and its threads re-check it
	level.infect_custom_active = 1;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::setupcallbacks();
	maps\mp\gametypes\_globallogic::setupcallbacks();

	if ( isusingmatchrulesdata() )
	{
		level.initializematchrules = ::infc_initializematchrules;
		[[ level.initializematchrules ]]();
		level thread maps\mp\_utility::reinitializematchrulesonmigration();
	}
	else
	{
		maps\mp\_utility::registertimelimitdvar( level.gametype, 10 );
		maps\mp\_utility::setoverridewatchdvar( "scorelimit", 0 );
		maps\mp\_utility::registerroundlimitdvar( level.gametype, 1 );
		maps\mp\_utility::registerwinlimitdvar( level.gametype, 1 );
		maps\mp\_utility::registernumlivesdvar( level.gametype, 0 );
		maps\mp\_utility::registerhalftimedvar( level.gametype, 0 );
		level.matchrules_numinitialinfected = 1;
		level.matchrules_damagemultiplier = 0;
		level.matchrules_vampirism = 0;
	}

	infc_setspecialloadouts();
	level.teambased = 1;
	level.doprematch = 1;
	level.onprecachegametype = ::infc_onprecachegametype;
	level.onstartgametype = ::infc_onstartgametype;
	level.onspawnplayer = ::infc_onspawnplayer;
	level.getspawnpoint = ::infc_getspawnpoint;
	level.onplayerkilled = ::infc_onplayerkilled;
	level.ondeadevent = ::infc_ondeadevent;
	level.ontimelimit = ::infc_ontimelimit;

	if ( level.matchrules_damagemultiplier || level.matchrules_vampirism )
		level.modifyplayerdamage = maps\mp\gametypes\_damage::gamemodemodifyplayerdamage;
}

infc_initializematchrules()
{
	maps\mp\_utility::setcommonrulesfrommatchrulesdata();
	level.matchrules_numinitialinfected = getmatchrulesdata( "infectData", "numInitialInfected" );
	var_0 = maps\mp\_utility::getwatcheddvar( "numlives" );

	if ( var_0 )
	{
		setdynamicdvar( "scr_" + level.gametype + "_numLives", var_0 + 1 );
		maps\mp\_utility::registernumlivesdvar( level.gametype, var_0 + 1 );
	}

	maps\mp\_utility::setoverridewatchdvar( "scorelimit", 0 );
	setdynamicdvar( "scr_infect_roundswitch", 0 );
	maps\mp\_utility::registerroundswitchdvar( "infect", 0, 0, 9 );
	setdynamicdvar( "scr_infect_roundlimit", 1 );
	maps\mp\_utility::registerroundlimitdvar( "infect", 1 );
	setdynamicdvar( "scr_infect_winlimit", 1 );
	maps\mp\_utility::registerwinlimitdvar( "infect", 1 );
	setdynamicdvar( "scr_infect_halftime", 0 );
	maps\mp\_utility::registerhalftimedvar( "infect", 0 );
	setdynamicdvar( "scr_infect_promode", 0 );
}

infc_onprecachegametype()
{
	precachestring( &"MP_CONSCRIPTION_STARTS_IN" );
}

infc_onstartgametype()
{
	setclientnamemode( "auto_change" );
	maps\mp\_utility::setobjectivetext( "allies", &"OBJECTIVES_INFECT" );
	maps\mp\_utility::setobjectivetext( "axis", &"OBJECTIVES_INFECT" );

	if ( level.splitscreen )
	{
		maps\mp\_utility::setobjectivescoretext( "allies", &"OBJECTIVES_INFECT" );
		maps\mp\_utility::setobjectivescoretext( "axis", &"OBJECTIVES_INFECT" );
	}
	else
	{
		maps\mp\_utility::setobjectivescoretext( "allies", &"OBJECTIVES_INFECT_SCORE" );
		maps\mp\_utility::setobjectivescoretext( "axis", &"OBJECTIVES_INFECT_SCORE" );
	}

	maps\mp\_utility::setobjectivehinttext( "allies", &"OBJECTIVES_INFECT_HINT" );
	maps\mp\_utility::setobjectivehinttext( "axis", &"OBJECTIVES_INFECT_HINT" );
	level.spawnmins = ( 0.0, 0.0, 0.0 );
	level.spawnmaxs = ( 0.0, 0.0, 0.0 );
	maps\mp\gametypes\_spawnlogic::addspawnpoints( "allies", "mp_tdm_spawn" );
	maps\mp\gametypes\_spawnlogic::addspawnpoints( "axis", "mp_tdm_spawn" );
	level.mapcenter = maps\mp\gametypes\_spawnlogic::findboxcenter( level.spawnmins, level.spawnmaxs );
	setmapcenter( level.mapcenter );
	var_0 = [];
	maps\mp\gametypes\_gameobjects::main( var_0 );
	maps\mp\gametypes\_rank::registerscoreinfo( "final_rogue", 200 );
	maps\mp\gametypes\_rank::registerscoreinfo( "draft_rogue", 100 );
	maps\mp\gametypes\_rank::registerscoreinfo( "survivor", 100 );
	level.quickmessagetoall = 1;
	level.blockweapondrops = 1;
	level.infect_timerdisplay = maps\mp\gametypes\_hud_util::createservertimer( "objective", 1.4 );
	level.infect_timerdisplay maps\mp\gametypes\_hud_util::setpoint( "TOPLEFT", "TOPLEFT", 115, 5 );
	level.infect_timerdisplay.label = &"MP_DRAFT_STARTS_IN";
	level.infect_timerdisplay.alpha = 0;
	level.infect_timerdisplay.archived = 0;
	level.infect_timerdisplay.hidewheninmenu = 1;
	level.infect_chosefirstinfected = 0;
	level.infect_choosingfirstinfected = 0;
	level.infect_teamscores["axis"] = 0;
	level.infect_teamscores["allies"] = 0;
	level thread infc_onplayerconnect();
	level thread infc_onplayereliminated();
}

infc_onplayerconnect()
{
	for (;;)
	{
		level waittill( "connected", var_0 );
		var_0.infect_firstspawn = 1;
		var_0 thread infc_onplayerdisconnect();
	}
}

infc_onspawnplayer()
{
	infc_updateteamscores();

	if ( !level.infect_choosingfirstinfected )
	{
		level.infect_choosingfirstinfected = 1;
		level thread infc_choosefirstinfected();
	}

	if ( isdefined( self.isinitialinfected ) )
		self.pers["gamemodeLoadout"] = level.infect_loadouts["axis_initial"];
	else
		self.pers["gamemodeLoadout"] = level.infect_loadouts[self.pers["team"]];

	// CUSTOM (survivor progression): the spawn kit + the zombie pistol are PER-PLAYER clones
	// of the team table, built HERE in the gametype that owns the loadouts (the engine reads
	// pers["gamemodeLoadout"] natively, so the container must be built in THIS script's
	// variable tree, not in a helper script's). Before the engine applies the loadout.
	if ( isdefined( self.pers["team"] ) && self.pers["team"] == "allies" )
		infc_loadout_survivor();
	else if ( isdefined( self.pers["team"] ) && self.pers["team"] == "axis" )
	{
		infc_loadout_zombie();
		// covers the ENGINE-driven respawns too: a kill-converted victim respawns via
		// spawnclient/waitandspawnclient with NO conversion-path thread behind him
		self thread infc_empty_zombie_clip();
	}

	if ( self.infect_firstactualspawn )
	{
		self.infect_firstactualspawn = 0;
		level.infect_teamscores["allies"]++;
		infc_updateteamscores();
	}

	level notify( "spawned_player" );
}

infc_getspawnpoint()
{
	if ( self.infect_firstspawn )
	{
		self.infect_firstspawn = 0;
		self.infect_firstactualspawn = 1;
		self.pers["class"] = "gamemode";
		self.pers["lastClass"] = "";
		self.class = self.pers["class"];
		self.lastclass = self.pers["lastClass"];
		maps\mp\gametypes\_menus::addtoteam( "allies", 1 );
	}

	if ( level.ingraceperiod )
	{
		var_0 = maps\mp\gametypes\_spawnlogic::getspawnpointarray( "mp_tdm_spawn" );
		var_1 = maps\mp\gametypes\_spawnlogic::getspawnpoint_random( var_0 );
	}
	else
	{
		var_0 = maps\mp\gametypes\_spawnlogic::getteamspawnpoints( self.pers["team"] );
		var_1 = maps\mp\gametypes\_spawnlogic::getspawnpoint_nearteam( var_0 );
	}

	return var_1;
}

infc_choosefirstinfected()
{
	level endon( "game_ended" );
	maps\mp\_utility::gameflagwait( "prematch_done" );
	level.infect_timerdisplay.label = &"MP_DRAFT_STARTS_IN";
	level.infect_timerdisplay settimer( 8 );
	level.infect_timerdisplay.alpha = 1;
	maps\mp\gametypes\_hostmigration::waitlongdurationwithhostmigrationpause( 8.0 );
	level.infect_timerdisplay.alpha = 0;

	// crash infrastructure (kept): the draft picks a random SURVIVOR (alive + allies), not
	// any player - stock picked from level.players, which double-converts bots on axis
	var_2 = [];

	foreach ( var_3 in level.players )
	{
		if ( isalive( var_3 ) && var_3.team == "allies" && !isdefined( var_3.isinitialinfected ) )
			var_2[var_2.size] = var_3;
	}

	if ( var_2.size > 0 )
		var_0 = var_2[randomint( var_2.size )];
	else
		var_0 = level.players[randomint( level.players.size )];

	var_0.infect_isbeingchosen = 1;
	var_0 endon( "disconnect" );

	while ( !maps\mp\_utility::isreallyalive( var_0 ) || var_0 maps\mp\_utility::isusingremote() )
		wait 0.05;

	if ( isdefined( var_0.iscarrying ) && var_0.iscarrying == 1 )
	{
		var_0 notify( "force_cancel_placement" );
		wait 0.05;
	}

	if ( var_0 maps\mp\_utility::isjuggernaut() )
	{
		var_0 notify( "lost_juggernaut" );
		wait 0.05;
	}

	var_0 maps\mp\gametypes\_playerlogic::removefromalivecount();
	var_0 maps\mp\gametypes\_menus::addtoteam( "axis" );
	level.infect_chosefirstinfected = 1;
	var_0.infect_isbeingchosen = undefined;
	var_0.isinitialinfected = 1;
	level.infect_teamscores["allies"]--;
	level.infect_teamscores["axis"]++;
	infc_updateteamscores();
	var_1 = maps\mp\_utility::getwatcheddvar( "numlives" );

	if ( var_1 && var_0.pers["lives"] )
		var_0.pers["lives"]--;

	var_0 maps\mp\gametypes\_playerlogic::addtoalivecount();
	var_0.pers["gamemodeLoadout"] = level.infect_loadouts["axis_initial"];
	// crash infrastructure (kept): IW5 never frees spawned entities - reuse the existing
	// faux-spawn model and just move it instead of leaking one per conversion
	if ( isdefined( var_0.setspawnpoint ) )
	{
		var_2 = var_0.setspawnpoint;
	}
	else
	{
		var_2 = spawn( "script_model", var_0.origin );
	}
	var_2.origin = var_0.origin;
	var_2.angles = var_0.angles;
	var_2.playerspawnpos = var_0.origin;
	var_2.notti = 1;
	var_0.setspawnpoint = var_2;
	var_0 notify( "faux_spawn" );
	var_0.faux_spawn_stance = var_0 getstance();
	var_0 thread maps\mp\gametypes\_playerlogic::spawnplayer( 1 );
	var_0 thread infc_empty_zombie_clip();
	thread maps\mp\_utility::teamplayercardsplash( "callout_first_mercenary", var_0 );
	maps\mp\_utility::playsoundonplayers( "mp_enemy_obj_captured" );
}

// CUSTOM: the zombie's pistol is a MELEE prop - no rounds, ever (can_fire() == false makes
// the bot knife; a gun-less bot has no weapon entity and stands still). The loadout lands
// AFTER spawnplayer() returns (onspawnplayer runs too early - live-verified), so every path
// that respawns a player as infected threads this right after spawnplayer. Poll briefly for
// giveloadout to land, then zero the clip AND the reserve of every firearm; also strip an
// airdrop marker that slipped through the conversion (a foreign weapon in a zombie's
// inventory is the documented conversion-corruption surface - belt and suspenders on top
// of the killstreak-layer reset wired into every conversion path).
infc_empty_zombie_clip()
{
	self endon( "disconnect" );

	// NOTE: deliberately NO stock clearkillstreaks() here (see the header - SetPlayerData on
	// a player mid-death corrupted the VM; slot-table cosmetics are not worth the stability).

	for ( var_0 = 0; var_0 < 40; var_0++ )
	{
		wait 0.05;
		var_1 = self getweaponslistall();

		if ( !isdefined( var_1 ) || var_1.size == 0 )
			continue;

		foreach ( var_2 in var_1 )
		{
			if ( !isdefined( var_2 ) || var_2 == "" || var_2 == "none" )
				continue;

			// an airdrop marker must not survive the conversion even in the worst case
			if ( var_2 == "airdrop_marker_mp" )
			{
				self takeweapon( var_2 );
				continue;
			}

			if ( issubstr( var_2, "knife" ) || issubstr( var_2, "grenade" ) )
				continue;

			if ( self getweaponammoclip( var_2 ) > 0 )
				self setweaponammoclip( var_2, 0 );

			// the RESERVE too - a zeroed clip only makes the bot reload and keep firing
			// (stock uses this exact call: maps/mp/gametypes/oic.gsc:185)
			if ( self getweaponammostock( var_2 ) > 0 )
				self setweaponammostock( var_2, 0 );

			setarchive( "printconsole", "INFECT: zombie " + self.name + " gun=" + var_2 + " clip=" + ( self getweaponammoclip( var_2 ) ) + " stock=" + ( self getweaponammostock( var_2 ) ) );
		}

		return;
	}
}

infc_setinitialtonormalinfected()
{
	level endon( "game_ended" );
	self.isinitialinfected = undefined;

	if ( isdefined( self.iscarrying ) && self.iscarrying == 1 )
	{
		self notify( "force_cancel_placement" );
		wait 0.05;
	}

	if ( maps\mp\_utility::isjuggernaut() )
	{
		self notify( "lost_juggernaut" );
		wait 0.05;
	}

	while ( !maps\mp\_utility::isreallyalive( self ) )
		wait 0.05;

	self.pers["gamemodeLoadout"] = level.infect_loadouts["axis"];
	// crash infrastructure (kept): reuse the existing faux-spawn model - see the header
	if ( isdefined( self.setspawnpoint ) )
	{
		var_0 = self.setspawnpoint;
	}
	else
	{
		var_0 = spawn( "script_model", self.origin );
	}
	var_0.origin = self.origin;
	var_0.angles = self.angles;
	var_0.playerspawnpos = self.origin;
	var_0.notti = 1;
	self.setspawnpoint = var_0;
	self notify( "faux_spawn" );
	self.faux_spawn_stance = self getstance();
	thread maps\mp\gametypes\_playerlogic::spawnplayer( 1 );
	self thread infc_empty_zombie_clip();
}

infc_onplayerkilled( var_0, var_1, var_2, var_3, var_4, var_5, var_6, var_7, var_8, var_9 )
{
	if ( isdefined( var_1 ) && isplayer( var_1 ) && var_1 != self && self.team == "allies" && self.team != var_1.team )
	{
		self.addtoteam = "axis";
		level.infect_teamscores["allies"]--;
		level.infect_teamscores["axis"]++;
		infc_updateteamscores();

		if ( isdefined( var_1.isinitialinfected ) )
			var_1 thread infc_setinitialtonormalinfected();

		var_1 thread maps\mp\gametypes\_rank::xpeventpopup( &"SPLASHES_DRAFTED" );
		maps\mp\gametypes\_gamescore::giveplayerscore( "draft_rogue", var_1, self, 1 );
		var_1 thread maps\mp\gametypes\_rank::giverankxp( "draft_rogue" );

		if ( level.infect_teamscores["allies"] > 1 )
		{
			maps\mp\_utility::playsoundonplayers( "mp_enemy_obj_captured", "allies" );
			maps\mp\_utility::playsoundonplayers( "mp_war_objective_taken", "axis" );
			thread maps\mp\_utility::teamplayercardsplash( "callout_got_drafted", self, "allies" );
			thread maps\mp\_utility::teamplayercardsplash( "callout_drafted_rogue", var_1, "axis" );

			foreach ( var_11 in level.players )
			{
				if ( var_11.team == "allies" && var_11 != self )
				{
					var_11 thread maps\mp\gametypes\_rank::xpeventpopup( &"SPLASHES_SURVIVOR" );
					maps\mp\gametypes\_gamescore::giveplayerscore( "survivor", var_11, undefined, 1 );
					var_11 thread maps\mp\gametypes\_rank::giverankxp( "survivor" );
				}
			}
		}

		if ( level.infect_teamscores["allies"] == 1 )
		{
			maps\mp\_utility::playsoundonplayers( "mp_obj_captured" );

			foreach ( var_11 in level.players )
			{
				if ( var_11.team == "allies" && var_11 != self )
				{
					var_11 thread maps\mp\gametypes\_rank::xpeventpopup( &"SPLASHES_FINAL_ROGUE" );
					maps\mp\gametypes\_gamescore::giveplayerscore( "final_rogue", var_11, undefined, 1 );
					var_11 thread maps\mp\gametypes\_rank::giverankxp( "final_rogue" );
					thread maps\mp\_utility::teamplayercardsplash( "callout_final_rogue", var_11 );
					break;
				}
			}
		}
		else if ( level.infect_teamscores["allies"] == 0 )
		{
			level.finalkillcam_winner = "axis";
			level thread maps\mp\gametypes\_gamelogic::endgame( "axis", game["strings"]["allies_eliminated"] );
		}
	}
}

infc_onplayerdisconnect()
{
	level endon( "game_ended" );
	self endon( "eliminated" );
	self waittill( "disconnect" );

	if ( self.team == "spectator" )
		return;

	level.infect_teamscores[self.team]--;
	infc_updateteamscores();

	if ( isdefined( self.infect_isbeingchosen ) || level.infect_chosefirstinfected )
	{
		if ( level.infect_teamscores["allies"] == 0 )
		{
			level.finalkillcam_winner = "axis";
			level thread maps\mp\gametypes\_gamelogic::endgame( "axis", game["strings"]["allies_eliminated"] );
		}
		else if ( level.infect_teamscores["axis"] == 0 )
		{
			if ( level.infect_teamscores["allies"] > 1 )
			{
				level.infect_chosefirstinfected = 0;
				level thread infc_choosefirstinfected();
			}
			else
			{
				level.finalkillcam_winner = "allies";
				level thread maps\mp\gametypes\_gamelogic::endgame( "allies", game["strings"]["allies_eliminated"] );
			}
		}
	}
}

infc_onplayereliminated()
{
	level endon( "game_ended" );

	for (;;)
	{
		level waittill( "player_eliminated", var_0 );
		var_0 notify( "eliminated" );
		level.infect_teamscores[var_0.team]--;
		infc_updateteamscores();

		if ( level.infect_teamscores["allies"] == 0 )
		{
			level.finalkillcam_winner = "axis";
			level thread maps\mp\gametypes\_gamelogic::endgame( "axis", game["strings"]["allies_eliminated"] );
			continue;
		}

		if ( level.infect_teamscores["axis"] == 0 )
		{
			level.finalkillcam_winner = "allies";
			level thread maps\mp\gametypes\_gamelogic::endgame( "allies", game["strings"]["axis_eliminated"] );
		}
	}
}

infc_ondeadevent( var_0 )
{
	return;
}

infc_ontimelimit()
{
	level.finalkillcam_winner = "allies";
	level thread maps\mp\gametypes\_gamelogic::endgame( "allies", game["strings"]["time_limit_reached"] );
}

infc_updateteamscores()
{
	game["teamScores"]["axis"] = level.infect_teamscores["axis"];
	setteamscore( "axis", level.infect_teamscores["axis"] );
	game["teamScores"]["allies"] = level.infect_teamscores["allies"];
	setteamscore( "allies", level.infect_teamscores["allies"] );
}

// ================================================================================================
// loadouts - the stock setspecialloadouts shape, with OUR zombie tables (crash infrastructure:
// the DSR defaultClasses override) and the stock allies table. The per-player spawn kits
// (survivor kit / zombie pistol) are applied in infc_onspawnplayer as clones.
// ================================================================================================

// CUSTOM zombie base table: knife-invariant loadout - NO primary (a primary pistol is
// rejected by giveloadout and leaves the bot weaponless - recorded in bb963e9), a pistol
// PLACEHOLDER in the secondary slot (per-player randomized in infc_loadout_zombie), the
// throwing knife, no offhand. scr zombie dvars are gone: the pistol is always random.
infc_zombie_loadout( var_0 )
{
	level.infect_loadouts[var_0]["loadoutPrimary"] = "none";
	level.infect_loadouts[var_0]["loadoutPrimaryAttachment"] = "none";
	level.infect_loadouts[var_0]["loadoutPrimaryAttachment2"] = "none";
	level.infect_loadouts[var_0]["loadoutPrimaryBuff"] = "specialty_null";
	level.infect_loadouts[var_0]["loadoutPrimaryCamo"] = "none";
	level.infect_loadouts[var_0]["loadoutPrimaryReticle"] = "none";
	level.infect_loadouts[var_0]["loadoutSecondary"] = "iw5_p99";
	level.infect_loadouts[var_0]["loadoutSecondaryAttachment"] = "none";
	level.infect_loadouts[var_0]["loadoutSecondaryAttachment2"] = "none";
	level.infect_loadouts[var_0]["loadoutSecondaryBuff"] = "specialty_null";
	level.infect_loadouts[var_0]["loadoutSecondaryCamo"] = "none";
	level.infect_loadouts[var_0]["loadoutSecondaryReticle"] = "none";
	level.infect_loadouts[var_0]["loadoutEquipment"] = "throwingknife_mp";
	level.infect_loadouts[var_0]["loadoutOffhand"] = "none";
	level.infect_loadouts[var_0]["loadoutPerk1"] = "specialty_longersprint";
	level.infect_loadouts[var_0]["loadoutPerk2"] = "specialty_null";
	level.infect_loadouts[var_0]["loadoutPerk3"] = "specialty_null";
	level.infect_loadouts[var_0]["loadoutDeathstreak"] = "specialty_null";
	level.infect_loadouts[var_0]["loadoutJuggernaut"] = 0;
	level.infect_loadouts[var_0]["loadoutStreakType"] = "assault";
	level.infect_loadouts[var_0]["loadoutKillstreak1"] = "none";
	level.infect_loadouts[var_0]["loadoutKillstreak2"] = "none";
	level.infect_loadouts[var_0]["loadoutKillstreak3"] = "none";
}

infc_setspecialloadouts()
{
	if ( isusingmatchrulesdata() && getmatchrulesdata( "defaultClasses", "axis", 0, "class", "inUse" ) )
	{
		level.infect_loadouts["axis"] = maps\mp\_utility::getmatchrulesspecialclass( "axis", 0 );
		level.infect_loadouts["axis"]["loadoutStreakType"] = "assault";
		level.infect_loadouts["axis"]["loadoutKillstreak1"] = "none";
		level.infect_loadouts["axis"]["loadoutKillstreak2"] = "none";
		level.infect_loadouts["axis"]["loadoutKillstreak3"] = "none";
		// crash infrastructure (kept): force OUR zombie loadout over the DSR class - the
		// DSR's own axis class leaks a throwingknife primary that falls back to iw5_usp45
		// and drives the bot weapon-select into a garbage index (0x40007, live crash)
		infc_zombie_loadout( "axis" );
	}
	else
	{
		infc_zombie_loadout( "axis" );
	}

	if ( isusingmatchrulesdata() && getmatchrulesdata( "defaultClasses", "axis", 5, "class", "inUse" ) )
	{
		level.infect_loadouts["axis_initial"] = maps\mp\_utility::getmatchrulesspecialclass( "axis", 5 );
		level.infect_loadouts["axis_initial"]["loadoutStreakType"] = "assault";
		level.infect_loadouts["axis_initial"]["loadoutKillstreak1"] = "none";
		level.infect_loadouts["axis_initial"]["loadoutKillstreak2"] = "none";
		level.infect_loadouts["axis_initial"]["loadoutKillstreak3"] = "none";
		// crash infrastructure (kept): same override as above for the initial infected
		infc_zombie_loadout( "axis_initial" );
	}
	else
	{
		infc_zombie_loadout( "axis_initial" );
	}

	if ( isusingmatchrulesdata() && getmatchrulesdata( "defaultClasses", "allies", 0, "class", "inUse" ) )
	{
		// NOTE (stock shape): no loadoutKillstreak slots here or below - the stock ladder on
		// the infect gamemode loadout crashes the engine at the first bot spawn (verified
		// twice). The survivor ladder is the custom killstreak layer (manual markers).
		level.infect_loadouts["allies"] = maps\mp\_utility::getmatchrulesspecialclass( "allies", 0 );
	}
	else
	{
		level.infect_loadouts["allies"]["loadoutPrimary"] = "iw5_spas12";
		level.infect_loadouts["allies"]["loadoutPrimaryAttachment"] = "silencer03";
		level.infect_loadouts["allies"]["loadoutPrimaryAttachment2"] = "none";
		level.infect_loadouts["allies"]["loadoutPrimaryBuff"] = "specialty_longerrange";
		level.infect_loadouts["allies"]["loadoutPrimaryCamo"] = "none";
		level.infect_loadouts["allies"]["loadoutPrimaryReticle"] = "none";
		level.infect_loadouts["allies"]["loadoutSecondary"] = "none";
		level.infect_loadouts["allies"]["loadoutSecondaryAttachment"] = "none";
		level.infect_loadouts["allies"]["loadoutSecondaryAttachment2"] = "none";
		level.infect_loadouts["allies"]["loadoutSecondaryBuff"] = "specialty_null";
		level.infect_loadouts["allies"]["loadoutSecondaryCamo"] = "none";
		level.infect_loadouts["allies"]["loadoutSecondaryReticle"] = "none";
		level.infect_loadouts["allies"]["loadoutEquipment"] = "claymore_mp";
		level.infect_loadouts["allies"]["loadoutOffhand"] = "flash_grenade_mp";
		level.infect_loadouts["allies"]["loadoutPerk1"] = "specialty_scavenger";
		level.infect_loadouts["allies"]["loadoutPerk2"] = "specialty_quickdraw";
		level.infect_loadouts["allies"]["loadoutPerk3"] = "specialty_quieter";
		level.infect_loadouts["allies"]["loadoutDeathstreak"] = "specialty_null";
		level.infect_loadouts["allies"]["loadoutJuggernaut"] = 0;
	}
}

// ================================================================================================
// custom layer (1): per-player spawn kits
// ================================================================================================

// the survivor spawn kit: a RANDOM SHOTGUN with xmags in the primary, the FiveSeven tactical
// (xmags) in the secondary, TWO flash grenades natively (the engine gives a flash offhand a
// 2-round clip - _class.gsc:1090-1108) and a bouncing betty. Per-player clone of the team
// table (the container lives in THIS script's variable tree - see the header). Master switch
// scr_infect_custom_streaks (default on): "0" = the stock base table.
infc_loadout_survivor()
{
	if ( getdvar( "scr_infect_custom_streaks" ) == "0" )
		return;

	if ( !isdefined( self.pers["gamemodeLoadout"] ) )
		return;

	var_5 = [];
	var_5[var_5.size] = "iw5_spas12";
	var_5[var_5.size] = "iw5_striker";
	var_5[var_5.size] = "iw5_1887";
	var_5[var_5.size] = "iw5_ksg";

	var_0 = undefined;

	foreach ( var_2, var_1 in self.pers["gamemodeLoadout"] )
		var_0[var_2] = var_1;

	var_0["loadoutPrimary"] = var_5[randomint( var_5.size )];
	var_0["loadoutPrimaryAttachment"] = "xmags";
	var_0["loadoutPrimaryAttachment2"] = "none";
	var_0["loadoutSecondary"] = "iw5_fnfiveseven";
	var_0["loadoutSecondaryAttachment"] = "xmags";
	var_0["loadoutSecondaryAttachment2"] = "tactical";
	var_0["loadoutEquipment"] = "bouncingbetty_mp";
	var_0["loadoutOffhand"] = "flash_grenade_mp";

	self.pers["gamemodeLoadout"] = var_0;
}

// the zombie pistol prop: a RANDOM pistol in the secondary slot (the only slot giveloadout
// accepts a pistol in), attachments none. The clip AND the reserve are zeroed post-spawn by
// infc_empty_zombie_clip (a loadout table cannot express "0 rounds") - the AI melee
// invariant holds on every pistol of the pool (can_fire() == false -> the bot knives).
// Bots' non-firing is enforced upstream by bots_aim's unconditional axis gate
// (bots_aim_can_fire -> false for axis - bots.gsc untouched); the GSC zeroing is best-effort
// and the only defense for HUMAN zombies.
infc_loadout_zombie()
{
	if ( !isdefined( self.pers["gamemodeLoadout"] ) )
		return;

	var_5 = [];
	var_5[var_5.size] = "iw5_p99";
	var_5[var_5.size] = "iw5_usp45";
	var_5[var_5.size] = "iw5_mp412";
	var_5[var_5.size] = "iw5_fnfiveseven";

	var_0 = undefined;

	foreach ( var_2, var_1 in self.pers["gamemodeLoadout"] )
		var_0[var_2] = var_1;

	var_0["loadoutSecondary"] = var_5[randomint( var_5.size )];
	var_0["loadoutSecondaryAttachment"] = "none";
	var_0["loadoutSecondaryAttachment2"] = "none";

	self.pers["gamemodeLoadout"] = var_0;
}
```

### Success Criteria:

#### Automated Verification:
- [x] Bridge symbol set complete: `grep -oE "^infc_[a-z]+" examples/infect/infect_custom.gsc | sort -u` lists at least the 16 bridge-called names (infc_main, infc_initializematchrules, infc_onprecachegametype, infc_onstartgametype, infc_onplayerconnect, infc_onspawnplayer, infc_getspawnpoint, infc_choosefirstinfected, infc_setinitialtonormalinfected, infc_onplayerkilled, infc_onplayerdisconnect, infc_onplayereliminated, infc_ondeadevent, infc_ontimelimit, infc_updateteamscores, infc_setspecialloadouts)
- [x] Dvar layers gone: `grep -cE "scr_infect_custom_(initial|survivorhp|zombiehp|zombiespeed|drafttime|zombiegun|zombieattach|roguegun|rogueammo|roguestock|shotguns|ladder|anticamp|welcome|extras)" examples/infect/infect_custom.gsc` returns 0 (only scr_infect_custom_streaks may remain)
- [x] extras references gone: `grep -ciE "infect_extras|infx_" examples/infect/infect_custom.gsc` returns 0
- [x] Custom rogue chain gone: `grep -cE "infc_arm_final_rogue|infc_last_rogue_reward|infc_take_rogue_gun|infc_rogue_gun|ac130_105mm|scr_infect_custom_rogue" examples/infect/infect_custom.gsc` returns 0 (the stock draft_rogue/final_rogue score and splash strings are stock behavior and expected to remain)
- [x] Removed layers gone: `grep -cE "infc_hp_loop|infc_banner|infc_zombie_speed|infc_convert|infc_cfg_" examples/infect/infect_custom.gsc` returns 0
- [x] Zombie/survivor per-player kits wired: `grep -c "infc_loadout_survivor\|infc_loadout_zombie" examples/infect/infect_custom.gsc` returns >= 4 (2 defs + 2 call sites)
- [x] No Phase 2+ forward references: `grep -c "infc_ks_" examples/infect/infect_custom.gsc` returns 0
- [x] Compiles: `bash tools/compile_all.sh` exits 0

#### Manual Verification:
- [ ] Server boots infect; survivors spawn with a random shotgun (xmags), FiveSeven (xmags+tactical), exactly 2 flash grenades, a betty
- [ ] Zombies: knife + throwing knife + a random pistol that never fires; zombie move speed = stock; draft timer shows 8 s; exactly ONE initial infected is drafted
- [ ] No custom final-rogue armament: the last survivor is NOT handed a gun (no 105 mm, no custom banner); the stock final-rogue score splash still appears (stock behavior, kept by the 1:1 port)
- [ ] scr_infect_custom_streaks 0 in Server.cfg -> survivors get the stock base table (spas12/claymore/flash), zombies keep the empty pistol

## Phase 2: Killstreak runtime layer (marker, crate, kits)

### Overview

Аппенд киллстрик-слоя в `infect_custom.gsc`: конфиг (мастер+лестница), пулы (lazy), начисление на киллах, выдача/наблюдение маркера, refresh-очередь, reset, ящик (спавн/захват/timeout), три кита (снайперка/броня/джаг+свап+радар). Функции самодостаточны — файл компилируется, никто их ещё не вызывает. Depends on Phase 1; can run in parallel with Phase 4.

### Changes Required:

#### 2. examples/infect/infect_custom.gsc

**File**: examples/infect/infect_custom.gsc
**Changes**: MODIFY — аппенд секции «survivor killstreak layer» в конец файла.

```

// ================================================================================================
// custom layer (2): the survivor killstreak ladder - 3 streaks on OWN kill counters
// (2/6/10, allies-gated), invoked MANUALLY: the marker weapon airdrop_marker_mp lands in
// action slot 4, the player throws it like a grenade, the crate falls where it blew, the
// stock capture machinery (cratesetupforuse + capture thinks) applies the kit. NO stock
// killstreak plumbing is touched: no loadoutKillstreak slots (crash at first bot spawn,
// verified twice), no pers["killstreaks"]/killstreaksState writes, no clearkillstreaks
// (SetPlayerData mid-death corrupts the VM). Bots cannot select slot-4 weapons from GSC
// (switchtoweapon longjmps - loader history 693c3b1), so a BOT gets its crate spawned
// right next to it the moment the streak is ready (the shape the previous layer ran live).
// Dvars (defaults = the shipped state, set them in admin/Server.cfg):
//   scr_infect_custom_streaks   master switch, "0" = the whole layer sleeps      (default 1)
//   scr_infect_custom_ladder    comma-separated kill thresholds                  (default "2,6,10")
// Rungs (ladder index): 0 = KS1 sniper crate (2 kills), 1 = KS2 armor crate (6 kills),
// 2 = KS3 juggernaut crate (10 kills). "0" as a threshold value = that rung is off.
// The crate entity carries a STRING cratetype (the stock capture machinery string-matches
// the field - cratesetupforuse / crateusejuggernautupdater - and the live-verified shape of
// the previous layer did the same); the rung INDEX stays player-side only.
// Crediting (infc_ks_onkill) and the conversion reset (infc_ks_reset) are wired into the
// gametype callbacks in the next phase of this plan - the functions here are complete.
// ================================================================================================

infc_ks_enabled()
{
	return getdvar( "scr_infect_custom_streaks" ) != "0";
}

infc_ks_cfg_ladder()
{
	var_0 = getdvar( "scr_infect_custom_ladder" );

	if ( var_0 == "" )
		var_0 = "2,6,10";

	var_1 = [];

	foreach ( var_3 in strtok( var_0, "," ) )
		var_1[var_1.size] = int( var_3 );

	return var_1;
}

// the crate id the stock machinery string-matches (player-side rung -> entity field)
infc_ks_kitname( var_0 )
{
	if ( var_0 == 0 )
		return "infc_marksman";

	if ( var_0 == 1 )
		return "infc_armor";

	if ( var_0 == 2 )
		return "infc_jugg";

	return "";
}

// the ALLIES attacker climbs the ladder (a zombie must never earn a streak). Runs in the
// kill-callback frame: reads counters only; everything else is deferred (0.3 s discipline).
infc_ks_onkill()
{
	self endon( "disconnect" );

	if ( !isdefined( self.team ) || self.team != "allies" || !infc_ks_enabled() )
		return;

	var_3 = infc_ks_cfg_ladder();

	for ( var_1 = 0; var_1 < var_3.size; var_1++ )
	{
		if ( var_3[var_1] <= 0 )
			continue;

		if ( isdefined( self.infc_ks_ready[var_1] ) || self.kills < var_3[var_1] )
			continue;

		self.infc_ks_ready[var_1] = 1;
		self thread infc_ks_streak_ready( var_1 );
	}
}

// the reward is issued OUT of the kill-callback frame (0.3 s): weapon/class work in the
// middle of the onplayerkilled notify corrupts the engine's single VM frame (0x4DECA6)
infc_ks_streak_ready( var_0 )
{
	self endon( "disconnect" );
	wait 0.3;

	if ( !infc_ks_enabled() || !maps\mp\_utility::isreallyalive( self ) || self.team != "allies" )
		return;

	if ( !isdefined( self.infc_ks_ready[var_0] ) )
		return;   // a conversion reset wiped it while we slept

	// bots cannot use action-slot-4 weapons (dll lesson): crate at their feet, streak consumed
	if ( issubstr( self.name, "bot" ) )
	{
		self.infc_ks_ready[var_0] = undefined;
		var_1 = randomint( 512 ) - 256;
		var_2 = randomint( 512 ) - 256;
		level thread infc_ks_spawn_crate( ( self.origin[0] + var_1, self.origin[1] + var_2, self.origin[2] ), self, var_0 );
		return;
	}

	// humans: one marker in the inventory at a time - further ready streaks wait in the
	// queue until the current crate resolves (infc_ks_refresh_marker re-issues)
	if ( isdefined( self.infc_ks_marker_streak ) )
		return;

	infc_ks_issue_marker( var_0 );
}

infc_ks_issue_marker( var_0 )
{
	self notify( "infc_ks_marker_done" );   // kill a stale watch from an earlier marker
	self.infc_ks_marker_streak = var_0;
	self.infc_ks_marker_thrown = undefined;

	maps\mp\_utility::_giveweapon( "airdrop_marker_mp" );
	maps\mp\_utility::_setactionslot( 4, "weapon", "airdrop_marker_mp" );
	self thread infc_ks_marker_watch( var_0 );
}

// the throw: the marker is a grenade-type weapon, "grenade_fire" carries (grenade, weapon)
// - the same notify the stock airdrop watcher rides (_airdrop.gsc watchairdropmarker)
infc_ks_marker_watch( var_0 )
{
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "infc_ks_marker_done" );

	for ( ;; )
	{
		self waittill( "grenade_fire", var_1, var_2 );

		if ( !isdefined( var_2 ) || var_2 != "airdrop_marker_mp" )
			continue;

		self.infc_ks_ready[var_0] = undefined;
		self.infc_ks_marker_thrown = 1;
		var_1.owner = self;
		// stock parity: a marker stuck on geometry detonates instead of vanishing
		// (_airdrop.gsc airdropdetonateonstuck) - otherwise "explode" never fires and the
		// pending-marker queue would wedge for the round
		var_1 thread maps\mp\killstreaks\_airdrop::airdropdetonateonstuck();
		var_1 thread infc_ks_marker_detonate( self, var_0 );
		return;
	}
}

// the crate falls where the marker blew (the C# original - not near the killer). Runs on
// the grenade entity, so the spawn is threaded onto level (the grenade is deleted right
// after it blows).
infc_ks_marker_detonate( var_1, var_0 )
{
	self endon( "death" );
	self waittill( "explode", var_2 );

	if ( !isdefined( var_1 ) || !isplayer( var_1 ) )
		return;

	level thread infc_ks_spawn_crate( var_2, var_1, var_0 );
}

// guarded takeweapon: scans the inventory first (a takeweapon on a weapon the player does
// not hold is the same longjmp class as the documented switchtoweapon inventory miss)
infc_ks_take_weapon( var_0 )
{
	var_1 = self getweaponslistall();

	if ( !isdefined( var_1 ) )
		return;

	foreach ( var_3 in var_1 )
	{
		if ( var_3 == var_0 )
		{
			self takeweapon( var_0 );
			return;
		}
	}
}

// guarded has-weapon scan (the file carries no includes; same shape as infc_ks_take_weapon)
infc_ks_has_weapon( var_0 )
{
	var_1 = self getweaponslistall();

	if ( !isdefined( var_1 ) )
		return 0;

	foreach ( var_3 in var_1 )
	{
		if ( var_3 == var_0 )
			return 1;
	}

	return 0;
}

// conversion reset (wired into every conversion path in the next phase): strip the whole
// progression - the marker weapon, the slot, the ready queue, the pending crate index
infc_ks_reset()
{
	self notify( "infc_ks_marker_done" );
	self.infc_ks_ready = undefined;
	self.infc_ks_marker_streak = undefined;
	self.infc_ks_marker_thrown = undefined;
	self thread infc_ks_take_weapon( "airdrop_marker_mp" );
	maps\mp\_utility::_setactionslot( 4, "" );
}

// re-issues the marker after a crate resolved (and after any giveloadout - the class
// applier clears action slot 4 and takes non-loadout weapons on every application)
infc_ks_refresh_marker()
{
	self endon( "disconnect" );

	if ( !infc_ks_enabled() || !maps\mp\_utility::isreallyalive( self ) || self.team != "allies" )
		return;

	if ( isdefined( self.infc_ks_marker_streak ) )
	{
		// self-heal: a kit applied concurrently (giveloadout) may have stripped the marker
		// weapon and slot 4 AFTER this marker was issued but BEFORE it was thrown - re-arm.
		// A thrown marker (crate airborne) is NOT re-armed: the throw already consumed it.
		if ( !isdefined( self.infc_ks_marker_thrown ) && !infc_ks_has_weapon( "airdrop_marker_mp" ) )
		{
			maps\mp\_utility::_giveweapon( "airdrop_marker_mp" );
			maps\mp\_utility::_setactionslot( 4, "weapon", "airdrop_marker_mp" );
		}

		return;   // a crate is still out for the current marker
	}

	var_1 = infc_ks_cfg_ladder();

	for ( var_0 = 0; var_0 < var_1.size; var_0++ )
	{
		if ( isdefined( self.infc_ks_ready[var_0] ) )
		{
			infc_ks_issue_marker( var_0 );
			return;
		}
	}

	// nothing ready: make sure no marker/slot 4 residue remains
	self thread infc_ks_take_weapon( "airdrop_marker_mp" );
	maps\mp\_utility::_setactionslot( 4, "" );
}

// deferred refresh for resolve paths that run inside a notify frame (the crate "captured"
// waittill): marker weapon work must land 0.3 s out of the frame, re-checked
infc_ks_refresh_deferred()
{
	self endon( "disconnect" );
	wait 0.3;

	if ( !infc_ks_enabled() || !maps\mp\_utility::isreallyalive( self ) || self.team != "allies" )
		return;

	self thread infc_ks_refresh_marker();
}

// air height: the map's airstrikeheight entity (what the stock getflyheightoffset reads),
// fallback = 850 (the stock no-entity fallback)
infc_ks_airheight()
{
	if ( !isdefined( level.infc_ks_airheight ) )
	{
		var_0 = getent( "airstrikeheight", "targetname" );
		level.infc_ks_airheight = 850;

		if ( isdefined( var_0 ) )
			level.infc_ks_airheight = var_0.origin[2];
	}

	return level.infc_ks_airheight;
}

// the crate: the shape the previous layer ran live (script_model + the map's crate
// collision + a physics fall; landing = origin stability <= 30 s), then the STOCK capture
// contract. Runs on the level thread (called with "level thread" - no self usage inside).
infc_ks_spawn_crate( var_0, var_1, var_2 )
{
	if ( !isdefined( level.airdropcratecollision ) )
	{
		setarchive( "printconsole", "INFECT-KS: no airdropcratecollision on this map - crate skipped" );

		// do not wedge the owner's pending-marker queue on a map without the collision brush
		if ( isdefined( var_1 ) && isplayer( var_1 ) && isdefined( var_1.infc_ks_marker_streak ) && var_1.infc_ks_marker_streak == var_2 )
		{
			var_1.infc_ks_marker_streak = undefined;
			var_1.infc_ks_marker_thrown = undefined;
			var_1 thread infc_ks_refresh_deferred();
		}

		return;
	}

	// the owner can disconnect during the marker flight or the crate fall (stock
	// dropthecrate guards the same surface with owner endon("disconnect"))
	if ( !isdefined( var_1 ) || !isplayer( var_1 ) )
		return;

	var_3 = spawn( "script_model", ( var_0[0], var_0[1], infc_ks_airheight() ) );
	var_3 setmodel( "com_plasticcase_friendly" );
	var_3.targetname = "care_package";
	var_3.team = var_1.team;
	var_3.owner = var_1;
	var_3.cratetype = infc_ks_kitname( var_2 );   // STRING - the stock capture machinery string-matches it
	var_3 clonebrushmodeltoscriptmodel( level.airdropcratecollision );
	var_3 physicslaunchserver( ( 0.0, 0.0, 0.0 ), ( 0.0, 0.0, 0.0 ) );

	// landing: the origin stops moving
	var_4 = var_3.origin;

	for ( var_5 = 0; var_5 < 60; var_5++ )
	{
		wait 0.5;

		if ( !isdefined( var_3 ) )
			return;

		if ( distance( var_3.origin, var_4 ) < 5 )
			break;

		var_4 = var_3.origin;
	}

	if ( !isdefined( var_3 ) )
		return;

	var_3 thread infc_ks_crate_waitcapture( var_2, var_1 );
}

// the stock capture contract on our crate: hint + use holds; owner 0.5 s, others 3 s.
// var_0 = the ladder rung; var_1 = the crate OWNER (NOT the capturer - the capturer
// arrives as the "captured" payload var_3 below). A zombie looting the crate wastes it
// (denial) - kits are survivors-only.
infc_ks_crate_waitcapture( var_0, var_1 )
{
	self endon( "death" );

	var_2 = game["strings"]["ammo_hint"];

	if ( var_0 == 0 )
		var_2 = game["strings"]["heli_sniper_hint"];
	else if ( var_0 == 1 )
		var_2 = game["strings"]["light_armor_hint"];
	else if ( var_0 == 2 )
		var_2 = game["strings"]["juggernaut_hint"];

	self maps\mp\killstreaks\_airdrop::cratesetupforuse( var_2, "all", "specialty_carepackage_crate" );
	self thread maps\mp\killstreaks\_airdrop::crateothercapturethink();
	self thread maps\mp\killstreaks\_airdrop::crateownercapturethink();
	self thread infc_ks_crate_timeout();

	for ( ;; )
	{
		self waittill( "captured", var_3 );

		if ( isdefined( var_3 ) && isplayer( var_3 ) )
		{
			var_3 playlocalsound( "ammo_crate_use" );

			if ( isdefined( var_3.team ) && var_3.team == "allies" )
				var_3 thread infc_ks_kit_deferred( var_0 );

			// the OWNER's queued marker resolved (whether he captured it himself or not) -
			// deferred: the refresh hands out a weapon, which must not run in this frame
			if ( isdefined( var_1 ) && isplayer( var_1 ) && isdefined( var_1.infc_ks_marker_streak ) && var_1.infc_ks_marker_streak == var_0 )
			{
				var_1.infc_ks_marker_streak = undefined;
				var_1.infc_ks_marker_thrown = undefined;
				var_1 thread infc_ks_refresh_deferred();
			}
		}

		self maps\mp\killstreaks\_airdrop::deletecrate();
		return;
	}
}

// safety: an uncaptured crate goes away after a minute - the owner's queued slot frees up
infc_ks_crate_timeout()
{
	self endon( "death" );
	wait 60;

	if ( !isdefined( self ) )
		return;

	if ( isdefined( self.owner ) && isplayer( self.owner ) && isdefined( self.owner.infc_ks_marker_streak ) && infc_ks_kitname( self.owner.infc_ks_marker_streak ) == self.cratetype )
	{
		self.owner.infc_ks_marker_streak = undefined;
		self.owner.infc_ks_marker_thrown = undefined;
		self.owner thread infc_ks_refresh_deferred();
	}

	self maps\mp\killstreaks\_airdrop::deletecrate();
}

// the kit is applied OUT of the capture notify (0.3 s), re-checking life/team - the same
// discipline as every reward in this gamemode
infc_ks_kit_deferred( var_0 )
{
	self endon( "disconnect" );
	wait 0.3;

	if ( !infc_ks_enabled() || !maps\mp\_utility::isreallyalive( self ) || self.team != "allies" )
		return;

	// called synchronously so the tail refresh below always runs AFTER the kit's
	// giveloadout (the kit functions carry their own endon(death) guards)
	if ( var_0 == 0 )
		infc_ks_kit_sniper();
	else if ( var_0 == 1 )
		infc_ks_kit_armor();
	else if ( var_0 == 2 )
		infc_ks_kit_jugg();

	self thread infc_ks_refresh_marker();
}

// ---- the kits: loadout tables through the stock class applier (never raw giveweapon) ----

infc_ks_clone_loadout()
{
	var_0 = undefined;

	if ( isdefined( self.pers["gamemodeLoadout"] ) )
	{
		foreach ( var_2, var_1 in self.pers["gamemodeLoadout"] )
			var_0[var_2] = var_1;
	}

	return var_0;
}

infc_ks_apply_kit( var_0 )
{
	self.pers["gamemodeLoadout"] = var_0;
	self maps\mp\gametypes\_class::giveloadout( self.team, "gamemode" );
}

infc_ks_pick( var_0 )
{
	if ( !isdefined( var_0 ) || var_0.size == 0 )
		return "";

	return var_0[randomint( var_0.size )];
}

infc_ks_splash( var_0 )
{
	self playlocalsound( "earn_perk" );
	iprintlnbold( "^8" + self.name + "^7 " + var_0 + "^7!" );
}

// KS1 (2 kills): a random sniper + claymore + flash; the FiveSeven stays in the secondary
infc_ks_kit_sniper()
{
	self endon( "disconnect" );
	self endon( "death" );

	var_4 = [];
	var_4[var_4.size] = "iw5_msr";
	var_4[var_4.size] = "iw5_l96a1";
	var_4[var_4.size] = "iw5_dragunov";
	var_4[var_4.size] = "iw5_mk14";

	var_0 = infc_ks_clone_loadout();

	var_0["loadoutPrimary"] = infc_ks_pick( var_4 );
	var_0["loadoutPrimaryAttachment"] = "vzscope";   // buildweaponname -> <weapon>scopevz
	var_0["loadoutPrimaryAttachment2"] = "none";
	var_0["loadoutPrimaryReticle"] = "none";
	var_0["loadoutSecondary"] = "iw5_fnfiveseven";
	var_0["loadoutSecondaryAttachment"] = "xmags";
	var_0["loadoutSecondaryAttachment2"] = "tactical";
	var_0["loadoutEquipment"] = "claymore_mp";
	var_0["loadoutOffhand"] = "flash_grenade_mp";
	var_0["loadoutPerk1"] = "specialty_autospot";
	var_0["loadoutPerk2"] = "specialty_holdbreath";
	var_0["loadoutPerk3"] = "specialty_longerrange";

	infc_ks_apply_kit( var_0 );
	infc_ks_splash( "got the Marksman kit" );
}

// KS2 (6 kills): the stock light armor + trophy (offhand = the perk slot, _class.gsc
// isvalidoffhand) + semtex (equipment = the only slot that accepts it, isvalidequipment);
// the current primary is kept (the clone's weapon slots stay untouched)
infc_ks_kit_armor()
{
	self endon( "disconnect" );
	self endon( "death" );

	var_0 = infc_ks_clone_loadout();

	var_0["loadoutEquipment"] = "semtex_mp";
	var_0["loadoutOffhand"] = "trophy_mp";
	var_0["loadoutPerk1"] = "_specialty_blastshield";
	var_0["loadoutPerk2"] = "specialty_stun_resistance";
	var_0["loadoutPerk3"] = "specialty_marksman";

	infc_ks_apply_kit( var_0 );
	maps\mp\perks\_perkfunctions::givelightarmor();
	infc_ks_splash( "got the Blast Shield kit" );
}

// KS3 (10 kills): the stock juggernaut (model/HP/overlay/juggremover) + a random LMG
// (NOT the stock iw5_m60jugg) + the recon portable radar
infc_ks_kit_jugg()
{
	self endon( "disconnect" );
	self endon( "death" );

	if ( self maps\mp\_utility::isjuggernaut() )
		return;

	self maps\mp\killstreaks\_juggernaut::givejuggernaut( "juggernaut" );
	self thread infc_ks_jugg_loadout();
	infc_ks_splash( "became the Juggernaut" );
}

// the post-swap: the jugg class gun -> a random LMG with grip+reflex, plus the recon radar
// (the physical radar entity of the recon branch + the portable radar perk). Deferred past
// givejuggernaut's own 0.05 wait so we never fight the class application mid-flight.
infc_ks_jugg_loadout()
{
	self endon( "disconnect" );
	self endon( "death" );
	wait 0.3;

	if ( !maps\mp\_utility::isreallyalive( self ) || !self maps\mp\_utility::isjuggernaut() )
		return;

	var_4 = [];
	var_4[var_4.size] = "iw5_m60";
	var_4[var_4.size] = "iw5_mk46";
	var_4[var_4.size] = "iw5_pecheneg";
	var_4[var_4.size] = "iw5_sa80";
	var_4[var_4.size] = "iw5_mg36";

	var_0 = infc_ks_pick( var_4 );
	var_1 = maps\mp\gametypes\_class::buildweaponname( var_0, "grip", "reflex", "none", "none" );
	self thread infc_ks_take_weapon( "iw5_m60jugg_mp" );
	maps\mp\_utility::_giveweapon( var_1 );
	self switchtoweapon( var_1 );

	// the recon radar: the physical blip source (juggremover deletes it via personalradar
	// on lost_juggernaut/death) + the perk the recon class carries in its equipment slot
	var_2 = spawn( "script_model", self.origin );
	var_2.team = self.team;
	var_2 makeportableradar( self );
	self.personalradar = var_2;
	self thread maps\mp\killstreaks\_juggernaut::radarmover( var_2 );
	maps\mp\_utility::giveperk( "specialty_portable_radar", 0 );   // 2-arg stock call shape
}
```

### Success Criteria:

#### Automated Verification:
- [x] Compiles (union with locked Phase 1): `bash tools/compile_all.sh` exits 0
- [x] All isreallyalive calls qualified: `grep -n "isreallyalive" examples/infect/infect_custom.gsc | grep -vc "maps\\\\mp\\\\_utility::isreallyalive"` returns 0
- [x] Layer present: `grep -c "infc_ks_" examples/infect/infect_custom.gsc` returns >= 65
- [x] Marker plumbing present: `grep -c "airdrop_marker_mp" examples/infect/infect_custom.gsc` returns >= 6
- [x] Stuck-marker parity: `grep -c "airdropdetonateonstuck" examples/infect/infect_custom.gsc` returns >= 1
- [x] String cratetype: `grep -c "var_3.cratetype = infc_ks_kitname" examples/infect/infect_custom.gsc` returns 1
- [x] Thrown-flag lifecycle: `grep -c "infc_ks_marker_thrown" examples/infect/infect_custom.gsc` returns >= 7 (issue, watch-throw, reset, capture-resolve, timeout-resolve, guard-resolve, heal-check)
- [x] No stock killstreak plumbing in code: `grep -v "^[[:space:]]*//" examples/infect/infect_custom.gsc | grep -cE "pers\[\"killstreaks\"\]|killstreaksState|givekillstreak|clearkillstreaks"` returns 0
- [x] No killstreak slot values beyond "none": `grep -E "loadoutKillstreak[123]" examples/infect/infect_custom.gsc | grep -vc "\"none\""` returns 0
- [x] Valid kit slots: `grep -c 'var_0\["loadoutOffhand"\] = "trophy_mp"' examples/infect/infect_custom.gsc` returns 1; `grep -c 'var_0\["loadoutEquipment"\] = "semtex_mp"' examples/infect/infect_custom.gsc` returns 1
- [x] Jugg machinery: `grep -cE "givejuggernaut|makeportableradar|buildweaponname" examples/infect/infect_custom.gsc` returns >= 3
- [x] All 26 layer defs present: `grep -cE "^infc_ks_(enabled|cfg_ladder|kitname|onkill|streak_ready|issue_marker|marker_watch|marker_detonate|take_weapon|has_weapon|reset|refresh_marker|refresh_deferred|airheight|spawn_crate|crate_waitcapture|crate_timeout|kit_deferred|clone_loadout|apply_kit|pick|splash|kit_sniper|kit_armor|kit_jugg|jugg_loadout)\(" examples/infect/infect_custom.gsc` returns 26
- [x] No per-kit tail refreshes (single tail in kit_deferred + refresh_deferred handoff): `grep -c "thread infc_ks_refresh_marker" examples/infect/infect_custom.gsc` returns 2

#### Manual Verification:
- [ ] Inspection: the ladder math reads kills vs the parsed thresholds (2/6/10 default), gates on attacker team allies, marks infc_ks_ready per rung, defers 0.3 s and re-checks life/team
- [ ] Inspection: one-marker-at-a-time invariant - infc_ks_marker_streak set at issue; the throw clears infc_ks_ready[rung] and sets infc_ks_marker_thrown (streak stays pending until the crate resolves); the capture path, the timeout path and the no-collision guard clear streak+thrown on the OWNER and defer the refresh; refresh_marker self-heals a concurrently-stripped un-thrown marker
- [ ] Inspection: deferred threads carry endon(disconnect) + a post-wait isreallyalive/team re-check; endon(death) additionally guards the kit appliers, the marker watcher and the grenade-side threads; no thread self-notifies its own endon string before finishing its work; nothing runs weapon/entity work inside a notify frame

## Phase 3: Integration wiring

### Overview

Малые MODIFY-диффы в существующие функции `infect_custom.gsc`: прекеш маркера/шейдера, начисление в `onplayerkilled`, reset во всех трёх путях конверсии. Старт-хук НЕ нужен — слой полностью событийный (прекеш — в precache-хуке, начисление — на киллах, reset — на конверсиях), поэтому onstartgametype не трогается. Depends on Phase 2.

### Changes Required:

#### 3. examples/infect/infect_custom.gsc

**File**: examples/infect/infect_custom.gsc
**Changes**: MODIFY — 4 точечных вставки (onprecachegametype — замена тела, choosefirstinfected, setinitialtonormalinfected, onplayerkilled ×2).

```
DIFF 1 — infc_onprecachegametype (replace whole function):
infc_onprecachegametype()
{
	precachestring( &"MP_CONSCRIPTION_STARTS_IN" );

	// CUSTOM (survivor progression): the marker weapon + the crate head icon - precacheitem
	// matches the stock initkillstreakdata precache of the killstreakTable weapon column
	// (_killstreaks.gsc:111-141); the shader is the crate head icon the previous layer
	// shipped live on this install (see its header, :65-67)
	precacheitem( "airdrop_marker_mp" );
	precacheshader( "specialty_carepackage_crate" );
}

DIFF 2 — infc_choosefirstinfected: after the lines
	var_0.infect_isbeingchosen = 1;
	var_0 endon( "disconnect" );
insert:
	// CUSTOM (survivor progression): a converted survivor must not carry the marker or the
	// ready queue into the zombie life (the documented foreign-weapon conversion corruption)
	var_0 thread infc_ks_reset();

DIFF 3 — infc_setinitialtonormalinfected: after the line
	self.isinitialinfected = undefined;
insert:
	// CUSTOM (survivor progression): strip the marker/queue on this conversion path too
	self thread infc_ks_reset();

DIFF 4a — infc_onplayerkilled: at the very top of the function body (before the main conversion if), insert:
	// CUSTOM (survivor progression): the ALLIES attacker climbs the ladder (zombies never
	// earn - the gate is inside). Reads counters only in this frame; the rest defers.
	if ( isdefined( var_1 ) && isplayer( var_1 ) && var_1 != self )
		var_1 thread infc_ks_onkill();

DIFF 4b — infc_onplayerkilled: inside the conversion branch, immediately after the line
		self.addtoteam = "axis";
insert:
		self thread infc_ks_reset();   // CUSTOM: the victim's marker/queue die with the survivor life
```

### Success Criteria:

#### Automated Verification:
- [x] Compiles (union with locked Phases 1-2): `bash tools/compile_all.sh` exits 0
- [x] Crediting wired: `grep -c "infc_ks_onkill" examples/infect/infect_custom.gsc` returns >= 2 (def + the onplayerkilled call)
- [x] Reset wired on all three conversion paths: `grep -c "thread infc_ks_reset" examples/infect/infect_custom.gsc` returns 3 (choosefirstinfected, setinitialtonormalinfected, onplayerkilled)
- [x] Marker precached: `grep -c 'precacheitem( "airdrop_marker_mp" )' examples/infect/infect_custom.gsc` returns 1; `grep -c 'precacheshader( "specialty_carepackage_crate" )' examples/infect/infect_custom.gsc` returns 1
- [x] No new function definitions in this phase: `grep -cE "^infc_ks_" examples/infect/infect_custom.gsc` still returns 26 (the count from Phase 2 did not grow)

#### Manual Verification:
- [ ] Inspection: in all three conversion paths infc_ks_reset runs BEFORE the victim's respawn (faux_spawn/spawnplayer) - the Phase 1 infc_empty_zombie_clip sweep stays as the last-resort net
- [ ] Inspection: the onkill hook passes the ATTACKER (var_1) and the allies gate lives inside infc_ks_onkill; the reset in onplayerkilled targets the VICTIM (self) mid-death (takeweapon precedent: the previous layer's rogue-gun removal)
- [ ] Live smoke (deferred to deploy): a survivor holding a ready marker is converted -> no crash, the zombie holds no marker, post-conversion kills do not progress the ladder until thresholds are re-reached

## Phase 4: Extras demolition + build

### Overview

Снос `infect_extras.gsc` (обе копии), вычистка `compile_all.sh`, пересборка `--dist`, grep-верификация нуля ссылок. Depends on Phase 1; can run in parallel with Phases 2-3.

### Changes Required:

#### 4. examples/infect/infect_extras.gsc

**File**: examples/infect/infect_extras.gsc
**Changes**: DELETE — файл сносится (untracked в git — снос окончателен; геймплей полностью замещён Phase-2 слоём и задокументирован в FRD). `rm examples/infect/infect_extras.gsc`

#### 5. dist/custom_scripts/maps/mp/infect_extras.gsc

**File**: dist/custom_scripts/maps/mp/infect_extras.gsc
**Changes**: DELETE — зеркальная копия сносится. `rm dist/custom_scripts/maps/mp/infect_extras.gsc` (плюс ручной снос в папке игры при деплое — Manual Verification).

#### 6. tools/compile_all.sh

**File**: tools/compile_all.sh
**Changes**: MODIFY — три удаления строк + две правки текста (якоря сверены по содержимому с живым файлом, строки 27/32/54/55).

```
# tools/compile_all.sh - three line deletions + two text edits:

# line 27 (comment above the infect block), OLD:
# infect gametype: the bridge override + the logic script + the InfectedServer progression layer
# NEW:
# infect gametype: the bridge override + the logic script (stock + the survivor progression layer)

# line 32, DELETE the whole line:
[ $fail = 0 ] && cc examples/infect/infect_extras.gsc maps/mp/infect_extras

# line 54, DELETE the whole line:
  cp examples/infect/infect_extras.gsc dist/custom_scripts/maps/mp/infect_extras.gsc

# line 55 (echo), OLD:
  echo "copied to dist/custom_scripts/maps/mp (+ gametypes/infect.gsc, infect_custom.gsc, infect_extras.gsc)"
# NEW:
  echo "copied to dist/custom_scripts/maps/mp (+ gametypes/infect.gsc, infect_custom.gsc)"
```

Затем регенерация dist: `bash tools/compile_all.sh --dist` (перезаписывает dist/custom_scripts/maps/mp/infect_custom.gsc финальным состоянием examples/ после Phase 3; строка копирования extras удаляется ДО запуска).

### Success Criteria:

#### Automated Verification:
- [x] Extras copies gone: `test ! -f examples/infect/infect_extras.gsc && test ! -f dist/custom_scripts/maps/mp/infect_extras.gsc` exits 0
- [x] Build clean without extras: `bash tools/compile_all.sh --dist` exits 0
- [x] dist has no extras: `ls dist/custom_scripts/maps/mp/ | grep -ci extras` returns 0
- [x] compile_all.sh clean: `grep -ci "infect_extras" tools/compile_all.sh` returns 0
- [x] Zero references repo-wide (code + configs; docs in .rpiv и бинарные зипы исключены): `grep -riIE "infect_extras|infx_" . --exclude-dir=.git --exclude-dir=.rpiv | wc -l` returns 0
- [x] Final source matches locked plan: после `bash tools/compile_all.sh --dist` — `grep -c "infc_ks_" dist/custom_scripts/maps/mp/infect_custom.gsc` returns >= 65

#### Manual Verification:
- [ ] Deploy step (вне репо): удалить C:/Games/Call of Duty - Modern Warfare 3/custom_scripts/maps/mp/infect_extras.gsc И его кэш-артефакты (infect_extras.code/.hash если есть) — stale-блоб удалённого скрипта исторически продолжал жить (commit bb963e9)
- [ ] Live session по acceptance-листу FRD: спавн-кит выжившего, 2/6/10 маркер->ящик->кит, KS3 джаг с LMG+радаром, зомби рандомный пустой пистолет + нож, конверсия с маркером без крэша, gsc_hook.log без «exceeded maximum number of» и симптомов 0x4DECA6
- [ ] Server.cfg: убрать мёртвые dvar-строки (scr_infect_custom_initial/survivorhp/zombiespeed/drafttime/zombiegun/zombieattach/roguegun/rogueammo и extras-эру extras/ladder "1,5,9,18,30"/anticamp/welcome) — гигиена конфига; код незнакомые dvar'ы игнорирует, но старое значение ladder протекло бы в новую лестницу
- [ ] Bot crate delivery live: бот с готовым стриком получает ящик у ног и ЗАХВАТЫВАЕТ её use-hold; если захват не срабатывает — ящик уходит по 60 s timeout без крэша (Decisions §2 / Verification Notes §6)
- [ ] Marker-holder foreign crate: держатель не-брошенного маркера пытается захватить чужой ящик — захват блокирован (validateopenconditions), без крэша, кит не выдан (Verification Notes §7)

## Ordering Constraints

- Phase 1 → Phase 2 → Phase 3 строго (один файл, каждый этап компилируем).
- Phase 4 зависит только от Phase 1 (сборка без extras требует переписанного infect_custom — иначе Line :32 в compile_all.sh ещё жива), может выполняться параллельно с Phases 2-3 концептуально, но в sequential-режиме идёт последней.
- Phase 4 завершается `bash tools/compile_all.sh --dist` — он перезаписывает dist-копии infect_custom.gsc финальным исходником (после Phase 3).

## Verification Notes

- **Крэш-дисциплина (0x4DECA6-класс)**: ничего с сущностями в «connected»-notify; никакой entity-работы в окне подключения; награды/киты ≥0.3 s после килла/захвата (`wait 0.3` + re-check `isreallyalive` + team); никаких конкатенированных `setarchive`/`iprintln` В notify-кадрах (вне — можно, прецедент `infc_empty_zombie_clip`). Проверка: сессия с конверсиями держит маркер-оружие в инвентаре — в `gsc_hook.log` нет «exceeded maximum number of» и симптомов 0x4DECA6.
- **Никаких сток-слотов киллстриков**: grep `loadoutKillstreak[123]` выдаёт только `"none"`; grep `pers\["killstreaks"\]|killstreaksState|givekillstreak` — 0 вхождений в infect_custom.gsc; `clearkillstreaks` — 0 вхождений в коде (упоминания в комментариях-уроках о крэше санкционированы).
- **Валидация лодаут-полей**: gamemode-путь пропускает `isvalid*` (`_class.gsc:705`) — все значения пулов взяты из сток-валидаторов (research §4).
- **Бюджет переменных**: infect_custom остаётся full-size скриптом; при «exceeded maximum number of» в gsc_hook.log — sanctioned fallback variant B (шапка файла).
- **Крейт-коллизия**: `level.airdropcratecollision` определён не на всех картах — guard с console-log, без крэша.
- **Боты и ящики**: БОТЫ не могут бросить маркер (dll-урок `693c3b1`) — получают ящик сразу; захват ящика ботом (use-hold) не верифицирован GSC-прецедентом — живая проверка обязательна, при провале ящик уходит по timeout (деградация, не крэш).
- **Маркер-держатель и чужой ящик**: `validateopenconditions` блокирует захват держателю киллстрик-оружия — последовательный флоу «бросил свой → захватил» совместим; кейс известен.
- **Пул зомби-пистолетов** не должен ломать ИИ-инвариант: клип+сток = 0 на любом из 4 пистолетов (`can_fire()==false` → нож-мейли, `bots_aim.gsc:850-859`). Стрельбу ботов-зомби фактически гасит безусловный axis-гейт `bots_aim_can_fire` (боты — основная масса); GSC-обнуление — best-effort и единственная защита для ЛЮДСКИХ зомби (обнуление теперь тредится и из `infc_onspawnplayer` — choke-point покрывает engine-respawn убитого конверта).
- **Deploy**: при деплое вручную снести `C:/Games/Call of Duty - Modern Warfare 3/custom_scripts/maps/mp/infect_extras.gsc` (+ `.code`/`.hash` кэш — stale-блоб удалённого скрипта исторически продолжал жить, commit `bb963e9`).

## Performance Considerations

- Начисление — на килл-событии (хук в `onplayerkilled`), не поллингом; единственный цикл — origin-стабильность ящика (≤30 s, форма extras).
- Ленивая инициализация пулов (`getweaponslistall`-сканы только на конверсии/резете).
- Никаких новых level-потоков: слой полностью событийный; единственные wait-циклы — origin-стабильность ящика (≤30 s, форма extras) и таймаут ящика 60 s.
- Логирование `setarchive("printconsole")` — синхронный WriteFile на игровом треде (урок `a07792b`): только старт слоя и спавн ящиков, без спама.

## Migration Notes

- Не применимо к персистентным данным (офлайн-сервер, состояние в раунде).
- Роллбэк-стратегия: `git checkout -- examples/infect/infect_custom.gsc` + восстановление extras из FRD-документации (untracked!) возвращает прежнее поведение.
- После Phase 4 `compile_all.sh --dist` перезаписывает `dist/custom_scripts/maps/mp/infect_custom.gsc` финальным исходником; стейл-копия `dist/release-bots/...` остаётся вне scope.

## Pattern References

- `examples/infect/infect_custom.gsc:317-347` (infc_loadout_survivor) — пер-плеерный клон гейммод-лодаута в скрипте-гейммоде (контейнер в своём variable tree — часть 0x4DECA6/0x40007 уроков).
- `examples/infect/infect_extras.gsc:120-135` (infx_clone_loadout) + `:137-143` (infx_apply_kit) — клон + `_class::giveloadout`.
- `examples/infect/infect_extras.gsc:373-445` (infx_spawn_crate + infx_crate_waitcapture + timeout) — ящик и capture.
- `iw5-scripts/maps/mp/killstreaks/_killstreaks.gsc:1174-1181` — выдача маркера в слот 4.
- `iw5-scripts/maps/mp/killstreaks/_airdrop.gsc:559-580` — watcher `grenade_fire` маркера; `:2041-2046` — детонация на stuck.
- `iw5-scripts/maps/mp/killstreaks/_juggernaut.gsc:74-79` — recon-радар; `:117-146` — juggremover.
- `iw5-scripts/maps/mp/gametypes/infect.gsc:202-208` — `lost_juggernaut` при конверсии (сток-прецедент).

## Developer Context

**Режим прогона: HEADLESS** («headless mode work!» во входе скилла) — интерактивные чекпоинты Step 4 / 6.3 / Step 9 заменены autonomous-решениями с полной фиксацией здесь. FRD зафиксировал: «Нет отложенных вопросов — все ветки интервью закрыты решениями»; единственный Open Question FRD (имя маркера) разрешён research.

- Step 4 (headless): все решения унаследованы из FRD Decisions (9 закрытых интервью-веток) — не переспрашивались. Два directional-пункта решены автономно: (1) бот-фолбэк «ящик сразу» (обоснование в Decisions; evidence `693c3b1`, v0.5.0); (2) сохранение crash-инфраструктуры при откате (FRD Non-Goals перечисляет только геймплейные слои). Оба помечены в Decisions как headless decisions — разработчик может переиграть через /skill:revise.
- Step 6.3 (headless): каждый слайс верифицирован slice-verifier'ом; аппрув = autonomous-принятие по отсутствию блокирующих VIOLATION (вербатим-находки surface-ятся ниже в Phase-презентациях этого плана при наличии).
- Step 9 (headless): находки Step 8 триажируются автоматически с указанием резолюции в таблице Plan Review; помечено для финального ревью разработчиком.

## Plan History

- Phase 1: Stock rollback + zombie pistol + survivor spawn kit — approved as generated (slice-verifier v3: Decisions OK / Cross-slice OK / Research WARNING resolved амендментом Verification Notes; 3 blocker-находки v2 исправлены до лока)
- Phase 2: Killstreak runtime layer (marker, crate, kits) — approved after revision (slice-verifier v4: Decisions OK / Cross-slice OK / Research WARNING закрыт прекешем в Phase 3; 4 итерации: qualified isreallyalive, string cratetype, deferred refresh + self-heal, thrown-флаг, sync kit calls, удалён self-notify в marker_watch)
- Phase 3: Integration wiring — approved as generated (slice-verifier v1: Decisions OK / Cross-slice OK / Research WARNING — prose плана приведена к событийному слою, старт-хук убран из Overview и Performance Considerations)
- Phase 4: Extras demolition + build — approved as generated (slice-verifier v1: якоря compile_all.sh 27/32/54/55 подтверждены по живому файлу; поверхность сноса полна; каскад — комментарий DIFF 1 в Phase 3 почищен от литерала infect_extras.gsc)
- Step 8 review: 7 находок (0 blockers / 5 concerns / 2 suggestions) — все applied (headless triage): onspawnplayer-chokepoint обнуления, bots-гейт в комментариях, owner-guard спавна ящика, 2-arg giveperk, 2 Manual-буллета (бот-захват, чужой ящик)

## Plan Review (Step 8)

_Independent post-finalization review by artifact-code-reviewer and artifact-coverage-reviewer subagents. Triage: HEADLESS — все 7 находок применены (см. resolution), разработчик может переиграть через /skill:revise._

| source | plan-loc | codebase-loc | severity | dimension | finding | recommendation | resolution |
| --- | --- | --- | --- | --- | --- | --- | --- |
| code | Phase 1 §1 (infc_empty_zombie_clip topology) | iw5-scripts/.../_playerlogic.gsc:142 | concern | code-quality | kill-конверсия(respawn через engine) не имела треда обнуления — зомби с заряженным пистолетом | обнуление тредится из `infc_onspawnplayer` для axis-спавнов (choke-point) | applied: Phase 1 fence — axis-ветка onspawnplayer тредит `infc_empty_zombie_clip` (+Verification Note §8 дополнен) |
| code | Phase 1 §1 (comment infc_loadout_zombie) | examples/bots/bots_aim.gsc:1454 | concern | code-quality | melee-инвариант держится на безусловном axis-гейте bots_aim, а не на GSC-обнулении | зафиксировать в комментарии и Verification Notes | applied: комментарий `infc_loadout_zombie` + Verification Note §8 дополнены |
| code | Phase 2 §2 (infc_ks_spawn_crate) | iw5-scripts/.../_airdrop.gsc:936 | concern | code-quality | разыменование owner без guard (disconnect во время полёта маркера/падения ящика) | early `!isdefined(var_1) \|\| !isplayer(var_1)` return | applied: guard добавлен после collision-guard |
| code | Phase 2 §2 (infc_ks_jugg_loadout) | iw5-scripts/.../_utility.gsc:1816 | suggestion | codebase-fit | `giveperk` 1-arg — сток везде 2-arg | `giveperk( "specialty_portable_radar", 0 )` | applied |
| coverage | ## Verification Notes §6 | <n/a> | concern | verification-coverage | живая проверка захвата ящика ботом отсутствовала в Manual Verification | добавить bullet в Phase 4 Manual | applied: Phase 4 Manual — «Bot crate delivery live» |
| coverage | ## Decisions §2 | <n/a> | concern | verification-coverage | Decisions обещали Manual-пункт про ботов — его не существовало | тот же bullet | applied: тот же bullet в Phase 4 Manual |
| coverage | ## Verification Notes §7 | <n/a> | suggestion | verification-coverage | кейс «держатель маркера против чужого ящика» не покрыт критерием | добавить bullet в Phase 4 Manual | applied: Phase 4 Manual — «Marker-holder foreign crate» |

Tally: 0 blockers, 5 concerns, 2 suggestions — 7 applied, 0 deferred, 0 dismissed.

## References

- `.rpiv/artifacts/discover/2026-12-23_21-37-28_infect-custom-rework.md` (FRD — источник требований и решений)
- `C:/Users/evgen/TeknoGSC-ref/examples/infect/infect_custom.gsc` (текущий, 1094 стр., читан полностью)
- `C:/Users/evgen/TeknoGSC-ref/examples/infect/infect_extras.gsc` (сносимый, 638 стр., читан полностью)
- `C:/Users/evgen/TeknoGSC-ref/examples/infect/infect.gsc` (bridge — не меняется)
- `C:/Users/evgen/iw5-scripts/maps/mp/gametypes/infect.gsc` (сток-референс для 1:1 тел)
- `C:/Users/evgen/iw5-scripts/maps/mp/killstreaks/_airdrop.gsc`, `_juggernaut.gsc`, `_killstreaks.gsc`
- `C:/Users/evgen/iw5-scripts/maps/mp/gametypes/_class.gsc` (gameloadout/валидаторы/buildweaponname)
- `tools/compile_all.sh`, `tools/bots_smoke.ps1` (пайплайн examples→dist→игра)
