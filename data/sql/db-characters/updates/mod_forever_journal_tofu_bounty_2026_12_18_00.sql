-- mod-forever-journal, Tofu Worldview fork: the Bounty tab's record of each character's kills of rares, faction leaders, and critters, and its first /love of each critter (src/JournalTofuBounty.cpp). Counts from install; earlier kills and loves are read live from the character's achievements.

CREATE TABLE IF NOT EXISTS `mod_forever_journal_tofu_bounty_kill` (
  `guid` INT UNSIGNED NOT NULL COMMENT 'character',
  `entry` INT UNSIGNED NOT NULL COMMENT 'creature_template.entry (the normal difficulty entry)',
  `kills` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'kills credited to the character',
  `first_kill` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'unix time of the first kill, 0 for none',
  `last_kill` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'unix time of the last kill, 0 for none',
  `first_love` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'unix time of the first /love (critters), 0 for none',
  PRIMARY KEY (`guid`, `entry`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='mod-forever-journal: Bounty tab kills and loves per character';
