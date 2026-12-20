-- mod-forever-journal, Tofu Worldview fork: the PvP tab's Hunter List record of each character's kills of and deaths to the ganker random bots (map gankers and assassins of mod-autonomous-altbots), counted from install (src/JournalTofuPvp.cpp).

CREATE TABLE IF NOT EXISTS `mod_forever_journal_tofu_pvp_kills` (
  `guid` INT UNSIGNED NOT NULL COMMENT 'character (a real player)',
  `ganker` INT UNSIGNED NOT NULL COMMENT 'the ganker bot character',
  `kills` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'times the character (or its pet or totem) killed the ganker',
  `deaths` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'times the ganker (or its pet or totem) killed the character',
  `first_kill` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'unix time of the first kill, 0 for none',
  `last_time` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'unix time of the last kill or death',
  PRIMARY KEY (`guid`, `ganker`),
  KEY `ganker` (`ganker`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='mod-forever-journal: PvP tab Hunter List kills and deaths per character';
