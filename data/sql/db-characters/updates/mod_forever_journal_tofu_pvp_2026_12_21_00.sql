-- mod-forever-journal, Tofu Worldview fork: the PvP tab's arena record, per character: rated games and wins on each arena by team size, and the best rank a team of each size had right after a rated game of the character; both counted from install (src/JournalTofuPvpArena.cpp).

CREATE TABLE IF NOT EXISTS `mod_forever_journal_tofu_pvp_arena_results` (
  `guid` INT UNSIGNED NOT NULL COMMENT 'character',
  `map` SMALLINT UNSIGNED NOT NULL COMMENT 'arena map: 559, 562, 572, 617, or 618',
  `size` TINYINT UNSIGNED NOT NULL COMMENT 'team size: 2, 3, or 5',
  `games` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'rated games played',
  `wins` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'rated games won',
  `first_time` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'unix time of the first',
  `last_time` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'unix time of the last',
  PRIMARY KEY (`guid`, `map`, `size`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='mod-forever-journal: PvP tab rated arena results per character';

CREATE TABLE IF NOT EXISTS `mod_forever_journal_tofu_pvp_arena_ranks` (
  `guid` INT UNSIGNED NOT NULL COMMENT 'character',
  `size` TINYINT UNSIGNED NOT NULL COMMENT 'team size: 2, 3, or 5',
  `best_rank` INT UNSIGNED NOT NULL COMMENT 'lowest (best) team rank seen',
  `reached` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'unix time it was first reached',
  PRIMARY KEY (`guid`, `size`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='mod-forever-journal: PvP tab best arena team rank per character';
