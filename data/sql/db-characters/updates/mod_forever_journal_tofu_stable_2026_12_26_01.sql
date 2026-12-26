-- mod-forever-journal, Tofu Worldview fork (Collections C16): the Journal stable, where hunter pets wait outside the core's own tables (JournalTofuCollectStable.cpp). A pet is either here or in character_pet, never in both: every move is one transaction. mod-playerbots deletes the pet_spell rows of pets missing from character_pet at every server start, so a pet's abilities and talents are kept here too.
-- Never drop these tables while a pet is in them: SELECT owner, name, entry, level FROM mod_forever_journal_tofu_stable_pet;
CREATE TABLE IF NOT EXISTS `mod_forever_journal_tofu_stable_pet` (
  `id` INT UNSIGNED NOT NULL COMMENT 'character_pet.id, the pet number',
  `entry` INT UNSIGNED NOT NULL,
  `owner` INT UNSIGNED NOT NULL COMMENT 'characters.guid',
  `modelid` INT UNSIGNED DEFAULT 0,
  `CreatedBySpell` INT UNSIGNED DEFAULT 0,
  `PetType` TINYINT UNSIGNED NOT NULL DEFAULT 0,
  `level` SMALLINT UNSIGNED NOT NULL DEFAULT 1,
  `exp` INT UNSIGNED NOT NULL DEFAULT 0,
  `Reactstate` TINYINT UNSIGNED NOT NULL DEFAULT 0,
  `name` VARCHAR(21) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'Pet',
  `renamed` TINYINT UNSIGNED NOT NULL DEFAULT 0,
  `curhealth` INT UNSIGNED NOT NULL DEFAULT 1,
  `curmana` INT UNSIGNED NOT NULL DEFAULT 0,
  `curhappiness` INT UNSIGNED NOT NULL DEFAULT 0,
  `savetime` INT UNSIGNED NOT NULL DEFAULT 0,
  `abdata` TEXT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `stored` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'unix time it was put here',
  PRIMARY KEY (`id`),
  KEY `owner` (`owner`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='mod-forever-journal (Tofu): stored hunter pets';

CREATE TABLE IF NOT EXISTS `mod_forever_journal_tofu_stable_spell` (
  `pet` INT UNSIGNED NOT NULL COMMENT 'mod_forever_journal_tofu_stable_pet.id',
  `spell` INT UNSIGNED NOT NULL,
  `active` TINYINT UNSIGNED NOT NULL DEFAULT 0,
  PRIMARY KEY (`pet`, `spell`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='mod-forever-journal (Tofu): abilities and talents of stored hunter pets';
