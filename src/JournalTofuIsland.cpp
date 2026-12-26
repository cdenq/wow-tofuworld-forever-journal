/*
 * mod-forever-journal, Tofu Worldview fork: the counters of the achievements 60399 to 60480 and 60492 to 60502 (IDs: JournalTofuIsland.h). Who may progress and how a made-up criterion is raised is JournalTofuGoals.cpp's.
 *
 * Reported: what another module sees happen (the On... functions). A report that comes before the character's client is ready, such as a bond that ended while it was offline, waits in its session until READY_DELAY after the login, and one from the logout itself waits for the next login.
 *
 * Looked at every CHECK_MS on the world thread, after the maps have updated, for ready characters: Portable Dimensions, the face value of the bonds and of the doubloons held, licenses held, gold paid back to Blackwater Lending, food and drink, the Hearthstone's place, weeks paid to Gizzlo, an open loan, and specializations. So what a character already has counts at its next login.
 *
 * Gold lost to Asmongold is the sum of every bet lost, never reduced by a win. It is kept in the record table (KIND_GOLD_LOST, in silver) and in memory while online. Gold paid back to Blackwater Lending is kept the same way (KIND_LOAN_REPAID, in copper, because income pays a loan a few copper at a time). A payment only adds to it: the achievements follow in the next look, never inside Player::ModifyMoney.
 *
 * A character with a later step of the doubloon or loan series gets the earlier ones at login: the steps asked for something else until 2026-12-26 (buying one coin, paying back one loan of a size).
 *
 * Streaks live in the session only: a loss, a tie at Rock-Paper-Scissors, or a logout ends them.
 *
 * Released under the MIT License.
 */

#include "JournalTofuIsland.h"

#include "AchievementMgr.h"
#include "AllCreatureScript.h"
#include "Bag.h"
#include "Creature.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "Item.h"
#include "Journal.h"
#include "JournalAccount.h"
#include "JournalTofuGoals.h"
#include "Log.h"
#include "ObjectAccessor.h"
#include "Player.h"
#include "PlayerScript.h"
#include "WorldScript.h"
#include <algorithm>
#include <iterator>
#include <mutex>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

#if __has_include("tofu_exchange_membership.h") && __has_include("tofu_exchange_loan.h")
#include "tofu_exchange_loan.h"
#include "tofu_exchange_membership.h"
#define TOFU_ISLAND_HAS_EXCHANGE
#endif
#if __has_include("TofuRacials.h")
#include "TofuRacials.h"
#define TOFU_ISLAND_HAS_RACIALS
#endif

namespace
{
    using namespace Journal;
    using namespace Journal::Island;

    constexpr Milliseconds READY_DELAY = 4s;    // after JournalTofuGoals.cpp's login check
    constexpr uint32 CHECK_MS = 2000;

    constexpr uint32 PORTABLE_DIMENSION = 900010;
    constexpr uint32 HUSHJIN = 900086;
    constexpr uint32 FIRST_DOUBLOON_ITEM = 900149;  // their BuyPrice is the face value
    constexpr uint32 DOUBLOON_SIZES = 5;
    constexpr uint32 GORDOS_DAILY = 900030;     // the food and drink auras
    constexpr uint32 RAMSEES_SPECIAL = 900031;
    constexpr uint32 VENTURE_CO = 2;
    constexpr uint32 LARGEST_BOND = 5;          // 50,000 gold
    constexpr uint32 JACKPOT_BET = 10000;       // 1 gold
    constexpr uint32 SUDDEN_DEATH_BET = 1000;   // gold
    constexpr uint32 COPPER_PER_SILVER = 100;
    constexpr uint32 SILVER_PER_GOLD = 100;

    // Bonds that still run (mod-tofu-exchange: 1,000 to 25,000 gold, then 500 and 50,000 gold); their BuyPrice is the face value.
    constexpr bool IsRunningBond(uint32 item) { return (item >= 900011 && item <= 900022) || (item >= 900050 && item <= 900055); }

    // GM Island and the water around it.
    bool IsOnGmIsland(uint32 map, float x, float y) { return map == 1 && x > 16000.0f && x < 16500.0f && y > 16000.0f && y < 16500.0f; }

    struct Session
    {
        bool ready = false;
        uint32 silverLost = 0;
        uint32 copperRepaid = 0;
        uint32 rpsWins = 0;                                 // in a row
        uint32 deathrollWins = 0;
        std::vector<std::pair<uint32, uint32>> waiting;     // criterion, amount
    };

    std::mutex sLock;
    std::unordered_map<uint32, Session> sSessions;          // by character

    bool Counts(Player* player) { return player && GetConfig().enabled && Account::Tracked(player); }

    // Adds to a criterion now.
    void Advance(Player* player, uint32 criterion, uint32 amount)
    {
        AchievementCriteriaEntry const* c = sAchievementCriteriaStore.LookupEntry(criterion);
        if (c && !player->HasAchieved(c->referredAchievement))
            player->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE, Goals::MadeUpAsset(criterion), amount);
    }

    // Adds to a criterion, or keeps it for when the character is ready. Not with sLock held.
    void Report(Player* player, uint32 criterion, uint32 amount = 1)
    {
        {
            std::lock_guard<std::mutex> guard(sLock);
            Session& session = sSessions[player->GetGUID().GetCounter()];
            if (!session.ready)
            {
                session.waiting.emplace_back(criterion, amount);
                return;
            }
        }
        Advance(player, criterion, amount);
    }

    void Raise(Player* player, uint32 achievement, uint32 to)
    {
        if (!player->HasAchieved(achievement))
            Goals::RaiseTo(player, CriterionOf(achievement), to);
    }

    void RaiseSteps(Player* player, uint32 first, uint32 steps, uint32 to)
    {
        for (uint32 step = 0; step < steps; ++step)
            Raise(player, first + step, to);
    }

    template <std::size_t N>
    void RaiseSteps(Player* player, uint32 const (&steps)[N], uint64 to)
    {
        for (uint32 step : steps)
            Raise(player, step, uint32(std::min<uint64>(to, 0xFFFFFFFF)));
    }

    // Finishes every step before the last one the character has.
    template <std::size_t N>
    void FinishEarlier(Player* player, uint32 const (&steps)[N])
    {
        bool later = false;
        for (std::size_t n = N; n-- > 0;)
            if (player->HasAchieved(steps[n]))
                later = true;
            else if (later)
                Raise(player, steps[n], 0xFFFFFFFF);
    }

    // A record of the character with id 0. Waited for: altbots' sessions answer no asynchronous query.
    uint32 ReadRecord(Player* player, Account::Kind kind)
    {
        QueryResult result = CharacterDatabase.Query("SELECT `count` FROM `mod_forever_journal_tofu_account_record` WHERE `guid` = {} AND `kind` = {} AND `id` = 0", player->GetGUID().GetCounter(), uint32(kind));
        return result ? result->Fetch()[0].Get<uint32>() : 0;
    }

    void Lose(Player* player, uint32 copper)
    {
        uint32 const silver = copper / COPPER_PER_SILVER;
        if (!Account::Record(player, Account::KIND_GOLD_LOST, 0, silver))
            return;
        uint32 total = 0;
        {
            std::lock_guard<std::mutex> guard(sLock);
            auto itr = sSessions.find(player->GetGUID().GetCounter());
            if (itr == sSessions.end() || !itr->second.ready)
                return;     // the next login reads the record
            total = itr->second.silverLost += silver;
        }
        RaiseSteps(player, FIRST_GOLD_LOST, LOST_STEPS, total / SILVER_PER_GOLD);
    }

    // The wins in a row after this game.
    uint32 Streak(Player* player, uint32 Session::* wins, bool won)
    {
        std::lock_guard<std::mutex> guard(sLock);
        Session& session = sSessions[player->GetGUID().GetCounter()];
        return session.*wins = won ? session.*wins + 1 : 0;
    }

    // ---- what a character has ----

    struct Held
    {
        uint32 dimensions = 0;
        uint32 inBagSlots = 0;
        uint32 inBankSlots = 0;
        uint64 faceValue = 0;       // of bonds, in gold
        uint64 doubloons = 0;       // gold
        uint32 licenses = 0;        // bits
    };

    void Look(Item const* item, Held& held)
    {
        if (!item)
            return;
        uint32 const entry = item->GetEntry();
        if (entry == PORTABLE_DIMENSION)
            held.dimensions += item->GetCount();
        else if (IsRunningBond(entry))
            held.faceValue += uint64(item->GetTemplate()->BuyPrice / GOLD) * item->GetCount();
        else if (entry >= FIRST_DOUBLOON_ITEM && entry < FIRST_DOUBLOON_ITEM + DOUBLOON_SIZES)
            held.doubloons += uint64(item->GetTemplate()->BuyPrice / GOLD) * item->GetCount();
        else if (entry >= FIRST_LICENSE && entry < FIRST_LICENSE + LICENSE_COUNT)
            held.licenses |= 1 << (entry - FIRST_LICENSE);
    }

    Held LookThrough(Player* player)
    {
        Held held;
        for (uint8 slot = INVENTORY_SLOT_ITEM_START; slot < INVENTORY_SLOT_ITEM_END; ++slot)
            Look(player->GetItemByPos(INVENTORY_SLOT_BAG_0, slot), held);
        for (uint8 slot = BANK_SLOT_ITEM_START; slot < BANK_SLOT_ITEM_END; ++slot)
            Look(player->GetItemByPos(INVENTORY_SLOT_BAG_0, slot), held);
        auto bags = [&](uint8 first, uint8 end, uint32& worn)
        {
            for (uint8 slot = first; slot < end; ++slot)
                if (Bag* bag = player->GetBagByPos(slot))
                {
                    Look(bag, held);
                    if (bag->GetEntry() == PORTABLE_DIMENSION)
                        ++worn;
                    for (uint32 i = 0; i < bag->GetBagSize(); ++i)
                        Look(bag->GetItemByPos(uint8(i)), held);
                }
        };
        bags(INVENTORY_SLOT_BAG_START, INVENTORY_SLOT_BAG_END, held.inBagSlots);
        bags(BANK_SLOT_BAG_START, BANK_SLOT_BAG_END, held.inBankSlots);
        return held;
    }

    void Check(Player* player)
    {
        Held const held = LookThrough(player);
        Raise(player, DIMENSION_ONE, held.dimensions);
        Raise(player, DIMENSION_BAGS, held.inBagSlots);
        Raise(player, DIMENSION_ALL, held.inBagSlots + held.inBankSlots);
        RaiseSteps(player, FACE_STEPS, held.faceValue);
        RaiseSteps(player, DOUBLOON_STEPS, held.doubloons);
        for (uint32 n = 0; n < LICENSE_COUNT; ++n)
            if (held.licenses & (1 << n))
                Raise(player, FIRST_LICENSE_BOUGHT + n, 1);
        uint32 repaid = 0;
        {
            std::lock_guard<std::mutex> guard(sLock);
            if (auto itr = sSessions.find(player->GetGUID().GetCounter()); itr != sSessions.end())
                repaid = itr->second.copperRepaid;
        }
        RaiseSteps(player, LOAN_STEPS, repaid / GOLD);
        if (player->HasAura(GORDOS_DAILY) && player->HasAura(RAMSEES_SPECIAL))
            Raise(player, DINNER_AND_DRINK, 1);
        if (IsOnGmIsland(player->m_homebindMapId, player->m_homebindX, player->m_homebindY))
            Raise(player, HEARTHSTONE, 1);
        for (uint32 set = 0; set < SPECIALTY_SET_COUNT; ++set)
            if (!player->HasAchieved(FIRST_SPECIALTIES + set))
            {
                // How many are known at this moment; the bar keeps the most ever known at once.
                uint32 const* const first = SPECIALTIES + SPECIALTY_SETS[set].first;
                Raise(player, FIRST_SPECIALTIES + set, uint32(std::count_if(first, first + SPECIALTY_SETS[set].count, [player](uint32 spell) { return player->HasSpell(spell); })));
            }
#ifdef TOFU_ISLAND_HAS_EXCHANGE
        uint32 const guid = player->GetGUID().GetCounter();
        if (!player->HasAchieved(FIRST_CLUB_WEEKS + WEEK_STEPS - 1))
            RaiseSteps(player, FIRST_CLUB_WEEKS, WEEK_STEPS, TofuExchange::Club::WeeksPaid(guid, 1));
        if (!player->HasAchieved(FIRST_GHOST_WEEKS + WEEK_STEPS - 1))
            RaiseSteps(player, FIRST_GHOST_WEEKS, WEEK_STEPS, TofuExchange::Club::WeeksPaid(guid, 2));
        if (!player->HasAchieved(LOAN_TAKEN) && TofuExchange::Loan::Outstanding(guid))
            Raise(player, LOAN_TAKEN, 1);
#endif
    }

    // What waited for the client, and what a character has from before these existed.
    void MakeReady(Player* player)
    {
        std::vector<std::pair<uint32, uint32>> waiting;
        uint32 const silver = ReadRecord(player, Account::KIND_GOLD_LOST);
        uint32 const repaid = ReadRecord(player, Account::KIND_LOAN_REPAID);
        {
            std::lock_guard<std::mutex> guard(sLock);
            Session& session = sSessions[player->GetGUID().GetCounter()];
            session.ready = true;
            session.silverLost = silver;
            session.copperRepaid = repaid;
            waiting.swap(session.waiting);
        }
        for (auto const& [criterion, amount] : waiting)
            Advance(player, criterion, amount);
        RaiseSteps(player, FIRST_GOLD_LOST, LOST_STEPS, silver / SILVER_PER_GOLD);
        FinishEarlier(player, DOUBLOON_STEPS);
        FinishEarlier(player, LOAN_STEPS);
        // A license bought before each had an achievement: its criterion is full already, or License to Do Nothing, which had all three, is done.
        for (uint32 n = 0; n < LICENSE_COUNT; ++n)
        {
            AchievementCriteriaEntry const* c = sAchievementCriteriaStore.LookupEntry(FIRST_LICENSE_CRITERION + n);
            CriteriaProgress const* progress = c ? player->GetAchievementMgr()->GetCriteriaProgress(c) : nullptr;
            if (player->HasAchieved(LICENSES) || (progress && progress->counter))
                Raise(player, FIRST_LICENSE_BOUGHT + n, 1);
        }
        for (uint32 spell : SPECIALTIES)
            if (player->HasSpell(spell))
                player->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_LEARN_SPELL, spell);
#ifdef TOFU_ISLAND_HAS_RACIALS
        if (TofuRacials::CurrentRacialRace(player) != player->getRace(true))
            Raise(player, RACIAL_TRAITS, 1);
        if (TofuRacials::BaseAttributesEnabled() && TofuRacials::CurrentStatRace(player) != player->getRace(true))
            Raise(player, BASE_ATTRIBUTES, 1);
#endif
    }

    // ---- scripts ----

    class JournalTofuIslandPlayer : public PlayerScript
    {
    public:
        JournalTofuIslandPlayer() : PlayerScript("JournalTofuIslandPlayer", { PLAYERHOOK_ON_LOGIN, PLAYERHOOK_ON_LOGOUT, PLAYERHOOK_ON_AFTER_STORE_OR_EQUIP_NEW_ITEM }) { }

        void OnPlayerLogin(Player* player) override
        {
            if (!Counts(player))
                return;
            player->m_Events.AddEventAtOffset([player] { MakeReady(player); }, READY_DELAY);
        }

        // Other modules' logout scripts may report after this one: that waits for the next login.
        void OnPlayerLogout(Player* player) override
        {
            std::lock_guard<std::mutex> guard(sLock);
            auto itr = sSessions.find(player->GetGUID().GetCounter());
            if (itr == sSessions.end())
                return;
            std::vector<std::pair<uint32, uint32>> waiting = std::move(itr->second.waiting);
            itr->second = {};
            itr->second.waiting = std::move(waiting);
            if (itr->second.waiting.empty())
                sSessions.erase(itr);
        }

        // A purchase from a vendor: a license counts even when it is thrown away at once.
        void OnPlayerAfterStoreOrEquipNewItem(Player* player, uint32 /*vendorslot*/, Item* /*item*/, uint8 /*count*/, uint8 /*bag*/, uint8 /*slot*/, ItemTemplate const* proto, Creature* /*vendor*/, VendorItem const* /*vendorItem*/, bool /*store*/) override
        {
            if (!proto)
                return;
            uint32 const license = proto->ItemId - FIRST_LICENSE;   // far too large below the first
            if (license < LICENSE_COUNT && Counts(player))
                Raise(player, FIRST_LICENSE_BOUGHT + license, 1);
        }
    };

    class JournalTofuIslandCreature : public AllCreatureScript
    {
    public:
        JournalTofuIslandCreature() : AllCreatureScript("JournalTofuIslandCreature") { }

        bool CanCreatureGossipHello(Player* player, Creature* creature) override
        {
            if (creature->GetEntry() == HUSHJIN && Counts(player))
                Raise(player, ROOF_STALKER, 1);
            return false;   // his own menu follows
        }
    };

    class JournalTofuIslandWorld : public WorldScript
    {
    public:
        JournalTofuIslandWorld() : WorldScript("JournalTofuIslandWorld", { WORLDHOOK_ON_STARTUP, WORLDHOOK_ON_UPDATE }) { }

        void OnUpdate(uint32 diff) override
        {
            _elapsed += diff;
            if (_elapsed < CHECK_MS || !GetConfig().enabled)
                return;
            _elapsed = 0;
            std::vector<uint32> ready;
            {
                std::lock_guard<std::mutex> guard(sLock);
                for (auto const& [guid, session] : sSessions)
                    if (session.ready)
                        ready.push_back(guid);
            }
            for (uint32 guid : ready)
                if (Player* player = ObjectAccessor::FindPlayerByLowGUID(guid); player && player->IsInWorld() && !player->IsBeingTeleported())
                    Check(player);
        }

        void OnStartup() override
        {
            std::string wrong;
            auto need = [&wrong](uint32 criterion, uint32 achievement, uint32 type, uint32 asset)
            {
                AchievementCriteriaEntry const* c = sAchievementCriteriaStore.LookupEntry(criterion);
                if (!sAchievementStore.LookupEntry(achievement) || !c || c->referredAchievement != achievement || c->requiredType != type || c->kill_creature.creatureID != asset || (type == ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE && !sAchievementMgr->GetCriteriaDataSet(c)))
                    wrong += (wrong.empty() ? "" : ", ") + std::to_string(achievement) + " (criterion " + std::to_string(criterion) + ")";
            };
            for (uint32 id = FIRST; id <= LAST_LATER; ++id)
                if (id >= FIRST_SPECIALTY && id < FIRST_SPECIALTY + SPECIALTY_COUNT)
                    need(CriterionOf(id), id, ACHIEVEMENT_CRITERIA_TYPE_LEARN_SPELL, SPECIALTIES[id - FIRST_SPECIALTY]);
                else if (uint32 const criterion = CriterionOf(id))
                    need(criterion, id, ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE, Goals::MadeUpAsset(criterion));
            for (uint32 n = 0; n < TOME_SKILL_COUNT; ++n)
                need(FIRST_TOME_CRITERION + n, FOUR_TOMES, ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE, Goals::MadeUpAsset(FIRST_TOME_CRITERION + n));
            for (uint32 n = 0; n < LICENSE_COUNT; ++n)
                need(FIRST_LICENSE_PART_CRITERION + n, LICENSES, ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_ACHIEVEMENT, FIRST_LICENSE_BOUGHT + n);
            if (!wrong.empty())
                LOG_ERROR("module", "mod-forever-journal: achievements 60399 to 60480 and 60492 to 60502: missing or not the ones expected: {}. Those can't be earned until the achievement tables have them (the internal repo's SQL) and the server restarts.", wrong);
        }

    private:
        uint32 _elapsed = 0;
    };
}

namespace Journal::Island
{
    void OnLoanTaken(Player* player)
    {
        if (Counts(player))
            Raise(player, LOAN_TAKEN, 1);
    }

    void OnLoanPayment(Player* player, uint32 copper)
    {
        if (!Counts(player) || !Account::Record(player, Account::KIND_LOAN_REPAID, 0, copper))
            return;
        std::lock_guard<std::mutex> guard(sLock);
        auto itr = sSessions.find(player->GetGUID().GetCounter());
        if (itr != sSessions.end() && itr->second.ready)
            itr->second.copperRepaid += copper;     // else the login reads the record
    }

    void OnBondEnded(Player* player, uint32 term, uint32 amount, BondResult result)
    {
        if (term > VENTURE_CO || !Counts(player))
            return;
        Report(player, CriterionOf(FIRST_BOND_HELD + term));
        if (result == BondResult::FULL && amount == LARGEST_BOND)
            Report(player, CriterionOf(FIRST_BOND_FULL + term));
        if (result != BondResult::WORTHLESS)
            return;
        Report(player, CriterionOf(FIRST_BOND_LOST + term));
        Report(player, CriterionOf(TEN_BONDS_LOST));
        if (term == VENTURE_CO && amount == LARGEST_BOND)
            Report(player, CriterionOf(VENTURE_CAPITALIST));
    }

    void OnRockPaperScissors(Player* player, bool won)
    {
        if (!Counts(player))
            return;
        if (won)
            Raise(player, RPS_WIN, 1);
        if (Streak(player, &Session::rpsWins, won) >= STREAK)
            Raise(player, RPS_STREAK, 1);
    }

    void OnGamba(Player* player, uint32 betCopper, bool won, bool jackpot)
    {
        if (!Counts(player))
            return;
        if (jackpot && betCopper == JACKPOT_BET)
            Raise(player, GAMBA_JACKPOT, 1);
        if (!won && !jackpot)
            Lose(player, betCopper);
    }

    void OnDeathroll(Player* player, uint32 betGold, bool suddenDeath, bool won)
    {
        if (!Counts(player))
            return;
        uint32 const wins = Streak(player, &Session::deathrollWins, won);
        if (!won)
        {
            Lose(player, betGold * GOLD);
            return;
        }
        Raise(player, DEATHROLL_WIN, 1);
        if (wins >= STREAK)
            Raise(player, DEATHROLL_STREAK, 1);
        if (suddenDeath && betGold >= SUDDEN_DEATH_BET)
            Raise(player, SUDDEN_DEATH, 1);
    }

    void OnTomeUsed(Player* player, uint32 skill)
    {
        if (!Counts(player))
            return;
        Raise(player, TOME, 1);
        for (uint32 n = 0; n < TOME_SKILL_COUNT; ++n)
            if (TOME_SKILLS[n] == skill)
                Goals::RaiseTo(player, FIRST_TOME_CRITERION + n, 1);
    }

    void OnRacialSwap(Player* player, bool baseAttributes)
    {
        if (Counts(player))
            Raise(player, baseAttributes ? BASE_ATTRIBUTES : RACIAL_TRAITS, 1);
    }

    void OnIdentityChanged(Player* player, Identity what)
    {
        if (Counts(player))
            Report(player, CriterionOf(what == Identity::NAME ? NEW_NAME : what == Identity::RACE ? NEW_RACE : NEW_FACTION));
    }
}

void AddJournalTofuIsland()
{
    new JournalTofuIslandPlayer();
    new JournalTofuIslandCreature();
    new JournalTofuIslandWorld();
}
