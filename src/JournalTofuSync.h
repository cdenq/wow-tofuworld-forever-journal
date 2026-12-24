/*
 * mod-forever-journal, Tofu Worldview fork: Sync, which copies what the account has to one character's own game data (claude/cj/core.md, Sync).
 *
 * Built: achievements, with the titles and reward mail they bring. Which ones: every achievement another character of the account earned that this character is able to earn (its faction's or neutral, its class and race, up to its progression stage), but never a Realm First, an honor rank (those follow the rank, Journal::PvpRank), or a challenge run (60000 and up). A PvP one both factions can earn comes only from a character of the same faction, because the Journal counts it once for each. The other faction's version of one is never turned into this faction's own.
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_SYNC_H
#define MOD_JOURNAL_TOFU_SYNC_H

#include "Define.h"
#include <unordered_set>

class Player;
struct AchievementEntry;

namespace Journal::Sync
{
    // Gives a character an achievement the account already has: the core's own grant (title, reward mail, and the achievements made of it), without the chat lines to the guild and to everyone near, and recorded as a copy (Account::KIND_SYNCED_ACHIEVEMENT), so the character that earned it stays first; an achievement made of copies that completes with it is recorded the same way, and a Realm First never does. The player's own client still learns of it, so its pop-ups are the addon's to mute. False when the core refuses (GM mode, a bot) or the character has it.
    bool Grant(Player* player, AchievementEntry const* ach);

    // The achievements Sync copied to a character, read from the database at once: for a rare question only (mod-realm-first-titles' login recheck, which must not take a copied raid kill for the character's own).
    std::unordered_set<uint32> Copies(Player* player);
}

#endif
