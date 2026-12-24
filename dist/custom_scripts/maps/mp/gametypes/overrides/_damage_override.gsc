// STOCK OVERRIDE TEMPLATE (hang7 evening #4)
// The VM freeze spins in a STOCK script's bytecode (codecur 0x22D44FD2-51F1, scriptId=0xC),
// reachable only with bot clients + prematch. Per the user's plan: override the offending stock
// script with THIS minimal content - every function the game expects from it becomes a thin
// delegation to a replacement script (maps/mp/gametypes/_damage_new.gsc), so the dangerous
// stock bytecode never executes.
// ENABLE: copy this file to custom_scripts/maps/mp/gametypes/_damage.gsc (the loader's fetch
// hook compiles and serves it INSTEAD of the FF original). DISABLE: delete that file.
// Before enabling, verify the spin-site owner: scriptId 0xC -> which script owns code
// 0x22D44FD2 (procedure in .rpiv/artifacts/handoff-iw5bw-port.md, evening #4).

// delegation target
#include maps\mp\gametypes\_damage_new;

autoExec() {}
init() {}

CodeCallback_PlayerDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	return maps\mp\gametypes\_damage_new::CodeCallback_PlayerDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

CodeCallback_PlayerKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	return maps\mp\gametypes\_damage_new::CodeCallback_PlayerKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration );
}
