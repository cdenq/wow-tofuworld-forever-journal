/*
 * mod-forever-journal, Tofu Worldview fork: where things come from, and mod-individual-progression
 * eras, for the Tofu tabs. Both are worked out by the collections (JournalCollections.cpp), so
 * a Tofu tab reuses them without editing that file.
 *
 * Sources: the collections find, at startup, every vendor, drop, chest, pocket, fishing spot,
 * container, quest, achievement, craft, trainer, coin shop, Black Market and guild vendor source
 * of their mounts, pets and toys. A tab adds the items or spells it wants looked up with a
 * provider; they are looked up the same way, in the same pass. An item: everything that gives
 * the item. A spell (a recipe, a class spell): trainers that teach it, quests that teach it, and
 * everything that gives an item that teaches it (recipes). Mount and pet spells are always
 * looked up as mounts and pets.
 *
 * Needs Journal.Collections.Enable = 1; with it off nothing is looked up and Ready() is false.
 *
 * The addon asks for an item's or spell's sources with the upstream W command, kind I or S:
 *   W:<req>:I:<item>  or  W:<req>:S:<spell>  ->  WR, WD rows, WE (rows: JournalCollections.cpp)
 * and flags one on the map with M:<req>:S:<I|S>:<id>:<source>.
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_SOURCES_H
#define MOD_JOURNAL_SOURCES_H

#include "Define.h"
#include <functional>
#include <string>
#include <vector>

class Player;

namespace Journal::Sources
{
    // What a lookup is for; the W command's kind letter in brackets.
    enum Kind : uint8
    {
        KIND_MOUNT = 0, // (M) a mount spell
        KIND_PET   = 1, // (P) a companion spell
        KIND_TOY   = 2, // (T) a toy item
        KIND_ITEM  = 3, // (I) any item a provider added
        KIND_SPELL = 4, // (S) any spell a provider added
    };

    // Adds the items and spells a tab wants sources for. Call only from an AddJournalTofu<Tab>()
    // function; the provider runs once at startup, on the world thread, after the DBC stores and
    // the world database's templates are loaded and before the loot tables are read.
    using Provider = std::function<void(std::vector<uint32>& items, std::vector<uint32>& spells)>;
    void AddProvider(Provider provider);

    // The lookup has run (at startup, with Journal.Collections.Enable = 1).
    bool Ready();

    // The thing is in the lookup: a mount, pet or toy of the collections, or an item or spell a
    // provider added (kept even when nothing gives it).
    bool Has(Kind kind, uint32 id);

    // Which kinds of source it has: the collections' SourceBits (vendor 0x1, drop 0x2, quest 0x4,
    // achievement 0x8, crafted 0x10, trainer 0x20, container 0x40, fishing 0x80, world event
    // vendor 0x100, note 0x200, coin shop 0x400, Black Market 0x800, guild vendor 0x1000).
    // 0 when it has none or isn't in the lookup.
    uint32 SourceBits(Kind kind, uint32 id);

    // The WD rows the W command sends for it, in the same order (each row's index is the one
    // M:<req>:S:<kind>:<id>:<index> flags). Empty when it isn't in the lookup.
    std::vector<std::string> Rows(Kind kind, uint32 id);

    // Where its sources are: the zone of each, or for one inside an instance its map plus INSTANCE_PLACE. Each place once, the first source's first.
    constexpr uint32 INSTANCE_PLACE = 200000;
    std::vector<uint32> Places(Kind kind, uint32 id);

    // Where each of its sources stands, for the ones on an open map; index as in Rows.
    struct SourceSpot
    {
        uint32 index = 0;
        uint32 map = 0;
        uint32 zone = 0;
        float x = 0.0f;
        float y = 0.0f;
    };
    std::vector<SourceSpot> Spots(Kind kind, uint32 id);

    // The faction whose quests alone give it: 1 Alliance, 2 Horde, 0 when both can get it.
    uint8 TeamOf(Kind kind, uint32 id);
}

namespace Journal::Era
{
    // mod-individual-progression's states (IndividualProgression.h): a character at state s has
    // everything open whose era is s or lower.
    constexpr uint8 CLASSIC = 0;
    constexpr uint8 TBC     = 8;
    constexpr uint8 SUNWELL = 12;
    constexpr uint8 WOTLK   = 13;
    constexpr uint8 MAX     = 18;

    // Era locks are in force: IndividualProgression.Enable and Journal.EraLocks are both on.
    // Every era below is 0 when they aren't.
    bool On();

    // The character's state (Journal::ProgressionState): MAX for game masters, for accounts
    // mod-individual-progression leaves alone, and when era locks are off.
    uint8 State(Player* player);

    // Something of this era is locked for the character (State(player) < era).
    bool Locked(Player* player, uint8 era);

    // The era a map opens at, by the map alone (Journal::Index::MapEra).
    uint8 Map(uint32 map);

    // The era a zone of a map opens at (Journal::Collections::ZoneEra).
    uint8 Zone(uint32 map, uint32 zone);

    // The era a profession skill level belongs to: past 375 Wrath's, past 300 Burning Crusade's.
    uint8 Skill(uint32 skillLevel);

    // The era an achievement can be earned at: the most closed of its map, the achievements it is
    // made of, and what its criteria ask for. After startup (needs the dungeon index).
    uint8 Achievement(uint32 achievementId);

    // The era the collections give a mount (its spell), a pet (its spell) or a toy (its item): the
    // most open of its sources'; 0 when the collections don't have it.
    uint8 Mount(uint32 spell);
    uint8 Pet(uint32 spell);
    uint8 Toy(uint32 item);

    // The same for anything in the source lookup, providers' items and spells included.
    uint8 Of(Sources::Kind kind, uint32 id);
}

#endif
