/*
 * mod-forever-journal, Tofu Worldview fork: counts and grants the profession achievements (the table and its rules: JournalTofuGoalsProfessions.h).
 *
 * Recipes: what the account's characters know is read (Journal::Account::Load, KIND_SPELL) after one of its players logs in and after one learns a recipe, never kept: a recipe counts while someone knows it. The character that completes a set gets it. What an altbot learns counts at the player's next read, because Account::Load answers no bot. An achievement some character of the account has is not granted to another one here, since Sync copies it; earned ones stay whatever is unlearned later (Chris, 2026-12-26).
 *
 * Work: the core's hooks for a craft (Player::UpdateCraftSkill, once per finished craft, gray and capped ones too), for a herb, vein, corpse, or lock (Player::UpdateGatherSkill, which mod-auto-gather calls as well), and for a milling's or prospecting's loot. Altbots count for their own character.
 *
 * Guard: random and addclass bots progress in none of them (Journal::Account::Tracked).
 *
 * Threads: the hooks run on map threads, the read's callback on the player's session. The goals are written once at startup; sReading has a mutex, never held while something is granted.
 *
 * Released under the MIT License.
 */

#include "JournalTofuGoalsProfessions.h"

#include "AchievementMgr.h"
#include "AchievementScript.h"
#include "DBCStores.h"
#include "ItemTemplate.h"
#include "Journal.h"
#include "JournalAccount.h"
#include "JournalSources.h"
#include "JournalTofuGoals.h"
#include "Log.h"
#include "LootMgr.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "PlayerScript.h"
#include "SharedDefines.h"
#include "SpellInfo.h"
#include "SpellMgr.h"
#include "WorldScript.h"
#include "WorldSession.h"
#include <algorithm>
#include <array>
#include <mutex>
#include <string>
#include <string_view>
#include <unordered_set>
#include <vector>

namespace
{
    using namespace Journal;
    using namespace Journal::ProfessionGoals;

    constexpr Milliseconds LOGIN_DELAY = 5s;        // after the login checks of JournalTofuGoals.cpp and mod-tofu-skill-unlearn's Lockpicking value
    constexpr Milliseconds LEARN_DELAY = 2s;        // one read for everything a trainer's visit or a new skill teaches
    constexpr uint32 DISENCHANTED_CRITERION = 4991; // the statistic Items disenchanted

    struct Asked
    {
        std::vector<uint32> spells;
        uint32 need = 0;
        uint8 era = 0;
    };

    // Written once at startup, read by any thread after it.
    std::array<Asked, GOAL_COUNT> sAsked;
    std::vector<uint32> sSpells;                    // every recipe some goal asks for
    bool sBuilt = false;

    std::mutex sReadingLock;
    std::unordered_set<uint32> sReading;            // characters whose read is on its way

    bool Counts(Player* player)
    {
        return player && player->GetSession() && GetConfig().enabled && Account::Tracked(player);
    }

    // The recipes a goal asks for, in no order.
    std::vector<uint32> Spells(Goal const& goal)
    {
        switch (goal.what)
        {
            case STEP:
            case EVERY:
                return Recipes::Countable(goal.skill);
            case NEUTRAL:
                return Recipes::Countable(goal.skill, Recipes::Part::NEUTRAL);
            case ONE_SIDE:
                return Recipes::Countable(goal.skill, Recipes::Part::FACTION);
            case SET:
                for (RecipeSet const& set : RECIPE_SETS)
                    if (set.skill == goal.skill)
                        return { std::begin(set.spells), std::end(set.spells) };
                return {};
            case BOOK:
            {
                std::vector<uint32> out;
                for (Recipes::Recipe const& r : Recipes::Of(goal.skill))
                    if (r.missing == Recipes::Missing::NOT && r.discovery && r.discoveredBy == BOOK_OF_GLYPH_MASTERY)
                        out.push_back(r.spell);
                return out;
            }
            default:
                return {};
        }
    }

    // Every goal of an account's recipes that is complete now, and that none of its characters has.
    void GrantRecipes(Player* player, Account::Snapshot const& snap)
    {
        // In GM mode the core gives no achievement, and says so in chat for each; the next read counts it.
        if (player->IsGameMaster())
            return;
        for (uint32 i = 0; i < GOAL_COUNT; ++i)
        {
            Asked const& asked = sAsked[i];
            uint32 const id = FIRST + i;
            if (!asked.need || player->HasAchieved(id) || snap.Has(Account::KIND_ACHIEVEMENT, id, Account::View::ACCOUNT))
                continue;
            std::size_t const known = std::count_if(asked.spells.begin(), asked.spells.end(), [&](uint32 spell) { return snap.Has(Account::KIND_SPELL, spell, Account::View::ACCOUNT); });
            if (known >= asked.need)
                Goals::RaiseTo(player, CriterionOf(id), 1);
        }
    }

    // Reads the account's recipes once the delay is over; asked again before that, it is the same read.
    void ReadSoon(Player* player, Milliseconds delay)
    {
        if (!sBuilt || IsBot(player))
            return;
        uint32 const guid = player->GetGUID().GetCounter();
        {
            std::lock_guard<std::mutex> guard(sReadingLock);
            if (!sReading.insert(guid).second)
                return;
        }
        player->m_Events.AddEventAtOffset([player, guid]
        {
            {
                std::lock_guard<std::mutex> guard(sReadingLock);
                sReading.erase(guid);
            }
            std::vector<uint32> goals;
            for (uint32 i = 0; i < GOAL_COUNT; ++i)
                if (IsRecipes(GOALS[i].what))
                    goals.push_back(FIRST + i);
            Account::Load(player, { { Account::KIND_SPELL, sSpells }, { Account::KIND_ACHIEVEMENT, goals } }, [](Player* viewer, Account::Snapshot const& snap)
            {
                if (viewer)
                    GrantRecipes(viewer, snap);
            });
        }, delay);
    }

    // One more of something for a character. skill 0: whatever the profession.
    void Add(Player* player, What what, uint32 skill, uint32 amount = 1)
    {
        for (uint32 i = 0; i < GOAL_COUNT; ++i)
            if (GOALS[i].what == what && GOALS[i].skill == skill && !player->HasAchieved(FIRST + i))
                player->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE, Goals::MadeUpAsset(CriterionOf(FIRST + i)), amount);
    }

    // Brings every step of a number up to it.
    void RaiseAll(Player* player, What what, uint32 skill, uint32 to)
    {
        for (uint32 i = 0; i < GOAL_COUNT; ++i)
            if (GOALS[i].what == what && GOALS[i].skill == skill)
                Goals::RaiseTo(player, CriterionOf(FIRST + i), to);
    }

    void RaiseDisenchanted(Player* player)
    {
        AchievementCriteriaEntry const* c = sAchievementCriteriaStore.LookupEntry(DISENCHANTED_CRITERION);
        AchievementMgr* mgr = player->GetAchievementMgr();
        if (CriteriaProgress const* progress = c && mgr ? mgr->GetCriteriaProgress(c) : nullptr)
            RaiseAll(player, DISENCHANT, ENCHANTING, progress->counter);
    }

    void Crafted(Player* player, uint32 skill, uint32 spell)
    {
        Add(player, CRAFT, skill);
        Recipes::Recipe const* r = Recipes::Find(spell);
        if (!r)
            return;
        if (skill == ENCHANTING)
        {
            SpellInfo const* info = sSpellMgr->GetSpellInfo(spell);
            if (info && info->HasEffect(SPELL_EFFECT_ENCHANT_ITEM))
                Add(player, ENCHANT, skill);
            return;
        }
        ItemTemplate const* item = r->item ? sObjectMgr->GetItemTemplate(r->item) : nullptr;
        if (!item)
            return;
        switch (skill)
        {
            case ALCHEMY:
            {
                SpellInfo const* info = sSpellMgr->GetSpellInfo(spell);
                Add(player, info && std::string_view(DbcString(info->SpellName)).rfind("Transmute", 0) == 0 ? TRANSMUTE : BREW, skill);
                break;
            }
            case ENGINEERING:
                Add(player, item->Class == ITEM_CLASS_TRADE_GOODS && item->SubClass == ITEM_SUBCLASS_EXPLOSIVES ? EXPLOSIVE : DEVICE, skill);
                break;
            default:
                if (item->Class == ITEM_CLASS_ARMOR)
                    Add(player, ARMOR, skill);
                else if (item->Class == ITEM_CLASS_WEAPON)
                    Add(player, WEAPON, skill);
                else if (item->Class == ITEM_CLASS_GLYPH)
                    Add(player, GLYPH, skill);
                else if (item->Class == ITEM_CLASS_GEM)
                    Add(player, GEM, skill);
                else if (item->Class == ITEM_CLASS_CONTAINER)
                    Add(player, BAG, skill);
                else if (item->Class == ITEM_CLASS_TRADE_GOODS && item->SubClass == ITEM_SUBCLASS_CLOTH)
                    Add(player, BOLT, skill);
                else if (item->Class == ITEM_CLASS_CONSUMABLE && item->SubClass == ITEM_SUBCLASS_ITEM_ENHANCEMENT)
                    Add(player, KIT, skill);
                break;
        }
    }

    // After JournalTofuProfessions.cpp's startup, which lists the recipes.
    void Build()
    {
        std::string wrong, odd;
        std::unordered_set<uint32> all;
        std::size_t recipes = 0;
        for (uint32 i = 0; i < GOAL_COUNT; ++i)
        {
            Goal const& goal = GOALS[i];
            uint32 const id = FIRST + i, criterion = CriterionOf(id);
            if (!sAchievementStore.LookupEntry(id))
                wrong += (wrong.empty() ? "" : ", ") + std::to_string(id);
            else if (!IsStock(goal.what))
            {
                AchievementCriteriaEntry const* c = sAchievementCriteriaStore.LookupEntry(criterion);
                if (!c || c->referredAchievement != id || c->requiredType != ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE || c->kill_creature.creatureID != Goals::MadeUpAsset(criterion) || !sAchievementMgr->GetCriteriaDataSet(c))
                    wrong += (wrong.empty() ? "" : ", ") + std::to_string(id);
            }
            if (!IsRecipes(goal.what))
                continue;
            Asked& asked = sAsked[i];
            asked.spells = Spells(goal);
            asked.need = goal.what == SET ? uint32(asked.spells.size()) : goal.count ? goal.count : uint32(asked.spells.size());
            // Nobody could finish it: more than there are, or one that can't be learned any more.
            bool ok = asked.need && asked.need <= asked.spells.size();
            std::vector<uint8> eras;
            for (uint32 spell : asked.spells)
            {
                Recipes::Recipe const* r = Recipes::Find(spell);
                ok = ok && r && r->missing == Recipes::Missing::NOT;
                eras.push_back(r ? r->era : 0);
                all.insert(spell);
            }
            if (!ok)
            {
                odd += (odd.empty() ? "" : ", ") + std::to_string(id);
                asked.need = 0;
                continue;
            }
            std::sort(eras.begin(), eras.end());
            asked.era = eras[asked.need - 1];
            ++recipes;
        }
        sSpells.assign(all.begin(), all.end());
        sBuilt = recipes != 0;
        if (!wrong.empty())
            LOG_ERROR("module", "mod-forever-journal: profession achievements missing or not the ones expected: {}. Those can't be earned until the achievement tables have them (the internal repo's SQL) and the server restarts.", wrong);
        if (!odd.empty())
            LOG_ERROR("module", "mod-forever-journal: profession achievements that ask for more recipes than there are, or for one nobody can learn: {} (JournalTofuGoalsProfessions.h)", odd);
        LOG_INFO("module", "mod-forever-journal: {} profession achievements, {} of them count {} recipes over the account", GOAL_COUNT, recipes, sSpells.size());
    }

    class JournalTofuGoalsProfessionsGuard : public AchievementScript
    {
    public:
        JournalTofuGoalsProfessionsGuard() : AchievementScript("JournalTofuGoalsProfessionsGuard", { ACHIEVEMENTHOOK_CAN_CHECK_CRITERIA }) { }

        // Map threads, for every criterion the core looks at: the ID first.
        bool CanCheckCriteria(AchievementMgr* mgr, AchievementCriteriaEntry const* criteria) override
        {
            return !Is(criteria->referredAchievement) || (mgr->GetPlayer() && Account::Tracked(mgr->GetPlayer()));
        }
    };

    class JournalTofuGoalsProfessionsPlayer : public PlayerScript
    {
    public:
        JournalTofuGoalsProfessionsPlayer() : PlayerScript("JournalTofuGoalsProfessionsPlayer", { PLAYERHOOK_ON_LOGIN, PLAYERHOOK_ON_LEARN_SPELL, PLAYERHOOK_ON_UPDATE_CRAFTING_SKILL, PLAYERHOOK_ON_UPDATE_GATHERING_SKILL, PLAYERHOOK_ON_BEFORE_SEND_LOOT, PLAYERHOOK_ON_CRITERIA_PROGRESS, PLAYERHOOK_ON_UPDATE_SKILL }) { }

        void OnPlayerLogin(Player* player) override
        {
            if (!Counts(player))
                return;
            {
                // A read that never came because the character left first.
                std::lock_guard<std::mutex> guard(sReadingLock);
                sReading.erase(player->GetGUID().GetCounter());
            }
            player->m_Events.AddEventAtOffset([player]
            {
                RaiseDisenchanted(player);
                if (uint32 const value = player->GetPureSkillValue(LOCKPICKING))
                    RaiseAll(player, SKILL, LOCKPICKING, value);
            }, LOGIN_DELAY);
            ReadSoon(player, LOGIN_DELAY);
        }

        void OnPlayerLearnSpell(Player* player, uint32 spell) override
        {
            if (sBuilt && player->IsInWorld() && Recipes::Find(spell) && Counts(player))
                ReadSoon(player, LEARN_DELAY);
        }

        void OnPlayerUpdateCraftingSkill(Player* player, SkillLineAbilityEntry const* ability, uint32 /*level*/, uint32& /*gain*/) override
        {
            if (ability && Counts(player))
                Crafted(player, ability->SkillLine, ability->Spell);
        }

        void OnPlayerUpdateGatheringSkill(Player* player, uint32 skill, uint32 /*current*/, uint32 /*gray*/, uint32 /*green*/, uint32 /*yellow*/, uint32& /*gain*/) override
        {
            if (Counts(player))
                Add(player, GATHER, skill);
        }

        // Closing the window always takes the herbs or the ore, so one window is one time.
        void OnPlayerBeforeSendLoot(Player* player, ObjectGuid /*guid*/, ::Loot* loot) override
        {
            if (!loot || (loot->loot_type != LOOT_MILLING && loot->loot_type != LOOT_PROSPECTING) || !Counts(player))
                return;
            if (loot->loot_type == LOOT_MILLING)
                Add(player, MILL, INSCRIPTION);
            else
                Add(player, PROSPECT, JEWELCRAFTING);
        }

        // Moves for a cast and for a group roll won by disenchanting.
        void OnPlayerCriteriaProgress(Player* player, AchievementCriteriaEntry const* criteria) override
        {
            if (criteria->ID == DISENCHANTED_CRITERION && Counts(player))
                RaiseDisenchanted(player);
        }

        void OnPlayerUpdateSkill(Player* player, uint32 skill, uint32 /*value*/, uint32 /*max*/, uint32 /*step*/, uint32 newValue) override
        {
            if (skill == LOCKPICKING && player->IsInWorld() && Counts(player))
                RaiseAll(player, SKILL, LOCKPICKING, newValue);
        }
    };

    class JournalTofuGoalsProfessionsWorld : public WorldScript
    {
    public:
        JournalTofuGoalsProfessionsWorld() : WorldScript("JournalTofuGoalsProfessionsWorld", { WORLDHOOK_ON_STARTUP }) { }

        void OnStartup() override
        {
            if (GetConfig().enabled)
                Build();
        }
    };
}

namespace Journal::ProfessionGoals
{
    std::vector<uint32> const& RecipesOf(uint32 achievement)
    {
        static std::vector<uint32> const none;
        return IsShared(achievement) ? sAsked[achievement - FIRST].spells : none;
    }

    uint32 NeedOf(uint32 achievement)
    {
        return IsShared(achievement) ? sAsked[achievement - FIRST].need : 0;
    }

    uint8 EraOf(uint32 achievement)
    {
        if (!Is(achievement) || !Era::On())
            return 0;
        Goal const& goal = Of(achievement);
        if (goal.what == FLYING)
            return Era::WOTLK;
        if (goal.what == SKILL)
            return Era::Skill(goal.count);
        if (!IsRecipes(goal.what))
            return 0;
        // The source lookup asks while the recipes are not listed yet, for the mounts and pets these pay: every profession's list ends in Northrend, and most sets in Outland.
        if (!sBuilt)
            return goal.what == EVERY || goal.what == NEUTRAL || goal.what == BOOK ? Era::WOTLK : goal.what == SET ? Era::TBC : 0;
        return sAsked[achievement - FIRST].era;
    }

    void OnProfessionUnlearned(Player* player, uint32 /*skill*/)
    {
        if (Counts(player))
            Add(player, UNLEARN, 0);
    }
}

void AddJournalTofuGoalsProfessions()
{
    new JournalTofuGoalsProfessionsGuard();
    new JournalTofuGoalsProfessionsPlayer();
    new JournalTofuGoalsProfessionsWorld();
}
