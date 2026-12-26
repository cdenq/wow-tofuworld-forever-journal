/*
 * mod-forever-journal, Tofu Worldview fork: Sync (JournalTofuSync.h).
 *
 * Wire (prefix SYNC, cost 2); <what> is what to sync, so far only "ach":
 *   SYNCS:<req>:<what>             the state. SYNCSR:<req>:<Auto-sync 0/1>:<missing>:<held back by the progression stage>, SYNCSE
 *   SYNCY:<req>:<what>:<now|auto>  Sync now, or the same at login (does nothing with Auto-sync off, and leaves out the achievements of each PvP sub-tab whose own Auto-sync is off). SYNCYR:<req>:<copied>:<held back>:<in GM mode 0/1>, SYNCYE
 *   SYNCU:<req>:<what>:<0|1>       turns Auto-sync off or on. SYNCUR:<req>:<Auto-sync 0/1>, SYNCUE
 *
 * The addon asks for the login run itself (addon/Journal/TofuSync.lua), because only it can mute the pop-ups while the copies arrive.
 *
 * Released under the MIT License.
 */

#include "JournalTofuSync.h"
#include "AchievementMgr.h"
#include "Chat.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "Journal.h"
#include "JournalAccount.h"
#include "JournalSources.h"
#include "JournalTofu.h"
#include "JournalTofuAchievements.h"
#include "JournalTofuGoals.h"
#include "JournalTofuPathTime.h"
#include "JournalTofuPvpProgress.h"
#include "Log.h"
#include "ObjectMgr.h"
#include "Opcodes.h"
#include "Player.h"
#include "ScriptMgr.h"
#include "WorldPacket.h"
#include "WorldSession.h"
#include <algorithm>
#include <string>
#include <unordered_set>
#include <vector>

#if __has_include("ChallengeModes.h")
#include "ChallengeModes.h"
#define TOFU_SYNC_HAS_CHALLENGES 1
#endif

namespace
{
    using namespace Journal;

    // Auto-sync, one switch per kind and character, on by default (Chris, 2026-12-21): player setting AUTO_SETTING, at the kind's index, holds 1 when the character turned it off.
    std::string const AUTO_SETTING = "mod-forever-journal-sync";
    constexpr uint32 AUTO_ACHIEVEMENTS = 1;

    constexpr uint32 CATEGORY_PVP = 95;

    // The session a grant is running for, on this thread; the packets it sends out are filtered while it is set.
    thread_local WorldSession const* sGranting = nullptr;
    thread_local uint32 sGranted = 0; // achievements it completed, the ones made of others included

    // PvP as TofuAccomplish.lua's setScopes has it: the category and everything under it, the three holiday achievements earned by fighting players, and Tilted! (Argent Tournament), a duel.
    bool IsPvp(AchievementEntry const* ach)
    {
        if (ach->ID == 252 || ach->ID == 1261 || ach->ID == 1786 || ach->ID == 2772)
            return true;
        uint32 category = ach->categoryId;
        for (uint8 depth = 0; depth < 4; ++depth)
        {
            if (category == CATEGORY_PVP)
                return true;
            AchievementCategoryEntry const* c = sAchievementCategoryStore.LookupEntry(category);
            if (!c || c->parentCategory < 0)
                return false;
            category = uint32(c->parentCategory);
        }
        return false;
    }

    // What says something about one character alone: a challenge or stage it did, or how fast it reached level 80. Grant refuses these from any caller.
    bool IsPersonal(uint32 achievement)
    {
        return Goals::IsChallenge(achievement) || PathTime::Is(achievement);
    }

    // Whether an achievement is ever copied, whoever asks.
    bool Copyable(AchievementEntry const* ach)
    {
        if (!ach || IsPersonal(ach->ID) || (ach->flags & (ACHIEVEMENT_FLAG_COUNTER | ACHIEVEMENT_FLAG_HIDDEN | ACHIEVEMENT_FLAG_REALM_FIRST_REACH | ACHIEVEMENT_FLAG_REALM_FIRST_KILL)))
            return false;
        if (AchievementCriteriaEntryList const* criteria = sAchievementMgr->GetAchievementCriteriaByAchievement(ach->refAchievement ? ach->refAchievement : ach->ID))
            for (AchievementCriteriaEntry const* c : *criteria)
                if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_OWN_RANK)
                    return false;
        return true;
    }

    // Whether the quest or item a criterion asks for is open to this character's class and race; true for every other criterion.
    bool CriterionOpen(Player* player, AchievementCriteriaEntry const* c)
    {
        uint32 classes = 0;
        uint32 races = 0;
        if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_QUEST)
        {
            if (Quest const* quest = sObjectMgr->GetQuestTemplate(c->complete_quest.questID))
            {
                classes = quest->GetRequiredClasses();
                races = quest->GetAllowableRaces();
            }
        }
        else if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_OWN_ITEM || c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_EQUIP_ITEM)
        {
            if (ItemTemplate const* item = sObjectMgr->GetItemTemplate(c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_OWN_ITEM ? c->own_item.itemID : c->equip_item.itemID))
            {
                classes = item->AllowableClass;
                races = item->AllowableRace;
            }
        }
        return (!classes || (classes & player->getClassMask())) && (!races || (races & player->getRaceMask()));
    }

    // Whether this character could earn it, its progression stage aside.
    bool CanEarn(Player* player, AchievementEntry const* ach)
    {
        // Achievement.dbc's faction: 0 Horde, 1 Alliance, -1 both (DBCStructure.h).
        if (ach->requiredFaction >= 0 && ach->requiredFaction != (player->GetTeamId(true) == TEAM_HORDE ? 0 : 1))
            return false;
        uint32 classMask = 0;
        uint32 raceMask = 0;
        Achievements::RestrictTo(ach, classMask, raceMask);
        if ((classMask && !(classMask & player->getClassMask())) || (raceMask && !(raceMask & player->getRaceMask())))
            return false;
        // A class's own quest or item (Dreadsteed of Xoroth, Warglaives of Azzinoth): enough of the criteria must be open to this character.
        AchievementCriteriaEntryList const* criteria = sAchievementMgr->GetAchievementCriteriaByAchievement(ach->refAchievement ? ach->refAchievement : ach->ID);
        if (!criteria || criteria->empty())
            return true;
        std::size_t open = 0;
        for (AchievementCriteriaEntry const* c : *criteria)
            if (CriterionOpen(player, c))
                ++open;
        std::size_t const need = ach->flags & ACHIEVEMENT_FLAG_SUMM ? 1 : ach->count ? std::min<std::size_t>(ach->count, criteria->size()) : criteria->size();
        return open >= need;
    }

    struct Missing
    {
        std::vector<AchievementEntry const*> ready;
        uint32 held = 0; // past the character's progression stage
    };

    // What the account earned and the viewer lacks. A copy is no source: the character that earned it must still be on the account.
    Missing MissingOf(Player* viewer, Account::Snapshot const& snap)
    {
        Missing out;
        Account::View const own = viewer->GetTeamId(true) == TEAM_HORDE ? Account::View::HORDE : Account::View::ALLIANCE;
        for (auto const& [id, who] : snap.done[Account::KIND_ACHIEVEMENT])
        {
            AchievementEntry const* ach = sAchievementStore.LookupEntry(id);
            if (!Copyable(ach) || viewer->HasAchieved(id) || !CanEarn(viewer, ach))
                continue;
            Account::View const from = IsPvp(ach) ? own : Account::View::ACCOUNT;
            if (std::none_of(who.begin(), who.end(), [&](Account::Done const& d) { return !d.copied && snap.InView(d.guid, from); }))
                continue;
            if (Era::On() && Era::Locked(viewer, Era::Achievement(id)))
                ++out.held;
            else
                out.ready.push_back(ach);
        }
        std::sort(out.ready.begin(), out.ready.end(), [](AchievementEntry const* a, AchievementEntry const* b) { return a->ID < b->ID; });
        return out;
    }

    bool AutoOn(Player* player)
    {
        return player->GetPlayerSetting(AUTO_SETTING, AUTO_ACHIEVEMENTS).value == 0;
    }

    void Answer(Player* player, std::string const& command, std::string const& req, std::string const& fields)
    {
        Send(player, command + "R:" + req + ":" + fields);
        Send(player, command + "E:" + req);
    }

    void HandleState(Player* player, std::string const& req)
    {
        Account::Load(player, { { Account::KIND_ACHIEVEMENT, {} } }, [req](Player* viewer, Account::Snapshot const& snap)
        {
            Missing const missing = MissingOf(viewer, snap);
            Answer(viewer, "SYNCS", req, std::string(AutoOn(viewer) ? "1" : "0") + ":" + std::to_string(missing.ready.size()) + ":" + std::to_string(missing.held));
        });
    }

    void HandleRun(Player* player, std::string const& req, bool automatic)
    {
        if (automatic && !AutoOn(player))
        {
            Answer(player, "SYNCY", req, "0:0:0");
            return;
        }
        if (Sync::Closed(player))
        {
            if (!automatic)
                ChatHandler(player->GetSession()).SendSysMessage("An Oathfallen character gets nothing from Sync.");
            Answer(player, "SYNCY", req, "0:0:0");
            return;
        }
        Account::Load(player, { { Account::KIND_ACHIEVEMENT, {} } }, [req, automatic](Player* viewer, Account::Snapshot const& snap)
        {
            // The core gives no achievement in GM mode, and says so once for each.
            if (viewer->IsGameMaster())
            {
                Answer(viewer, "SYNCY", req, "0:0:1");
                return;
            }
            Missing const missing = MissingOf(viewer, snap);
            sGranted = 0;
            for (AchievementEntry const* ach : missing.ready)
                if (!automatic || PvpProgress::MayAutoSync(viewer, ach->ID))
                    Sync::Grant(viewer, ach);
            uint32 const copied = sGranted;
            if (copied)
                LOG_INFO("module", "mod-forever-journal: achievement {}: {} got {} achievement(s) from its account, {} held back by its progression stage", automatic ? "Auto-sync" : "Sync", viewer->GetName(), copied, missing.held);
            Answer(viewer, "SYNCY", req, std::to_string(copied) + ":" + std::to_string(missing.held) + ":0");
        });
    }

    void HandleSync(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        if (args.size() < 3 || args[2] != "ach")
        {
            SendError(player, req, "bad request");
            return;
        }
        std::string_view const option = args.size() > 3 ? args[3] : std::string_view();
        if (command == "SYNCS")
            HandleState(player, req);
        else if (command == "SYNCY" && (option == "now" || option == "auto"))
            HandleRun(player, req, option == "auto");
        else if (command == "SYNCU" && (option == "0" || option == "1"))
        {
            player->UpdatePlayerSetting(AUTO_SETTING, AUTO_ACHIEVEMENTS, option == "1" ? 0 : 1);
            Answer(player, "SYNCU", req, AutoOn(player) ? "1" : "0");
        }
        else
            SendError(player, req, "bad request");
    }

    // While a grant runs, everything it completes is a copy, the achievements made of the copied ones included, and no Realm First comes of it (Northrend Vanguard is made of four reputations).
    class JournalTofuSyncPlayer : public PlayerScript
    {
    public:
        JournalTofuSyncPlayer() : PlayerScript("JournalTofuSyncPlayer", { PLAYERHOOK_ON_ACHI_COMPLETE, PLAYERHOOK_ON_BEFORE_ACHI_COMPLETE }) { }

        bool OnPlayerBeforeAchievementComplete(Player* /*player*/, AchievementEntry const* ach) override
        {
            return !sGranting || !(ach->flags & (ACHIEVEMENT_FLAG_REALM_FIRST_REACH | ACHIEVEMENT_FLAG_REALM_FIRST_KILL));
        }

        void OnPlayerAchievementComplete(Player* player, AchievementEntry const* ach) override
        {
            if (!sGranting || player->GetSession() != sGranting)
                return;
            ++sGranted;
            Account::Record(player, Account::KIND_SYNCED_ACHIEVEMENT, ach->ID);
        }
    };

    // While a grant runs, nobody reads "<name> has earned the achievement" and nobody but the player's own client hears of it.
    class JournalTofuSyncServer : public ServerScript
    {
    public:
        JournalTofuSyncServer() : ServerScript("JournalTofuSyncServer", { SERVERHOOK_CAN_PACKET_SEND }) { }

        bool CanPacketSend(WorldSession* session, WorldPacket const& packet) override
        {
            if (!sGranting)
                return true;
            if (packet.GetOpcode() == SMSG_ACHIEVEMENT_EARNED)
                return session == sGranting;
            if (packet.GetOpcode() == SMSG_MESSAGECHAT && packet.size())
            {
                uint8 const type = packet.contents()[0];
                return type != CHAT_MSG_ACHIEVEMENT && type != CHAT_MSG_GUILD_ACHIEVEMENT;
            }
            return true;
        }
    };
}

bool Journal::Sync::Closed([[maybe_unused]] Player* player)
{
#ifdef TOFU_SYNC_HAS_CHALLENGES
    return sChallengeModes->isFallen(player);
#else
    return false;
#endif
}

bool Journal::Sync::IsGranting(Player* player)
{
    return sGranting && player && player->GetSession() == sGranting;
}

bool Journal::Sync::Grant(Player* player, AchievementEntry const* ach)
{
    if (!player || !ach || player->HasAchieved(ach->ID) || IsPersonal(ach->ID) || Closed(player))
        return false;
    sGranting = player->GetSession();
    player->CompletedAchievement(ach);
    sGranting = nullptr;
    return player->HasAchieved(ach->ID);
}

std::unordered_set<uint32> Journal::Sync::Copies(Player* player)
{
    std::unordered_set<uint32> out;
    if (QueryResult result = CharacterDatabase.Query("SELECT `id` FROM `mod_forever_journal_tofu_account_record` WHERE `guid` = {} AND `kind` = {}", player->GetGUID().GetCounter(), uint32(Account::KIND_SYNCED_ACHIEVEMENT)))
        do
            out.insert(result->Fetch()[0].Get<uint32>());
        while (result->NextRow());
    return out;
}

void AddJournalTofuSync()
{
    Journal::RegisterCommand("SYNC", HandleSync, 2.0f);
    new JournalTofuSyncServer();
    new JournalTofuSyncPlayer();
    Journal::PathTime::AddScripts();
}
