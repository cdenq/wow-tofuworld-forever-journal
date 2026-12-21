-- mod-forever-journal, Tofu Worldview fork: the PvP tab's world PvP objectives, per character: each capture point it stood at when the point turned to its team (core patch 0010) and Silithyst turn-ins, counted from install (src/JournalTofuPvpProgress.cpp).

CREATE TABLE IF NOT EXISTS `mod_forever_journal_tofu_pvp_objectives` (
  `guid` INT UNSIGNED NOT NULL COMMENT 'character',
  `objective` INT UNSIGNED NOT NULL COMMENT 'capture point gameobject entry, or Silithyst turn-in area trigger 4162 (Alliance) or 4168 (Horde)',
  `captures` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'times captured or turned in',
  `first_time` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'unix time of the first',
  `last_time` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'unix time of the last',
  PRIMARY KEY (`guid`, `objective`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='mod-forever-journal: PvP tab world PvP objectives per character';
