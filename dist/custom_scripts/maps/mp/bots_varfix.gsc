// bots_varfix.gsc - the script-variable pool exhaustion fix ("exceeded maximum number
// of child0 script variables" after map rotations with bots).
//
// Provenance: iw5_bot_warfare issue #72 + commit 6a5af7d (the same MW3 bots scenario).
// Challenge processing (maps\mp\gametypes\_missions::mayProcessChallenges) runs a long
// variable-heavy check chain on every kill for every player; for bots it is pure waste
// (their challenges are never ranked anywhere) and it is what fills the 51200-entry
// script-variable pool of iw5mp_server within 1-2 rotations. replaceFunc swaps the
// stock function for ours at load time - bots skip entirely, humans keep the stock
// behaviour (which on an unranked server skips challenges as well).
//
// The bot check uses our own detector (maps\mp\bots::bots_is_bot) instead of their
// is_bot() - same semantics, no extra include.

main()
{
	replaceFunc( maps\mp\gametypes\_missions::mayProcessChallenges, ::bots_varfix_mayProcessChallenges );
}

bots_varfix_mayProcessChallenges()
{
	if ( self maps\mp\bots::bots_is_bot() )
	{
		return false;
	}

	if ( isdefined( level.rankedMatch ) )
	{
		return level.rankedMatch;
	}

	return false;
}
