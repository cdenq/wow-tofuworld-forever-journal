-- mod-forever-journal, Tofu Worldview fork: the newest patch each client has seen in the Patch Notes pop-up (src/JournalTofuPatches.cpp). One row per client, whatever the account or character.

CREATE TABLE IF NOT EXISTS `mod_forever_journal_tofu_patches_seen` (
  `client` VARCHAR(48) NOT NULL COMMENT 'c:<id the launcher gave the client>, or a:<account id> without one',
  `version` VARCHAR(100) NOT NULL COMMENT 'patch version, as in mod_forever_journal_patches.yml',
  `seen` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'unix time it was shown',
  PRIMARY KEY (`client`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='mod-forever-journal: patch notes each client has seen';
