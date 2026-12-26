/*
 * mod-forever-journal, Tofu Worldview fork: Path of the <class> (9320 to 9328) asks for level 80 within 100 hours played (Chris, 2026-12-25).
 *
 * The game data has no criterion that looks at the time played, so the achievements keep their reach-level criteria and this hook holds the progress back once a character is over the limit. Player::GiveLevel sets the time at the level to 0 before it updates the criteria, so at the level-up the whole time played counts. Faster experience, boosts, and the Level-Up Token are allowed on purpose.
 *
 * mod-retail-achievements checks these criteria again at each login, which asks this hook too. A character that has one keeps it: the core never looks at an earned achievement again.
 *
 * Released under the MIT License.
 */

#include "JournalTofuPathTime.h"

#include "AchievementMgr.h"
#include "AchievementScript.h"
#include "DBCStructure.h"
#include "Player.h"

namespace
{
    class JournalTofuPathTimeGuard : public AchievementScript
    {
    public:
        JournalTofuPathTimeGuard() : AchievementScript("JournalTofuPathTimeGuard", { ACHIEVEMENTHOOK_CAN_CHECK_CRITERIA }) { }

        // Map threads, for every criterion the core looks at: the ID first.
        bool CanCheckCriteria(AchievementMgr* mgr, AchievementCriteriaEntry const* criteria) override
        {
            if (!Journal::PathTime::Is(criteria->referredAchievement))
                return true;
            Player* player = mgr->GetPlayer();
            return player && Journal::PathTime::InTime(player->GetLevel(), player->GetTotalPlayedTime(), player->GetLevelPlayedTime());
        }
    };
}

void Journal::PathTime::AddScripts()
{
    new JournalTofuPathTimeGuard();
}
